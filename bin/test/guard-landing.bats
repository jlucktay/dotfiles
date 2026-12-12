# shellcheck disable=SC2016,SC2312
bats_require_minimum_version 1.5.0

load "test_helper/bats-assert/load"
load "test_helper/bats-file/load"
load "test_helper/bats-support/load"

setup() {
	source_dir="$(cd "$(gdirname "${BATS_TEST_FILENAME:?}")" &> /dev/null && pwd)"
	hook="$source_dir/../../.claude/hooks/guard-landing.sh"
	test_temp_dir="$(temp_make)"

	repo="$test_temp_dir/repo"
	git init --quiet --initial-branch=main "$repo"
	git -C "$repo" remote add origin https://github.com/jlucktay/dotfiles.git
	git -C "$repo" remote add direct git@github.com-dotfiles-direct:jlucktay/dotfiles.git
	git -C "$repo" remote add aliased ssh://git@github.com-dotfiles-direct/jlucktay/dotfiles.git
}

teardown() {
	gchmod --recursive u+w "$test_temp_dir"
	temp_del "$test_temp_dir"
}

on_branch() {
	git -C "$repo" symbolic-ref HEAD "refs/heads/$1"
}

run_hook() {
	local command=$1 cwd=${2:-$repo} input

	input=$(jq --null-input --arg command "$command" --arg cwd "$cwd" '{session_id: "test", hook_event_name: "PreToolUse", tool_name: "Bash", tool_input: {command: $command}, cwd: $cwd}')
	run --separate-stderr "$hook" <<< "$input"
}

assert_denied() {
	assert_success
	assert_equal "$(jq --raw-output '.hookSpecificOutput.permissionDecision' <<< "$output")" deny
	assert_equal "$(jq --raw-output '.hookSpecificOutput.hookEventName' <<< "$output")" PreToolUse
}

assert_allowed() {
	assert_success
	assert_output ''
}

@test "an unrelated command passes silently" {
	on_branch feature

	run_hook 'git status'

	assert_allowed
	assert_equal "$stderr" ''
}

@test "a tool call other than Bash passes silently" {
	run --separate-stderr "$hook" <<< '{"hook_event_name": "PreToolUse", "tool_name": "Read", "tool_input": {"file_path": "/etc/hosts"}}'

	assert_allowed
}

@test "malformed hook input is allowed with a warning on stderr" {
	run --separate-stderr "$hook" <<< 'this is not json'

	assert_allowed
	assert_regex "$stderr" 'guard-landing\.sh: .*allowing'
}

@test "hook input without a command is allowed with a warning on stderr" {
	run --separate-stderr "$hook" <<< '{"tool_name": "Bash", "tool_input": {}}'

	assert_allowed
	assert_regex "$stderr" 'guard-landing\.sh: .*allowing'
}

@test "a refused push is allowed with a warning on stderr when jq is missing" {
	gmkdir "$test_temp_dir/no-jq"

	run --separate-stderr env PATH="$test_temp_dir/no-jq" "$BASH" "$hook" <<< '{"tool_name": "Bash", "tool_input": {"command": "git push origin HEAD:main"}}'

	assert_allowed
	assert_regex "$stderr" 'guard-landing\.sh: jq .*allowing'
}

@test "a push to the direct remote is refused" {
	on_branch feature

	run_hook 'git push direct feature'

	assert_denied
	assert_output --partial 'direct'
}

@test "a push to a URL on the direct-push host is refused" {
	on_branch feature

	run_hook 'git push git@github.com-dotfiles-direct:jlucktay/dotfiles.git feature'

	assert_denied
}

@test "a push to another remote whose URL is on the direct-push host is refused" {
	on_branch feature

	run_hook 'git push aliased feature'

	assert_denied
}

@test "a push naming the direct remote through --repo is refused" {
	on_branch feature

	run_hook 'git push --repo=direct'

	assert_denied
}

@test "a push with no remote is refused when the branch pushes to the direct remote by default" {
	on_branch feature
	git -C "$repo" config branch.feature.pushRemote direct

	run_hook 'git push'

	assert_denied
}

@test "pushing a worktree branch to origin passes silently" {
	on_branch worktree-issue-26

	run_hook 'git push --set-upstream origin worktree-issue-26'

	assert_allowed
}

