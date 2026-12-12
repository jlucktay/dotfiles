# shellcheck disable=SC2016,SC2312
bats_require_minimum_version 1.5.0

load "test_helper/bats-assert/load"
load "test_helper/bats-file/load"
load "test_helper/bats-support/load"

setup() {
	source_dir="$(cd "$(gdirname "${BATS_TEST_FILENAME:?}")" &> /dev/null && pwd)"
	hook="$source_dir/../../dot_claude/hooks/executable_git-checkpoint.sh"
	test_temp_dir="$(temp_make)"

	export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
	export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.com GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.com

	repo="$test_temp_dir/repo"
	git init --quiet --initial-branch=main "$repo"
	git -C "$repo" commit --quiet --allow-empty --message 'Initial commit'
	git -C "$repo" remote add origin https://github.com/example/project.git
	git -C "$repo" update-ref refs/remotes/origin/main HEAD
	git -C "$repo" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main
}

teardown() {
	gchmod --recursive u+w "$test_temp_dir"
	temp_del "$test_temp_dir"
}

run_hook() {
	local command=$1 cwd=${2:-$repo} input

	input=$(jq --null-input --arg command "$command" --arg cwd "$cwd" '{session_id: "test", hook_event_name: "PreToolUse", tool_name: "Bash", tool_input: {command: $command}, cwd: $cwd}')
	run --separate-stderr "$hook" <<< "$input"
}

assert_decided() {
	assert_success
	assert_equal "$(jq --raw-output '.hookSpecificOutput.permissionDecision' <<< "$output")" "$1"
	assert_equal "$(jq --raw-output '.hookSpecificOutput.hookEventName' <<< "$output")" PreToolUse
	assert_regex "$(jq --raw-output '.hookSpecificOutput.permissionDecisionReason' <<< "$output")" "$2"
}

assert_asked() {
	assert_decided ask "${1:-git commit}"
}

assert_denied() {
	assert_decided deny "$1"
}

assert_allowed() {
	assert_success
	assert_output ''
}

@test "a commit in an ordinary checkout asks first" {
	git -C "$repo" switch --quiet --create feature

	run_hook 'git commit --message "Add a feature"'

	assert_asked
}

@test "other git commands pass silently" {
	git -C "$repo" switch --quiet --create feature
	local command

	for command in 'git status' 'git log --oneline' 'git merge feature' 'git commit-tree HEAD^{tree} -m x' 'git log --grep commit'; do
		run_hook "$command"

		assert_allowed
		assert_equal "$stderr" ''
	done
}

@test "a commit on an agent worktree's own branch passes silently" {
	git -C "$repo" worktree add --quiet -b worktree-agent-1 "$repo/.claude/worktrees/agent-1"

	run_hook 'git commit --message "Add a feature"' "$repo/.claude/worktrees/agent-1"

	assert_allowed
	assert_equal "$stderr" ''
}

@test "a separate repository under .claude/worktrees/ is not an agent worktree, so a commit there asks first" {
	git init --quiet --initial-branch=feature "$repo/.claude/worktrees/clone"
	git -C "$repo/.claude/worktrees/clone" remote add origin https://github.com/example/project.git
	git -C "$repo/.claude/worktrees/clone" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main

	run_hook 'git commit --message "Add a feature"' "$repo/.claude/worktrees/clone"

	assert_asked
}

@test "a commit on the default branch inside an agent worktree asks first" {
	git -C "$repo" switch --quiet --create feature
	git -C "$repo" worktree add --quiet "$repo/.claude/worktrees/agent-1" main

	run_hook 'git commit --message "Add a feature"' "$repo/.claude/worktrees/agent-1"

	assert_asked
	assert_output --partial "'main'"
}

@test "a commit in an agent worktree asks first when the remote's default branch is unset" {
	git -C "$repo" worktree add --quiet -b worktree-agent-1 "$repo/.claude/worktrees/agent-1"
	git -C "$repo" symbolic-ref --delete refs/remotes/origin/HEAD

	run_hook 'git commit --message "Add a feature"' "$repo/.claude/worktrees/agent-1"

	assert_asked
	assert_output --partial 'refs/remotes/origin/HEAD'
}

