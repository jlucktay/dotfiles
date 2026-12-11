#!/usr/bin/env bash
# Claude Code PreToolUse hook on the Bash tool: asks before an agent's git action reaches shared history.
set -uo pipefail

script_name=${BASH_SOURCE[0]##*/}

# shellcheck source=dot_claude/hooks/lib/git-command.sh
source "${BASH_SOURCE[0]%/*}/lib/git-command.sh" || {
	echo >&2 "$script_name: could not load the git-command library; allowing the command"
	exit 0
}

ask() {
	gitcmd_decide ask "Asked by $script_name: $1"
}

check_commit() {
	local dir=$1 top_level common_dir branch remote default_branch

	top_level=$(git -C "$dir" rev-parse --show-toplevel 2> /dev/null) || top_level=''
	common_dir=$(git -C "$dir" rev-parse --path-format=absolute --git-common-dir 2> /dev/null) || common_dir=''
	if [[ -z $top_level || $common_dir != */.git || $top_level != "${common_dir%/.git}/.claude/worktrees/"* ]]; then
		ask "'git commit' in '${top_level:-$dir}' commits outside an agent worktree; confirm the commit."
	fi

	branch=$(gitcmd_current_branch "$dir") || ask "'git commit' in '$top_level' commits on a detached HEAD, not the agent worktree's own branch; confirm the commit."

	remote=$(gitcmd_default_push_remote "$dir" "$branch")
	default_branch=$(gitcmd_default_branch "$dir" "$remote") || ask "'git commit' on '$branch' in '$top_level': refs/remotes/$remote/HEAD is unset, so '$branch' counts as the default branch; confirm the commit, or run 'git remote set-head $remote --auto' to record the default."

	if [[ $branch == "$default_branch" ]]; then
		ask "'git commit' on '$branch', the default branch of '$remote', in '$top_level'; confirm the commit."
	fi
}

check_segment() {
	local dir=$1
	shift

	[[ ${1##*/} == git ]] || return 0
	shift
	gitcmd_parse_git "$dir" "$@"
	if [[ $gitcmd_git_subcommand == commit ]]; then
		check_commit "$gitcmd_git_dir"
	fi
}

main() {
	gitcmd_read_bash_input
	gitcmd_each_command "$gitcmd_cwd" "$gitcmd_command" check_segment
}

main "$@"
