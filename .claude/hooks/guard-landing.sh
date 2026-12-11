#!/usr/bin/env bash
# Claude Code PreToolUse hook on the Bash tool: refuses commands that would land a change on main outside a pull request, or loosen the GitHub enforcement around it.
# Fails open: the repository ruleset on GitHub stays the authoritative block.
set -uo pipefail

script_name=${BASH_SOURCE[0]##*/}

# shellcheck source=dot_claude/hooks/lib/git-command.sh
source "${BASH_SOURCE[0]%/*}/../../dot_claude/hooks/lib/git-command.sh" || {
	echo >&2 "$script_name: could not load the git-command library; allowing the command"
	exit 0
}

readonly direct_remote=direct
readonly direct_host=github.com-dotfiles-direct
readonly landing_advice="land changes on main through a pull request from a worktree branch, squash-merged (see docs/adr/0002-land-changes-through-squash-merged-pull-requests.md)"

deny() {
	gitcmd_decide deny "Refused by $script_name: $1"
}

check_remote() {
	local dir=$1 repository=$2 url urls folded_url
	local host_pattern="^([a-z+]+://)?([^@/]+@)?${direct_host//./\\.}([:/]|$)"

	if [[ $repository == "$direct_remote" ]]; then
		deny "'git push' to the '$direct_remote' remote uses the owner's 1Password-gated direct-push path, which agents never use; $landing_advice."
	fi

	urls=$(gitcmd_remote_push_urls "$dir" "$repository")
	while IFS= read -r url; do
		folded_url=$(gtr '[:upper:]' '[:lower:]' <<< "$url")
		if [[ $folded_url =~ $host_pattern ]]; then
			deny "'git push' to '$url' goes through the $direct_host host, the owner's 1Password-gated direct-push path, which agents never use; $landing_advice."
		fi
	done <<< "$urls"
}

check_push() {
	local dir=$1 i refspec destination
	shift

	gitcmd_parse_push "$dir" "$@"

	if [[ -n $gitcmd_push_every_branch_flag ]]; then
		deny "'git push $gitcmd_push_every_branch_flag' pushes main along with every other branch; push only the worktree branch, then $landing_advice."
	fi

	check_remote "$dir" "$gitcmd_push_remote"

	if ((${#gitcmd_push_refspecs[@]} > 0)); then
		for i in "${!gitcmd_push_refspecs[@]}"; do
			refspec=${gitcmd_push_refspecs[i]}
			destination=${gitcmd_push_destinations[i]}
			# shellcheck disable=SC2053 # a glob destination such as refs/heads/* includes main
			if [[ -n $destination && main == $destination ]]; then
				deny "'git push' of '$refspec' updates main on the remote outside a pull request; push only the worktree branch, then $landing_advice."
			fi
		done
	elif [[ ${gitcmd_push_destinations[0]:-} == main ]]; then
		deny "'git push' with no refspec on main pushes main itself; switch to a worktree branch, then $landing_advice."
	fi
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

	case ${1##*/} in
		git)
			shift
			gitcmd_parse_git "$dir" "$@"
			if [[ $gitcmd_git_subcommand == push ]]; then
				check_push "$gitcmd_git_dir" ${gitcmd_git_args[@]+"${gitcmd_git_args[@]}"}
			fi
			;;
		gh)
			shift
			check_gh "$@"
			;;
		*) ;;
	esac
}

main() {
	gitcmd_read_bash_input
	gitcmd_each_command "$gitcmd_cwd" "$gitcmd_command" check_segment
}

main "$@"
