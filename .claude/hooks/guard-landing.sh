#!/usr/bin/env bash
# Claude Code PreToolUse hook on the Bash tool: refuses commands that would land a change on main outside a pull request, or loosen the GitHub enforcement around it.
# Fails open: the repository ruleset on GitHub stays the authoritative block.
set -uo pipefail

script_name=${BASH_SOURCE[0]##*/}

readonly direct_remote=direct
readonly direct_host=github.com-dotfiles-direct
readonly landing_advice="land changes on main through a pull request from a worktree branch, squash-merged (see docs/adr/0002-land-changes-through-squash-merged-pull-requests.md)"

allow_with_warning() {
	echo >&2 "$script_name: $1; allowing the command"
	exit 0
}

deny() {
	jq --null-input --arg reason "Refused by $script_name: $1" '{
		hookSpecificOutput: {
			hookEventName: "PreToolUse",
			permissionDecision: "deny",
			permissionDecisionReason: $reason
		}
	}'
	exit 0
}

# shellcheck disable=SC2016,SC2088 # the command text arrives unexpanded, so ~ and $HOME are literal
resolve_dir() {
	local base=$1 target=$2

	case $target in
		'~') target=$HOME ;;
		'~/'*) target=$HOME/${target:2} ;;
		*) ;;
	esac
	target=${target//'${HOME}'/$HOME}
	target=${target//'$HOME'/$HOME}

	[[ $target == /* ]] || target=$base/$target
	echo "$target"
}

strip_heredoc_bodies() {
	local line trimmed rest
	local heredoc_pattern='<<-?[[:space:]]*["'\'']?([A-Za-z_][A-Za-z0-9_]*)'
	local -a pending=()

	while IFS= read -r line || [[ -n $line ]]; do
		if ((${#pending[@]} > 0)); then
			trimmed=${line#"${line%%[![:space:]]*}"}
			trimmed=${trimmed%"${trimmed##*[![:space:]]}"}
			if [[ $trimmed == "${pending[0]}" ]]; then
				pending=("${pending[@]:1}")
			fi
			continue
		fi

		echo "$line"
		rest=${line//<<</ }
		while [[ $rest =~ $heredoc_pattern ]]; do
			pending+=("${BASH_REMATCH[1]}")
			rest=${rest#*"${BASH_REMATCH[0]}"}
		done
	done
}

# Drops quote characters and blanks the separators inside quoted text, so quoted words survive and quoted prose never splits into segments.
unquote() {
	gawk -v sq="'" -v dq='"' '
		{ text = text (NR > 1 ? "\n" : "") $0 }
		END {
			separators = ";&|()`\n"
			quote = ""
			for (i = 1; i <= length(text); i++) {
				c = substr(text, i, 1)
				if (c == "\\" && quote != sq) {
					i++
					c = substr(text, i, 1)
					if (index(separators, c)) c = " "
				} else if (quote == "" && (c == sq || c == dq)) {
					quote = c
					continue
				} else if (c == quote) {
					quote = ""
					continue
				} else if (quote != "" && index(separators, c)) {
					c = " "
				}
				out = out c
			}
			printf "%s", out
		}
	'
}

check_command() {
	local dir=$1 text=$2 segment word skip_next
	local redirect='^(>|>>|<)$'
	local -a words kept

	text=${text//$'\\\n'/ }
	text=$(strip_heredoc_bodies <<< "$text")
	text=$(unquote <<< "$text")
	text=$(gsed -E 's/[0-9]*>&[0-9-]*//g; s/&>>?/>/g; s/(^|[[:space:]])[0-9]*(>>?|<)/\1 \2 /g; s/(>>?|<)/ \1 /g' <<< "$text")
	text=${text//[;&|()\`]/$'\n'}

	while IFS= read -r segment; do
		words=()
		read -r -a words <<< "$segment"

		kept=()
		skip_next=false
		for word in ${words[@]+"${words[@]}"}; do
			if $skip_next; then
				skip_next=false
			elif [[ $word =~ $redirect ]]; then
				skip_next=true
			else
				kept+=("$word")
			fi
		done
		((${#kept[@]} > 0)) || continue

		if [[ ${kept[0]} == cd ]]; then
			[[ ${kept[1]:-} == - ]] || dir=$(resolve_dir "$dir" "${kept[1]:-$HOME}")
			continue
		fi

		check_segment "$dir" "${kept[@]}"
	done <<< "$text"
}

current_branch() {
	git -C "$1" symbolic-ref --quiet --short HEAD 2> /dev/null
}

default_push_remote() {
	local dir=$1 branch=$2 key

	for key in ${branch:+"branch.$branch.pushRemote"} remote.pushDefault ${branch:+"branch.$branch.remote"}; do
		git -C "$dir" config --get "$key" 2> /dev/null && return
	done
	echo origin
}

check_remote() {
	local dir=$1 repository=$2 url urls folded_url
	local host_pattern="^([a-z+]+://)?([^@/]+@)?${direct_host//./\\.}([:/]|$)"

	if [[ $repository == "$direct_remote" ]]; then
		deny "'git push' to the '$direct_remote' remote uses the owner's 1Password-gated direct-push path, which agents never use; $landing_advice."
	fi

	urls=$(git -C "$dir" remote get-url --push --all "$repository" 2> /dev/null) || urls=$repository
	while IFS= read -r url; do
		folded_url=$(gtr '[:upper:]' '[:lower:]' <<< "$url")
		if [[ $folded_url =~ $host_pattern ]]; then
			deny "'git push' to '$url' goes through the $direct_host host, the owner's 1Password-gated direct-push path, which agents never use; $landing_advice."
		fi
	done <<< "$urls"
}

refspec_destination() {
	local refspec=${1#+} branch=$2 destination

	if [[ $refspec == *:* ]]; then
		destination=${refspec#*:}
	elif [[ $refspec == HEAD || $refspec == @ ]]; then
		destination=$branch
	else
		destination=$refspec
	fi

	echo "${destination#refs/heads/}"
}

check_refspecs() {
	local branch=$1 refspec destination
	shift

	for refspec in "$@"; do
		destination=$(refspec_destination "$refspec" "$branch")
		# shellcheck disable=SC2053 # a glob destination such as refs/heads/* includes main
		if [[ -n $destination && main == $destination ]]; then
			deny "'git push' of '$refspec' updates main on the remote outside a pull request; push only the worktree branch, then $landing_advice."
		fi
	done
}

check_push() {
	local dir=$1 repository='' arg end_of_options=false tags=false branch
	shift
	local -a positionals=()

	while (($# > 0)); do
		arg=$1
		shift
		if ! $end_of_options; then
			case $arg in
				--)
					end_of_options=true
					continue
					;;
				--all | --mirror | --branches)
					deny "'git push $arg' pushes main along with every other branch; push only the worktree branch, then $landing_advice."
					;;
				--repo=*)
					repository=${arg#--repo=}
					continue
					;;
				--repo)
					repository=${1:-}
					shift
					continue
					;;
				--tags)
					tags=true
					continue
					;;
				-o | --push-option | --receive-pack | --exec | --recurse-submodules)
					shift
					continue
					;;
				-*)
					continue
					;;
				*) ;;
			esac
		fi
		positionals+=("$arg")
	done

	branch=$(current_branch "$dir") || branch=''

	if ((${#positionals[@]} > 0)); then
		repository=${positionals[0]}
	elif [[ -z $repository ]]; then
		repository=$(default_push_remote "$dir" "$branch")
	fi

	check_remote "$dir" "$repository"

	if ((${#positionals[@]} > 1)); then
		check_refspecs "$branch" "${positionals[@]:1}"
	elif [[ $branch == main ]] && ! $tags; then
		deny "'git push' with no refspec on main pushes main itself; switch to a worktree branch, then $landing_advice."
	fi
}

check_git() {
	local dir=$1
	shift

	while (($# > 0)); do
		case $1 in
			-C)
				dir=$(resolve_dir "$dir" "${2:-.}")
				shift
				(($# > 0)) && shift
				;;
			-c | --config-env | --git-dir | --work-tree | --namespace)
				shift
				(($# > 0)) && shift
				;;
			-*)
				shift
				;;
			push)
				shift
				check_push "$dir" "$@"
				return
				;;
			*)
				return
				;;
		esac
	done
}

check_gh_api() {
	local method='' has_body=false endpoint='' arg
	local protected_endpoint='^repos/(jlucktay/dotfiles|\{owner\}/\{repo\})/(rulesets|keys|branches/[^/]+/protection)(/|\?|$)'

	while (($# > 0)); do
		arg=$1
		shift
		case $arg in
			-X | --method)
				method=${1:-}
				shift
				;;
			--method=*) method=${arg#--method=} ;;
			-X*) method=${arg#-X} ;;
			-f | -F | --field | --raw-field | --input)
				has_body=true
				shift
				;;
			--field=* | --raw-field=* | --input=* | -f* | -F*) has_body=true ;;
			-H | --header | -q | --jq | -t | --template | --cache | -p | --preview | --hostname) shift ;;
			-*) ;;
			*) [[ -n $endpoint ]] || endpoint=${arg#*://*/} ;;
		esac
	done

	if [[ -n $method ]]; then
		method=$(gtr '[:lower:]' '[:upper:]' <<< "$method")
	elif $has_body; then
		method=POST
	else
		method=GET
	fi

	[[ $method != GET ]] || return 0

	local folded_endpoint
	folded_endpoint=$(gtr '[:upper:]' '[:lower:]' <<< "${endpoint#/}")
	if [[ $folded_endpoint =~ $protected_endpoint ]]; then
		deny "'gh api' $method to '$endpoint' changes the GitHub enforcement that keeps agents' changes off main; leave ruleset, deploy key and branch protection changes to the owner, and $landing_advice."
	fi
}

check_gh() {
	case ${1:-} in
		api)
			shift
			check_gh_api "$@"
			;;
		repo)
			case ${2:-} in
				deploy-key)
					shift 2
					local subcommand=''
					while (($# > 0)) && [[ -z $subcommand ]]; do
						case $1 in
							-R | --repo) shift ;;
							-*) ;;
							*) subcommand=$1 ;;
						esac
						shift
					done
					if [[ $subcommand == add || $subcommand == delete ]]; then
						deny "'gh repo deploy-key $subcommand' changes the deploy keys, which hold the owner's only bypass of the main branch ruleset; leave them to the owner, and $landing_advice."
					fi
					;;
				edit)
					shift 2
					local arg
					for arg in "$@"; do
						case $arg in
							--*merge* | --allow-update-branch* | --default-branch*)
								deny "'gh repo edit ${arg%%=*}' changes the merge settings that keep main to squash-merged pull requests; leave them to the owner, and $landing_advice."
								;;
							*) ;;
						esac
					done
					;;
				*) ;;
			esac
			;;
		*) ;;
	esac
}

