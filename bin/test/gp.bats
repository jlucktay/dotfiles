# shellcheck disable=SC2312
bats_require_minimum_version 1.5.0

load "test_helper/bats-assert/load"
load "test_helper/bats-file/load"
load "test_helper/bats-support/load"

setup() {
	source_dir="$(cd "$(gdirname "${BATS_TEST_FILENAME:?}")" &> /dev/null && pwd)"
	test_temp_dir="$(temp_make)"

	export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
	export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.com GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.com

	github="$test_temp_dir/github.git"
	git init --quiet --bare --initial-branch=main "$github"

	repo="$test_temp_dir/repo"
	git init --quiet --initial-branch=main "$repo"
	git -C "$repo" commit --quiet --allow-empty --message 'Initial commit'
	git -C "$repo" push --quiet "$github" main

	# shellcheck source=dot_config/profile.d/413.func.gp.sh
	source "$source_dir/../../dot_config/profile.d/413.func.gp.sh"
}

teardown() {
	gchmod --recursive u+w "$test_temp_dir"
	temp_del "$test_temp_dir"
}

make_dotfiles_clone() {
	local direct_url=git@github.com-dotfiles-direct:jlucktay/dotfiles.git

	git -C "$repo" remote add origin "$github"
	git -C "$repo" remote set-url --push origin "$test_temp_dir/rejects-pushes.git"
	git -C "$repo" fetch --quiet origin
	git -C "$repo" remote set-head origin --auto > /dev/null
	git -C "$repo" branch --quiet --set-upstream-to=origin/main main

	git -C "$repo" remote add direct "$direct_url"
	git -C "$repo" config "url.$github.pushInsteadOf" "$direct_url"
}

@test "in a dotfiles clone, gp pushes main through the direct remote and fetches it back through origin" {
	make_dotfiles_clone
	git -C "$repo" commit --quiet --allow-empty --message 'Add a feature'
	local main
	main=$(git -C "$repo" rev-parse main)

	cd "$repo"
	run gp

	assert_success
	assert_equal "$(git -C "$github" rev-parse main)" "$main"
	assert_equal "$(git -C "$repo" rev-parse origin/main)" "$main"
}

@test "in a dotfiles agent worktree on another branch, gp still pushes main and only main" {
	make_dotfiles_clone
	git -C "$repo" commit --quiet --allow-empty --message 'Add a feature'
	local main worktree="$repo/.claude/worktrees/agent-1"
	main=$(git -C "$repo" rev-parse main)
	git -C "$repo" worktree add --quiet -b worktree-agent-1 "$worktree"
	git -C "$worktree" commit --quiet --allow-empty --message 'Work in progress on the worktree branch'

	cd "$worktree"
	run gp

	assert_success
	assert_equal "$(git -C "$github" rev-parse main)" "$main"
	assert_equal "$(git -C "$github" branch --list worktree-agent-1)" ''
}

@test "in a dotfiles agent worktree, a fixup commit on main blocks the push even when the worktree branch has none" {
	make_dotfiles_clone
	local worktree="$repo/.claude/worktrees/agent-1"
	git -C "$repo" worktree add --quiet -b worktree-agent-1 "$worktree" origin/main
	git -C "$repo" commit --quiet --allow-empty --message 'fixup! Initial commit'
	local published
	published=$(git -C "$github" rev-parse main)

	cd "$worktree"
	run gp

	assert_failure
	assert_line --index 0 'WIP!'
	assert_equal "$(git -C "$github" rev-parse main)" "$published"
}

@test "in a dotfiles clone missing origin/main, gp stops with a hint to fetch origin" {
	make_dotfiles_clone
	git -C "$repo" commit --quiet --allow-empty --message 'Add a feature'
	git -C "$repo" update-ref -d refs/remotes/origin/main
	local published
	published=$(git -C "$github" rev-parse main)

	cd "$repo"
	run gp

	assert_failure
	assert_output --partial "If 'origin/main' is MIA, try running \`git fetch origin\`."
	refute_output --partial 'set-head'
	assert_equal "$(git -C "$github" rev-parse main)" "$published"
}

@test "in any other repo, gp hands its arguments to git push, even when that repo has its own direct remote" {
	git -C "$repo" remote add origin "$github"
	git -C "$repo" fetch --quiet origin
	git -C "$repo" remote set-head origin --auto > /dev/null
	git -C "$repo" remote add direct git@github.com:example/project.git
	git -C "$repo" commit --quiet --allow-empty --message 'Add a feature'
	local main
	main=$(git -C "$repo" rev-parse main)

	cd "$repo"
	run gp origin main:release

	assert_success
	assert_equal "$(git -C "$github" rev-parse release)" "$main"
	assert_not_equal "$(git -C "$github" rev-parse main)" "$main"
}