@test "the default branch comes from the remote's HEAD, not a fixed name" {
	git -C "$repo" update-ref refs/remotes/origin/trunk HEAD
	git -C "$repo" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/trunk
	git -C "$repo" branch trunk
	git -C "$repo" switch --quiet --create feature
	git -C "$repo" worktree add --quiet "$repo/.claude/worktrees/agent-1" main
	git -C "$repo" worktree add --quiet "$repo/.claude/worktrees/agent-2" trunk

	run_hook 'git commit --message "Add a feature"' "$repo/.claude/worktrees/agent-1"
	assert_allowed

	run_hook 'git commit --message "Add a feature"' "$repo/.claude/worktrees/agent-2"
	assert_asked
	assert_output --partial "'trunk'"
}

@test "the default branch comes from the remote the branch pushes to" {
	git -C "$repo" remote add upstream https://github.com/example/upstream.git
	git -C "$repo" update-ref refs/remotes/upstream/feature HEAD
	git -C "$repo" symbolic-ref refs/remotes/upstream/HEAD refs/remotes/upstream/feature
	git -C "$repo" worktree add --quiet -b feature "$repo/.claude/worktrees/agent-1"
	git -C "$repo" config branch.feature.pushRemote upstream

	run_hook 'git commit --message "Add a feature"' "$repo/.claude/worktrees/agent-1"

	assert_asked
	assert_output --partial "'upstream'"
}

@test "a commit on a detached HEAD inside an agent worktree asks first" {
	git -C "$repo" worktree add --quiet --detach "$repo/.claude/worktrees/agent-1"

	run_hook 'git commit --message "Add a feature"' "$repo/.claude/worktrees/agent-1"

	assert_asked
	assert_output --partial 'detached'
}

@test "a commit asks first after prefixes, global options, and inside compound commands" {
	git -C "$repo" switch --quiet --create feature
	local command

	for command in 'git add . && git commit --message "x"' 'git status; git commit --message "x"' $'git add .\ngit commit --message "x"' '(git commit --message "x")' 'echo $(git commit --message "x")' 'GIT_TRACE=1 git commit --message "x"' 'env GIT_TRACE=1 git commit --message "x"' 'command git commit --message "x"' 'git -c user.name=x --no-pager commit --message "x"' 'git --git-dir=.git commit --message "x"' '/usr/bin/git commit --message "x"' $'git commit \\\n\t--message "x"' 'git commit --message "x" > commit.log 2>&1'; do
		run_hook "$command"

		assert_asked
	done
}

@test "git -C and an earlier cd decide which checkout a commit lands in" {
	git -C "$repo" worktree add --quiet -b worktree-agent-1 "$repo/.claude/worktrees/agent-1"
	local agent_worktree="$repo/.claude/worktrees/agent-1"

	run_hook "git -C $agent_worktree commit --message x" "$test_temp_dir"
	assert_allowed

	run_hook 'git -C repo/.claude/worktrees/agent-1 commit --message x' "$test_temp_dir"
	assert_allowed

	run_hook 'cd .claude/worktrees/agent-1 && git commit --message x'
	assert_allowed

	run_hook "git -C $repo commit --message x" "$agent_worktree"
	assert_asked

	run_hook "cd $repo && git commit --message x" "$agent_worktree"
	assert_asked

	run_hook 'git commit --message x && cd ../../.. && git commit --message y' "$agent_worktree"
	assert_asked
}

@test "a commit outside any repository asks first" {
	run_hook 'git commit --message x' "$test_temp_dir"

	assert_asked
}

@test "commits mentioned in quoted text or heredoc bodies pass silently" {
	git -C "$repo" switch --quiet --create feature
	local command

	for command in 'echo "git commit --message x"' "gh issue comment 1 --body 'run git commit; then push'" $'gh issue comment 1 --body-file - <<\'EOF\'\ngit commit --message x\nEOF'; do
		run_hook "$command"

		assert_allowed
	done
}

@test "a bare push asks first on the default branch and passes silently on any other" {
	run_hook 'git push'
	assert_asked 'git push'
	assert_output --partial "'main'"

	git -C "$repo" switch --quiet --create feature

	run_hook 'git push'
	assert_allowed
	assert_equal "$stderr" ''
}

@test "a push whose refspec updates the default branch asks first from any branch" {
	git -C "$repo" switch --quiet --create feature
	local refspec

	for refspec in main HEAD:main :main feature:refs/heads/main 'refs/heads/*:refs/heads/*'; do
		run_hook "git push origin $refspec"

		assert_asked 'git push'
	done

	for refspec in feature HEAD main:feature; do
		run_hook "git push origin $refspec"

		assert_allowed
	done
}

@test "git -C decides which repository's default branch a push is checked against" {
	run_hook "git -C $repo push origin HEAD:main" "$test_temp_dir"
	assert_asked 'git push'

	run_hook "git -C $repo push" "$test_temp_dir"
	assert_asked 'git push'
}

