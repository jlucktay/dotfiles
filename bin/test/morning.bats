# shellcheck disable=SC2016,SC2030,SC2031,SC2312
bats_require_minimum_version 1.5.0

load "test_helper/bats-assert/load"
load "test_helper/bats-file/load"
load "test_helper/bats-support/load"

setup() {
	source_dir="$(cd "$(gdirname "${BATS_TEST_FILENAME:?}")" &> /dev/null && pwd)"
	test_temp_dir="$(temp_make)"

	export HOME="$test_temp_dir/home"
	export CALLS="$test_temp_dir/calls"
	export FAKE_DAY=1
	unset GITHUB_TOKEN
	gmkdir --parents "$HOME" "$test_temp_dir/bin" "$test_temp_dir/fakes"
	: > "$CALLS"

	gcp "$source_dir/../executable_morning.sh" "$test_temp_dir/bin/morning.sh"
	gcp --recursive "$source_dir/../lib" "$test_temp_dir/bin/lib"
	gchmod u+x "$test_temp_dir/bin/morning.sh"

	for tool in bash gbasename gdirname; do
		gln --symbolic "$(command -v "$tool")" "$test_temp_dir/fakes/$tool"
	done

	printf '#!/bin/bash\nif [[ $1 == +%%u ]]; then echo "$FAKE_DAY"; else echo now; fi\n' > "$test_temp_dir/fakes/gdate"
	gchmod u+x "$test_temp_dir/fakes/gdate"

	fake mise 'exit 1'
	fake networksetup
	fake curl
	fake open
}

teardown() {
	gchmod --recursive u+w "$test_temp_dir"
	temp_del "$test_temp_dir"
}

# Each fake records its name and arguments in the calls file, then runs the given body.
fake() {
	printf '#!/bin/bash\necho "%s $*" >> "$CALLS"\n%s\n' "$1" "${2:-}" > "$test_temp_dir/fakes/$1"
	gchmod u+x "$test_temp_dir/fakes/$1"
}

# Leaves Homebrew and mise off PATH, so a tool a test doesn't fake is missing even where it is really installed.
run_morning() {
	PATH="$test_temp_dir/fakes:/usr/bin:/bin" run "$test_temp_dir/bin/morning.sh"
}

@test "a machine with none of the optional tools turns wi-fi on and opens the mentions page" {
	run_morning

	assert_success
	run gcat "$CALLS"
	assert_line 'networksetup -setairportpower en0 on'
	assert_line 'open https://github.com/notifications?query=reason%3Amention'
}

@test "topgrade gets the GitHub token from 1Password" {
	fake op 'echo a-token'
	fake topgrade 'echo "token=$GITHUB_TOKEN no_ask=$HOMEBREW_NO_ASK" >> "$CALLS"'

	run_morning

	assert_success
	run gcat "$CALLS"
	assert_line 'token=a-token no_ask=1'
}

@test "a failed 1Password read is reported, and the rest carries on without a token" {
	fake op 'exit 1'
	fake topgrade 'echo "token=${GITHUB_TOKEN-unset}" >> "$CALLS"'

	run_morning

	assert_success
	assert_output --partial 'could not read the GitHub token'
	run gcat "$CALLS"
	assert_line 'token=unset'
}

# Docker whose daemon is down until something creates the docker-up file.
fake_docker() {
	export DOCKER_UP="$test_temp_dir/docker-up"
	fake docker 'if [[ $1 == info ]]; then [[ -e $DOCKER_UP ]]; fi'
}

@test "Colima is started when Docker is down, before topgrade runs" {
	fake_docker
	fake colima ': > "$DOCKER_UP"'
	fake topgrade

	run_morning

	assert_success
	run grep --extended-regexp '^(colima|topgrade)' "$CALLS"
	assert_line --index 0 'colima start'
	assert_line --index 1 --partial 'topgrade'
}

@test "Colima is left alone when Docker is already up" {
	fake_docker
	: > "$DOCKER_UP"
	fake colima

	run_morning

	assert_success
	run gcat "$CALLS"
	refute_line --partial 'colima'
}

@test "Docker is pruned of anything over 30 days old, and of unused anonymous volumes, once Colima is up" {
	fake_docker
	fake colima ': > "$DOCKER_UP"'

	run_morning

	assert_success
	run gcat "$CALLS"
	assert_line 'docker buildx prune --all --filter=until=720h --force --verbose'
	assert_line 'docker system prune --filter=until=720h --force'
	assert_line 'docker volume prune --force'
}

@test "a Colima that fails to start is reported, and only the pruning is passed over" {
	fake_docker
	fake colima 'exit 1'
	fake topgrade

	run_morning

	assert_success
	assert_output --partial 'Colima did not start'
	run gcat "$CALLS"
	refute_line --partial 'prune'
	assert_line --partial 'topgrade'
}

@test "a failed command is reported without gum, and later commands still run" {
	fake_docker
	: > "$DOCKER_UP"
	fake topgrade 'exit 4'

	run_morning

	assert_success
	assert_output --partial 'exit status 4 from command: HOMEBREW_NO_ASK=1 topgrade'
	run gcat "$CALLS"
	assert_line 'docker volume prune --force'
}

@test "the mentions page stays closed at the weekend" {
	FAKE_DAY=6

	run_morning

	assert_success
	run gcat "$CALLS"
	refute_line --partial 'open'
}

@test "topgrade runs without stopping to ask about mise or a failed step" {
	fake topgrade

	run_morning

	assert_success
	run gcat "$CALLS"
	assert_line 'topgrade --no-ask-retry --yes mise'
}
