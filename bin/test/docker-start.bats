# shellcheck disable=SC2016,SC2312
bats_require_minimum_version 1.5.0

load "test_helper/bats-assert/load"
load "test_helper/bats-file/load"
load "test_helper/bats-support/load"

setup() {
	source_dir="$(cd "$(gdirname "${BATS_TEST_FILENAME:?}")" &> /dev/null && pwd)"
	docker_start="$source_dir/../executable_docker-start.sh"
	test_temp_dir="$(temp_make)"
	export VM_RUNNING="$test_temp_dir/vm-running"
	gmkdir "$test_temp_dir/bin"

	stub colima '[[ $* == start ]] && gtouch "$VM_RUNNING"'
	stub docker 'if [[ ! -e $VM_RUNNING ]]; then
	echo >&2 "failed to connect to the docker API at unix:///colima/docker.sock"
	exit 1
fi'

	PATH="$test_temp_dir/bin:$PATH"
}

teardown() {
	gchmod --recursive u+w "$test_temp_dir"
	temp_del "$test_temp_dir"
}

stub() {
	printf '#!/usr/bin/env bash\n%s\n' "$2" > "$test_temp_dir/bin/$1"
	gchmod +x "$test_temp_dir/bin/$1"
}

@test "starting Docker starts Colima's VM" {
	run gtimeout 5 bash "$docker_start"

	assert_success
	assert_file_exists "$VM_RUNNING"
}

@test "an unreachable Docker daemon fails with Docker's own error" {
	stub colima 'exit 0'

	run gtimeout 5 bash "$docker_start"

	assert_failure 1
	assert_output --partial 'failed to connect to the docker API'
}

@test "a failed Colima start stops the script with only Colima's error" {
	stub colima 'echo >&2 "level=fatal msg=\"error starting vm: error at '"'starting'"': exit status 1\""
exit 1'

	run gtimeout 5 bash "$docker_start"

	assert_failure 1
	assert_output --partial 'error starting vm'
	refute_output --partial 'failed to connect to the docker API'
}