@test "a push is checked against the remote's HEAD, not a fixed name" {
	git -C "$repo" update-ref refs/remotes/origin/trunk HEAD
	git -C "$repo" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/trunk

	run_hook 'git push origin HEAD:trunk'
	assert_asked 'git push'
	assert_output --partial "'trunk'"

	run_hook 'git push origin HEAD:main'
	assert_allowed
}

@test "a push asks first when the remote's default branch is unset" {
	git -C "$repo" switch --quiet --create feature
	git -C "$repo" symbolic-ref --delete refs/remotes/origin/HEAD

	run_hook 'git push origin feature'

	assert_asked 'git push'
	assert_output --partial 'git remote set-head origin'
}

@test "a push to a URL asks first without suggesting git remote set-head" {
	git -C "$repo" switch --quiet --create feature

	run_hook 'git push https://github.com/example/project.git feature'

	assert_asked 'git push'
	refute_output --partial 'set-head'
}

@test "pushing every branch asks first, and pushing only tags passes silently" {
	git -C "$repo" switch --quiet --create feature
	local flag

	for flag in --all --mirror --branches; do
		run_hook "git push $flag origin"

		assert_asked 'git push'
		assert_output --partial "$flag"
	done

	run_hook 'git push --tags origin'
	assert_allowed
}

@test "a force push is refused on any branch" {
	git -C "$repo" switch --quiet --create feature
	local command

	for command in 'git push --force' 'git push -f origin feature' 'git push -uf origin feature' 'git push --force-with-lease' 'git push --force-with-lease=feature origin feature' 'git push origin +feature' 'git push origin +HEAD:main'; do
		run_hook "$command"

		assert_denied 'force'
	done
}

@test "a force push is refused even after an earlier action in the same command asks first" {
	local command

	for command in 'git commit --message x && git push --force origin feature' 'git push origin HEAD:main; git push -f origin feature' 'gh pr create --fill && git push origin +feature'; do
		run_hook "$command"

		assert_denied 'force'
	done
}

@test "opening or merging a pull request asks first" {
	local command

	for command in 'gh pr create --fill' 'gh pr new --title x --body y' 'gh pr merge 61 --squash' '/opt/homebrew/bin/gh pr merge --auto' 'git push origin feature && gh pr create --fill'; do
		run_hook "$command"

		assert_asked 'gh pr'
	done
}

@test "a repository flag before or after pr does not hide opening or merging a pull request" {
	local command

	for command in 'gh -R owner/repo pr create --fill' 'gh --repo owner/repo pr merge 61' 'gh --repo=owner/repo pr new' 'gh pr -R owner/repo merge 61' 'gh pr --repo owner/repo create'; do
		run_hook "$command"

		assert_asked 'gh pr'
	done
}

@test "other pull request commands pass silently" {
	local command

	for command in 'gh pr view 61' 'gh pr list --state open' 'gh pr checks 61' 'gh pr diff 61' 'gh issue create --title "gh pr merge"'; do
		run_hook "$command"

		assert_allowed
	done
}

@test "a tool call other than Bash passes silently" {
	run --separate-stderr "$hook" <<< '{"hook_event_name": "PreToolUse", "tool_name": "Read", "tool_input": {"file_path": "/etc/hosts"}}'

	assert_allowed
	assert_equal "$stderr" ''
}

@test "unreadable hook input is allowed with a warning on stderr" {
	local input

	for input in 'this is not json' '{"tool_name": "Bash", "tool_input": {}}'; do
		run --separate-stderr "$hook" <<< "$input"

		assert_allowed
		assert_regex "$stderr" 'git-checkpoint\.sh: .*allowing'
	done
}

@test "a commit is allowed with a warning on stderr when jq is missing" {
	gmkdir "$test_temp_dir/no-jq"

	run --separate-stderr env PATH="$test_temp_dir/no-jq" "$BASH" "$hook" <<< '{"tool_name": "Bash", "tool_input": {"command": "git commit --message x"}}'

	assert_allowed
	assert_regex "$stderr" 'git-checkpoint\.sh: jq .*allowing'
}

@test "a commit is allowed with a warning on stderr when the library is missing" {
	gcp "$hook" "$test_temp_dir/git-checkpoint.sh"

	run --separate-stderr "$test_temp_dir/git-checkpoint.sh" <<< '{"tool_name": "Bash", "tool_input": {"command": "git commit --message x"}}'

	assert_allowed
	assert_regex "$stderr" 'git-checkpoint\.sh: .*library.*allowing'
}
