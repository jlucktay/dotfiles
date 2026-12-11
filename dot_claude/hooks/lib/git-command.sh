# Command parsing shared by Claude Code PreToolUse hooks on the Bash tool; each hook sources it and keeps its own policy.
# shellcheck disable=SC2034 # the gitcmd_* globals are the parsed model that each sourcing hook reads

gitcmd_allow_with_warning() {
	echo >&2 "${script_name:-${0##*/}}: $1; allowing the command"
	exit 0
}

gitcmd_decide() {
	jq --null-input --arg decision "$1" --arg reason "$2" '{
		hookSpecificOutput: {
			hookEventName: "PreToolUse",
			permissionDecision: $decision,
			permissionDecisionReason: $reason
		}
	}'
	exit 0
}

# Sets gitcmd_command and gitcmd_cwd from the hook input on stdin; exits silently for other tools, and with a warning when the input is unreadable.
gitcmd_read_bash_input() {
	command -v jq &> /dev/null || gitcmd_allow_with_warning "jq is not installed"

	local input tool_name
	input=$(gcat) || gitcmd_allow_with_warning "could not read the hook input"

	tool_name=$(jq --raw-output '.tool_name // empty' <<< "$input" 2> /dev/null) || gitcmd_allow_with_warning "could not parse the hook input as JSON"
	[[ $tool_name == Bash ]] || exit 0

	gitcmd_command=$(jq --raw-output '.tool_input.command // empty' <<< "$input") || gitcmd_allow_with_warning "could not read tool_input.command"
	[[ -n $gitcmd_command ]] || gitcmd_allow_with_warning "the hook input has no tool_input.command"

	gitcmd_cwd=$(jq --raw-output '.cwd // empty' <<< "$input") || gitcmd_allow_with_warning "could not read cwd"
	[[ -n $gitcmd_cwd ]] || gitcmd_cwd=$PWD
}

# shellcheck disable=SC2016,SC2088 # the command text arrives unexpanded, so ~ and $HOME are literal
gitcmd_resolve_dir() {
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

gitcmd_strip_heredoc_bodies() {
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
gitcmd_unquote() {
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

# Calls "$callback" <dir> <word>... for each simple command in the text, with redirects, leading assignments and prefixes such as env removed, and dir following each cd.
gitcmd_each_command() {
	local dir=$1 text=$2 callback=$3 segment word skip_next
	local redirect='^(>|>>|<)$'
	local -a words kept

	text=${text//$'\\\n'/ }
	text=$(gitcmd_strip_heredoc_bodies <<< "$text")
	text=$(gitcmd_unquote <<< "$text")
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
			[[ ${kept[1]:-} == - ]] || dir=$(gitcmd_resolve_dir "$dir" "${kept[1]:-$HOME}")
			continue
		fi

		set -- "${kept[@]}"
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
		(($# > 0)) || continue

		"$callback" "$dir" "$@"
	done <<< "$text"
}

# Sets gitcmd_git_dir, gitcmd_git_subcommand and gitcmd_git_args from the arguments after 'git', applying each -C and skipping the other global options.
gitcmd_parse_git() {
	gitcmd_git_dir=$1
	gitcmd_git_subcommand=''
	gitcmd_git_args=()
	shift

	while (($# > 0)); do
		case $1 in
			-C)
				gitcmd_git_dir=$(gitcmd_resolve_dir "$gitcmd_git_dir" "${2:-.}")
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
			*)
				gitcmd_git_subcommand=$1
				shift
				gitcmd_git_args=("$@")
				return
				;;
		esac
	done
}

gitcmd_current_branch() {
	git -C "$1" symbolic-ref --quiet --short HEAD 2> /dev/null
}

gitcmd_default_push_remote() {
	local dir=$1 branch=$2 key

	for key in ${branch:+"branch.$branch.pushRemote"} remote.pushDefault ${branch:+"branch.$branch.remote"}; do
		git -C "$dir" config --get "$key" 2> /dev/null && return
	done
	echo origin
}

gitcmd_default_branch() {
	local dir=$1 remote=$2 ref

	ref=$(git -C "$dir" symbolic-ref --quiet "refs/remotes/$remote/HEAD" 2> /dev/null) || return 1
	echo "${ref#"refs/remotes/$remote/"}"
}

gitcmd_remote_push_urls() {
	git -C "$1" remote get-url --push --all "$2" 2> /dev/null || echo "$2"
}

gitcmd_refspec_destination() {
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

# Sets the gitcmd_push_* model from the arguments after 'git push': the remote, the refspecs and the branch each updates (the current branch when none is named), any flag that pushes every branch, --tags, and whether it forces.
gitcmd_parse_push() {
	local dir=$1 arg end_of_options=false refspec
	shift
	local -a positionals=()

	gitcmd_push_remote=''
	gitcmd_push_refspecs=()
	gitcmd_push_destinations=()
	gitcmd_push_every_branch_flag=''
	gitcmd_push_tags=false
	gitcmd_push_force=false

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
					[[ -n $gitcmd_push_every_branch_flag ]] || gitcmd_push_every_branch_flag=$arg
					continue
					;;
				--repo=*)
					gitcmd_push_remote=${arg#--repo=}
					continue
					;;
				--repo)
					gitcmd_push_remote=${1:-}
					shift
					continue
					;;
				--tags)
					gitcmd_push_tags=true
					continue
					;;
				--force | --force-with-lease | --force-with-lease=*)
					gitcmd_push_force=true
					continue
					;;
				-o | --push-option | --receive-pack | --exec | --recurse-submodules)
					shift
					continue
					;;
				-[46dfnquv]*)
					[[ $arg != -*f* || $arg == *[!46dfnquv-]* ]] || gitcmd_push_force=true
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

	gitcmd_push_branch=$(gitcmd_current_branch "$dir") || gitcmd_push_branch=''

	if ((${#positionals[@]} > 0)); then
		gitcmd_push_remote=${positionals[0]}
	elif [[ -z $gitcmd_push_remote ]]; then
		gitcmd_push_remote=$(gitcmd_default_push_remote "$dir" "$gitcmd_push_branch")
	fi

	if ((${#positionals[@]} > 1)); then
		gitcmd_push_refspecs=("${positionals[@]:1}")
		for refspec in "${gitcmd_push_refspecs[@]}"; do
			[[ $refspec != +* ]] || gitcmd_push_force=true
			gitcmd_push_destinations+=("$(gitcmd_refspec_destination "$refspec" "$gitcmd_push_branch")")
		done
	elif [[ -z $gitcmd_push_every_branch_flag ]] && ! $gitcmd_push_tags; then
		gitcmd_push_destinations=("$gitcmd_push_branch")
	fi
}
