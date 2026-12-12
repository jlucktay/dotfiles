# shellcheck disable=SC2154,SC2312
bats_require_minimum_version 1.5.0

load "test_helper/bats-assert/load"
load "test_helper/bats-file/load"
load "test_helper/bats-support/load"

setup() {
	source_dir="$(cd "$(gdirname "${BATS_TEST_FILENAME:?}")" &> /dev/null && pwd)"
	# shellcheck source=dot_claude/hooks/lib/git-command.sh
	source "$source_dir/../../dot_claude/hooks/lib/git-command.sh"
	test_temp_dir="$(temp_make)"

	export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
	export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.com GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.com

	repo="$test_temp_dir/repo"
	git init --quiet --initial-branch=feature "$repo"
	git -C "$repo" remote add origin https://github.com/example/project.git
	git -C "$repo" remote add upstream https://github.com/example/upstream.git
}

teardown() {
	gchmod --recursive u+w "$test_temp_dir"
	temp_del "$test_temp_dir"
}

@test "a push names its remote by position, by --repo, or through the branch's push configuration" {
	gitcmd_parse_push "$repo" upstream feature
	assert_equal "$gitcmd_push_remote" upstream

	gitcmd_parse_push "$repo" --repo=upstream
	assert_equal "$gitcmd_push_remote" upstream

	gitcmd_parse_push "$repo"
	assert_equal "$gitcmd_push_remote" origin

	git -C "$repo" config branch.feature.pushRemote upstream
	gitcmd_parse_push "$repo"
	assert_equal "$gitcmd_push_remote" upstream
}

@test "each refspec maps to the branch it updates, and no refspec updates the current branch" {
	gitcmd_parse_push "$repo" origin HEAD +topic:main refs/heads/release :old
	assert_equal "${gitcmd_push_refspecs[*]}" 'HEAD +topic:main refs/heads/release :old'
	assert_equal "${gitcmd_push_destinations[*]}" 'feature main release old'
	assert_equal "$gitcmd_push_branch" feature

	gitcmd_parse_push "$repo" --set-upstream origin
	assert_equal "${#gitcmd_push_refspecs[@]}" 0
	assert_equal "${gitcmd_push_destinations[*]}" feature
}

@test "pushing tags or every branch updates no single branch" {
	local flag

	gitcmd_parse_push "$repo" --tags origin
	assert_equal "$gitcmd_push_tags" true
	assert_equal "${#gitcmd_push_destinations[@]}" 0

	for flag in --all --mirror --branches; do
		gitcmd_parse_push "$repo" origin "$flag"
		assert_equal "$gitcmd_push_every_branch_flag" "$flag"
		assert_equal "${#gitcmd_push_destinations[@]}" 0
	done
}

@test "a push forces through a force flag or a refspec starting with +" {
	local -a arguments
	local spelling

	for spelling in '--force' '-f' '-uf' '--force-with-lease' '--force-with-lease=main' 'origin +feature' 'origin feature +topic:main'; do
		read -r -a arguments <<< "$spelling"
		gitcmd_parse_push "$repo" "${arguments[@]}"
		assert_equal "$spelling: $gitcmd_push_force" "$spelling: true"
	done

	for spelling in 'origin feature' '--follow-tags origin' '-u origin feature' '-o ci.skip origin' '--force-if-includes origin feature'; do
		read -r -a arguments <<< "$spelling"
		gitcmd_parse_push "$repo" "${arguments[@]}"
		assert_equal "$spelling: $gitcmd_push_force" "$spelling: false"
	done
}

@test "the default branch is the one the remote's HEAD names, and unknown when that is unset" {
	git -C "$repo" commit --quiet --allow-empty --message 'Initial commit'
	git -C "$repo" update-ref refs/remotes/upstream/trunk HEAD
	git -C "$repo" symbolic-ref refs/remotes/upstream/HEAD refs/remotes/upstream/trunk

	run gitcmd_default_branch "$repo" upstream
	assert_success
	assert_output trunk

	run gitcmd_default_branch "$repo" origin
	assert_failure
	assert_output ''
}
