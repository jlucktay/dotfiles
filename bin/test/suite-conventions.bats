# shellcheck disable=SC2016,SC2312
bats_require_minimum_version 1.5.0

load "test_helper/bats-assert/load"
load "test_helper/bats-support/load"

setup() {
	suite_dir="$(cd "$(gdirname "${BATS_TEST_FILENAME:?}")" &> /dev/null && pwd)"
}

@test "every suite makes its temporary directory writable on the line before temp_del removes it" {
	run gawk '
		FNR == 1 { previous = "" }
		/^[[:space:]]*temp_del[[:space:]]/ && previous !~ /^[[:space:]]*gchmod --recursive u\+w "\$test_temp_dir"[[:space:]]*$/ { print FILENAME ":" FNR ": " $0 }
		{ previous = $0 }
	' "$suite_dir"/*.bats

	assert_success
	assert_output ''
}
