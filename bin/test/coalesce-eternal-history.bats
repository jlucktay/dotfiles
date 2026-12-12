# shellcheck disable=SC2312
load "test_helper/bats-assert/load"
load "test_helper/bats-file/load"
load "test_helper/bats-support/load"

setup() {
	source_dir="$(cd "$(gdirname "${BATS_TEST_FILENAME:?}")" &> /dev/null && pwd)"
	test_temp_dir="$(temp_make)"

	# shellcheck source-path=SCRIPTDIR/../.. source=coalesce-eternal-history.sh
	source "$source_dir/../../coalesce-eternal-history.sh"
}

teardown() {
	gchmod --recursive u+w "$test_temp_dir"
	temp_del "$test_temp_dir"
}

@test "a single history passes through with its multi-line command intact" {
	printf '%s\n' \
		'#1700000000' \
		'git status' \
		'#1700000010' \
		'cat <<EOF' \
		'hello' \
		'EOF' \
		> "$test_temp_dir/one"

	run coalesce_histories "$test_temp_dir/one"

	assert_success
	assert_output "$(printf '%s\n' \
		'#1700000000' \
		'git status' \
		'#1700000010' \
		'cat <<EOF' \
		'hello' \
		'EOF')"
}

@test "histories from two machines interleave by timestamp" {
	printf '%s\n' \
		'#1700000000' \
		'ls' \
		'#1700000300' \
		'pwd' \
		> "$test_temp_dir/work"
	printf '%s\n' \
		'#1700000200' \
		'for f in a b; do' \
		'  echo hi' \
		'done' \
		> "$test_temp_dir/personal"

	run coalesce_histories "$test_temp_dir/work" "$test_temp_dir/personal"

	assert_success
	assert_output "$(printf '%s\n' \
		'#1700000000' \
		'ls' \
		'#1700000200' \
		'for f in a b; do' \
		'  echo hi' \
		'done' \
		'#1700000300' \
		'pwd')"
}

@test "lines before a later file's first timestamp stay a separate entry" {
	printf '%s\n' \
		'#1700000100' \
		'ls' \
		> "$test_temp_dir/work"
	printf '%s\n' \
		'echo untimed' \
		'#1700000200' \
		'pwd' \
		> "$test_temp_dir/personal"

	run coalesce_histories "$test_temp_dir/work" "$test_temp_dir/personal"

	assert_success
	assert_output "$(printf '%s\n' \
		'#0' \
		'echo untimed' \
		'#1700000100' \
		'ls' \
		'#1700000200' \
		'pwd')"
}

@test "multi-line commands are compared whole" {
	printf '%s\n' \
		'#1700000100' \
		'for f in a b; do' \
		'  echo one' \
		'done' \
		'#1700000200' \
		'for f in a b; do' \
		'  echo two' \
		'done' \
		> "$test_temp_dir/work"
	printf '%s\n' \
		'#1700000300' \
		'for f in a b; do' \
		'  echo one' \
		'done' \
		> "$test_temp_dir/personal"

	run coalesce_histories "$test_temp_dir/work" "$test_temp_dir/personal"

	assert_success
	assert_output "$(printf '%s\n' \
		'#1700000200' \
		'for f in a b; do' \
		'  echo two' \
		'done' \
		'#1700000300' \
		'for f in a b; do' \
		'  echo one' \
		'done')"
}

@test "a command run on several machines keeps only its latest run" {
	printf '%s\n' \
		'#1700000100' \
		'git status' \
		'#1700000300' \
		'make test' \
		> "$test_temp_dir/work"
	printf '%s\n' \
		'#1700000200' \
		'git status' \
		'#1700000400' \
		'git  status' \
		> "$test_temp_dir/personal"

	run coalesce_histories "$test_temp_dir/work" "$test_temp_dir/personal"

	assert_success
	assert_output "$(printf '%s\n' \
		'#1700000200' \
		'git status' \
		'#1700000300' \
		'make test' \
		'#1700000400' \
		'git  status')"
}
