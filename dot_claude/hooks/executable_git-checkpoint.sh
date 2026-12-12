#!/usr/bin/env bash
# Claude Code PreToolUse hook on the Bash tool: asks before an agent's git action reaches shared history, and refuses force pushes.
set -uo pipefail

script_name=${BASH_SOURCE[0]##*/}

# shellcheck source=dot_claude/hooks/lib/git-command.sh
source "${BASH_SOURCE[0]%/*}/lib/git-command.sh" || {
	echo >&2 "$script_name: could not load the git-command library; allowing the command"

	exit 0
}

declare -A asked_reason=()

# Records a prompt for main to raise once every segment is checked, so a later segment's deny still wins.
ask() {
	((++asked_reason[$1]))
}

deny() {
	gitcmd_decide deny "Refused by $script_name: $1"
}

check_commit() {
	local dir=$1 top_level common_dir branch remote default_branch

	top_level=$(git -C "$dir" rev-parse --show-toplevel 2> /dev/null) || top_level=''
	common_dir=$(git -C "$dir" rev-parse --path-format=absolute --git-common-dir 2> /dev/null) || common_dir=''

	if [[ -z $top_level || $common_dir != */.git || $top_level != "${common_dir%/.git}/.claude/worktrees/"* ]]; then
		ask "'git commit' in '${top_level:-$dir}' commits outside an agent worktree; confirm the commit."

		return
	fi

	if ! branch=$(gitcmd_current_branch "$dir"); then
		ask "'git commit' in '$top_level' commits on a detached HEAD, not the agent worktree's own branch; confirm the commit."

		return
	fi

	remote=$(gitcmd_default_push_remote "$dir" "$branch")

	if ! default_branch=$(gitcmd_default_branch "$dir" "$remote"); then
		ask "'git commit' on '$branch' in '$top_level': refs/remotes/$remote/HEAD is unset, so '$branch' counts as the default branch; confirm the commit, or run 'git remote set-head $remote --auto' to record the default."

		return
	fi

	if [[ $branch == "$default_branch" ]]; then
		ask "'git commit' on '$branch', the default branch of '$remote', in '$top_level'; confirm the commit."
	fi
}

check_push() {
	local dir=$1 default_branch destination
	shift

	gitcmd_parse_push "$dir" "$@"

	if $gitcmd_push_force; then
		deny "'git push' forces, rewriting history on '$gitcmd_push_remote' (--force, -f, --force-with-lease or a '+' refspec); push without forcing, or leave the force push to the user."
	fi

	if ! default_branch=$(gitcmd_default_branch "$dir" "$gitcmd_push_remote"); then
		if git -C "$dir" remote get-url "$gitcmd_push_remote" &> /dev/null; then
			ask "'git push' to '$gitcmd_push_remote': refs/remotes/$gitcmd_push_remote/HEAD is unset, so the push counts as one to the default branch; confirm the push, or run 'git remote set-head $gitcmd_push_remote --auto' to record the default."
		else
			ask "'git push' to '$gitcmd_push_remote' names no configured remote, so its default branch is unknown and the push counts as one to it; confirm the push."
		fi

		return
	fi

	if [[ -n $gitcmd_push_every_branch_flag ]]; then
		ask "'git push $gitcmd_push_every_branch_flag' pushes every branch, '$default_branch' included, the default branch of '$gitcmd_push_remote'; confirm the push."

		return
	fi

	for destination in ${gitcmd_push_destinations[@]+"${gitcmd_push_destinations[@]}"}; do
		# shellcheck disable=SC2053 # a glob destination such as refs/heads/* includes the default branch
		if [[ -n $destination && $default_branch == $destination ]]; then
			ask "'git push' updates '$default_branch', the default branch of '$gitcmd_push_remote'; confirm the push."

			return
		fi
	done
}

check_gh() {
	local subcommand='' seen_pr=false

	while (($# > 0)); do
		case $1 in
			-R | --repo)
				shift
				;;
			-*) ;;
			*)
				if $seen_pr; then
					subcommand=$1

					break
				fi

				[[ $1 == pr ]] || return 0
				seen_pr=true
				;;
		esac

		(($# > 0)) && shift
	done

	case $subcommand in
		create | new) ask "'gh pr $subcommand' opens a pull request; confirm opening it." ;;
		merge) ask "'gh pr merge' merges a pull request; confirm the merge." ;;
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

			case $gitcmd_git_subcommand in
				commit) check_commit "$gitcmd_git_dir" ;;
				push) check_push "$gitcmd_git_dir" ${gitcmd_git_args[@]+"${gitcmd_git_args[@]}"} ;;
				*) ;;
			esac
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

	if [[ ${#asked_reason[@]} -ne 0 ]]; then
		declare asked_reasons=""

		for key in "${!asked_reason[@]}"; do
			printf -v asked_reasons "%s\n- [%dx] %s" "$asked_reasons" "${asked_reason[$key]}" "$key"
		done

		gitcmd_decide ask "Asked by $script_name:$asked_reasons"
	fi
}

main "$@"