check_segment() {
	local dir=$1
	shift

	while (($# > 0)); do
		case $1 in
			[A-Za-z_]*=* | '{' | '}' | '!' | if | then | else | elif | do | while | until | time | command | exec | env | nohup)
				shift
				;;
			*)
				break
				;;
		esac
	done
	(($# > 0)) || return 0

	case ${1##*/} in
		git)
			shift
			check_git "$dir" "$@"
			;;
		gh)
			shift
			check_gh "$@"
			;;
		*) ;;
	esac
}

main() {
	command -v jq &> /dev/null || allow_with_warning "jq is not installed"

	local input tool_name command cwd
	input=$(gcat) || allow_with_warning "could not read the hook input"

	tool_name=$(jq --raw-output '.tool_name // empty' <<< "$input" 2> /dev/null) || allow_with_warning "could not parse the hook input as JSON"
	[[ $tool_name == Bash ]] || exit 0

	command=$(jq --raw-output '.tool_input.command // empty' <<< "$input") || allow_with_warning "could not read tool_input.command"
	[[ -n $command ]] || allow_with_warning "the hook input has no tool_input.command"

	cwd=$(jq --raw-output '.cwd // empty' <<< "$input") || allow_with_warning "could not read cwd"
	[[ -n $cwd ]] || cwd=$PWD

	check_command "$cwd" "$command"
}

main "$@"