@test "a push whose refspec resolves to main is refused" {
	on_branch feature
	local refspec

	for refspec in main HEAD:main +feature:main :main feature:refs/heads/main refs/heads/main 'refs/heads/*:refs/heads/*'; do
		run_hook "git push origin $refspec"

		assert_denied
		assert_output --partial 'main'
	done
}

@test "deleting main on the remote is refused" {
	on_branch feature

	run_hook 'git push --delete origin main'

	assert_denied
}

@test "pushing every branch is refused" {
	on_branch feature
	local flag

	for flag in --all --mirror --branches; do
		run_hook "git push origin $flag"

		assert_denied
	done
}

@test "pushing HEAD is refused on main and allowed on any other branch" {
	on_branch main
	run_hook 'git push origin HEAD'
	assert_denied

	on_branch feature
	run_hook 'git push origin HEAD'
	assert_allowed
}

@test "a push with no refspec is refused on main and allowed on any other branch" {
	local command

	for command in 'git push' 'git push origin' 'git push --force-with-lease origin'; do
		on_branch main
		run_hook "$command"
		assert_denied

		on_branch feature
		run_hook "$command"
		assert_allowed
	done
}

@test "pushing main's commits to another branch passes silently" {
	on_branch main

	run_hook 'git push origin main:feature'

	assert_allowed
}

@test "a refused push is refused inside a compound command" {
	on_branch feature
	local separator

	for separator in ' ; ' ' && ' ' || ' ' | ' $'\n'; do
		run_hook "git status${separator}git push origin HEAD:main"

		assert_denied
	done
}

@test "a refused push is refused inside a subshell, a command substitution, a compound command, or after a prefix" {
	on_branch feature
	local command

	for command in '(git fetch && git push origin HEAD:main)' 'echo $(git push origin HEAD:main)' 'echo `git push origin HEAD:main`' 'GIT_TRACE=1 git push origin HEAD:main' '{ git push origin HEAD:main; }' 'if true; then git push origin HEAD:main; fi' 'command git push origin HEAD:main'; do
		run_hook "$command"

		assert_denied
	done
}

@test "a push split over continuation lines is refused" {
	on_branch feature

	run_hook $'git push \\\n\torigin \\\n\tHEAD:main'

	assert_denied
}

@test "git -C resolves against the working directory" {
	on_branch main
	gmkdir "$test_temp_dir/elsewhere"

	run_hook 'git -C repo push' "$test_temp_dir"
	assert_denied

	run_hook "git -C $repo push" "$test_temp_dir/elsewhere"
	assert_denied

	run_hook 'git -C .. -C repo push' "$test_temp_dir/elsewhere"
	assert_denied

	on_branch feature
	run_hook 'git -C repo push' "$test_temp_dir"
	assert_allowed
}

@test "a cd earlier in the command moves the working directory for a later push" {
	on_branch main

	run_hook 'cd repo && git push' "$test_temp_dir"

	assert_denied
}

@test "a refused direct-remote push is refused through git -C inside a compound command" {
	on_branch feature

	run_hook 'git fetch --all --prune; git -C repo push direct' "$test_temp_dir"

	assert_denied
}

@test "a heredoc body that mentions a refused push passes silently" {
	on_branch feature

	run_hook $'git commit --file - <<\'EOF\'\nAgents never run\ngit push origin main\nEOF\ngh pr create --body-file - <<-MSG\n\tgit push --all\n\tMSG'

	assert_allowed
}

@test "a push with redirected output passes silently on a worktree branch" {
	on_branch feature

	run_hook 'git push --set-upstream origin feature 2>&1 | tee push.log >/dev/null'

	assert_allowed
}

@test "a refused push with a redirect written onto its last word is refused" {
	on_branch feature
	local command

	for command in 'git push origin HEAD:main>/dev/null' 'git push origin HEAD:main 2>/dev/null' 'git push origin HEAD:main&>push.log'; do
		run_hook "$command"

		assert_denied
	done
}

@test "separators and refused pushes inside quoted text pass silently" {
	on_branch feature
	local command

	for command in 'git commit --message "docs; git push origin main"' "gh pr create --title 'x && git push origin main'" $'git commit --message "Guard main\n\ngit push origin HEAD:main is refused"' 'gh pr create --body "Refuses `git push origin HEAD:main` (and --all) | done"' 'git commit --message "say \"hi; git push --all\" twice"'; do
		run_hook "$command"

		assert_allowed
	done
}

