# shellcheck disable=SC2312
bats_require_minimum_version 1.5.0

load "test_helper/bats-assert/load"
load "test_helper/bats-file/load"
load "test_helper/bats-support/load"

setup() {
	source_dir="$(cd "$(gdirname "${BATS_TEST_FILENAME:?}")" &> /dev/null && pwd)"
	bootstrap="$source_dir/../../bootstrap.sh"
	test_temp_dir="$(temp_make)"
	mise_calls="$test_temp_dir/mise-calls"

	export HOME="$test_temp_dir/home"
	export PATH="$test_temp_dir/stubs:$PATH"

	stub "$test_temp_dir/stubs/uname" 'echo Darwin'
	stub "$test_temp_dir/stubs/brew" 'true'
	stub "$test_temp_dir/stubs/scutil" '[[ $* == "--get HostName" ]] && echo some-machine'
	stub "$HOME/bin/mise" "echo \"\$*\" >> '$mise_calls'"
}

teardown() {
	gchmod --recursive u+w "$test_temp_dir"
	temp_del "$test_temp_dir"
}

# Usage: stub <path> <script body>
stub() {
	gmkdir --parents "$(gdirname "$1")"
	printf '#!/usr/bin/env bash\n%s\n' "$2" > "$1"
	gchmod +x "$1"
}

@test "with no HostName set, bootstrap stops before the first apply and shows how to pin one" {
	stub "$test_temp_dir/stubs/scutil" 'echo >&2 "HostName: not set"; exit 1'

	run bash "$bootstrap"

	assert_failure 1
	assert_output 'bootstrap.sh: HostName is not set, so the machine key can change with the network; pin it with "sudo scutil --set HostName <name>", then run this again.'
	assert_file_not_exists "$mise_calls"
}

@test "with a HostName set, bootstrap goes on to the first apply" {
	run bash "$bootstrap"

	assert_success
	assert_file_contains "$mise_calls" 'chezmoi init jlucktay --apply'
}

@test "off macOS, bootstrap doesn't look for a HostName" {
	stub "$test_temp_dir/stubs/uname" 'echo Linux'
	stub "$test_temp_dir/stubs/scutil" 'exit 127'

	run bash "$bootstrap"

	assert_success
	assert_file_contains "$mise_calls" 'chezmoi init jlucktay --apply'
}