@test "a quoted refspec or remote that resolves to a refused push is refused" {
	on_branch feature
	local command

	for command in 'git push origin "HEAD:main"' "git push 'direct' feature" 'git push origin "refs/heads/main"'; do
		run_hook "$command"

		assert_denied
	done
}

@test "the direct-push host matches regardless of case" {
	on_branch feature

	run_hook 'git push git@GitHub.com-Dotfiles-Direct:jlucktay/dotfiles.git feature'

	assert_denied
}

@test "a value-taking push option does not hide the remote or the refspec" {
	on_branch main

	run_hook 'git push --recurse-submodules no origin'

	assert_denied
}

@test "pushing tags with no refspec passes silently on main" {
	on_branch main

	run_hook 'git push --tags origin'

	assert_allowed
}

@test "a gh api write to the ruleset, deploy keys or branch protection is refused" {
	local command

	for command in 'gh api --method PUT repos/jlucktay/dotfiles/rulesets/123 --input ruleset.json' 'gh api -X DELETE repos/{owner}/{repo}/rulesets/123' 'gh api -XPATCH /repos/jlucktay/dotfiles/rulesets/123' 'gh api --method=delete repos/jlucktay/dotfiles/keys/42' 'gh api repos/jlucktay/dotfiles/keys -f title=bypass -f key=ssh-ed25519' 'gh api repos/jlucktay/dotfiles/rulesets -F enforcement=disabled' 'gh api repos/{owner}/{repo}/rulesets --raw-field name=loose' 'gh api repos/jlucktay/dotfiles/rulesets --field=name=loose' 'gh api repos/jlucktay/dotfiles/rulesets --input=ruleset.json' 'gh api -X DELETE repos/jlucktay/dotfiles/branches/main/protection' 'gh api --method PUT repos/JLucktay/Dotfiles/branches/main/protection/required_status_checks --input checks.json' 'gh api https://api.github.com/repos/jlucktay/dotfiles/rulesets/1 -X DELETE' 'gh pr list && gh api -X DELETE repos/jlucktay/dotfiles/rulesets/1 --jq .message | cat'; do
		run_hook "$command"

		assert_denied
		assert_output --partial 'gh api'
	done
}

@test "a gh api read, or a write elsewhere, passes silently" {
	local command

	for command in 'gh api repos/jlucktay/dotfiles/rulesets' 'gh api --method GET repos/{owner}/{repo}/rulesets -f includes_parents=true' "gh api repos/jlucktay/dotfiles/rules/branches/main --jq '[.[].type] | sort'" 'gh api --method POST repos/jlucktay/dotfiles/issues -f title=hello' 'gh api -X DELETE repos/someone/else/rulesets/1'; do
		run_hook "$command"

		assert_allowed
	done
}

@test "adding or deleting a deploy key is refused" {
	local subcommand

	for subcommand in 'add key.pub --allow-write' 'delete 42' '-R jlucktay/dotfiles add key.pub' '--repo=jlucktay/dotfiles delete 42' '--repo jlucktay/dotfiles add key.pub'; do
		run_hook "gh repo deploy-key $subcommand"

		assert_denied
		assert_output --partial 'deploy-key'
	done
}

@test "gh repo edit is refused when it changes merge settings" {
	local flag

	for flag in --enable-merge-commit --enable-rebase-merge --enable-rebase-merge=true --enable-squash-merge=false --enable-auto-merge --delete-branch-on-merge=false --allow-update-branch '--default-branch trunk'; do
		run_hook "gh repo edit $flag"

		assert_denied
		assert_output --partial 'gh repo edit'
	done
}

@test "pull request commands, listing deploy keys and other repo edits pass silently" {
	local command

	for command in 'gh pr create --draft --title "Guard main" --body-file body.md' 'gh pr merge --squash --delete-branch' 'gh repo deploy-key list' 'gh repo deploy-key -R jlucktay/dotfiles list' 'gh repo edit --description "dotfiles"'; do
		run_hook "$command"

		assert_allowed
	done
}
