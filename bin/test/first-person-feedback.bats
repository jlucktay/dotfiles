# shellcheck disable=SC2312
bats_require_minimum_version 1.5.0

load "test_helper/bats-assert/load"
load "test_helper/bats-file/load"
load "test_helper/bats-support/load"

setup() {
	source_dir="$(cd "$(gdirname "${BATS_TEST_FILENAME:?}")" &> /dev/null && pwd)"
	hook="$source_dir/../../dot_claude/hooks/executable_first-person-feedback.sh"
	cases_runner="$source_dir/first-person-feedback-cases.sh"
	test_temp_dir="$(temp_make)"
}

teardown() {
	gchmod --recursive u+w "$test_temp_dir"
	temp_del "$test_temp_dir"
}

run_hook() {
	local input

	input=$(jq --null-input --arg message "$1" '{session_id: "test", hook_event_name: "Stop", stop_hook_active: false, last_assistant_message: $message}')
	run --separate-stderr "$hook" <<< "$input"
}

@test "a message saying 'I refactored' gets feedback naming the word" {
	run_hook 'I refactored the routing package.'

	assert_success
	assert_equal "$(jq --raw-output '.hookSpecificOutput.hookEventName' <<< "$output")" Stop
	assert_regex "$(jq --raw-output '.hookSpecificOutput.additionalContext' <<< "$output")" '"I"'
}

@test "a compliant message produces no output" {
	run_hook 'Refactored the routing package. The tests pass.'

	assert_success
	assert_output ''
	assert_equal "$stderr" ''
}

@test "the feedback never blocks the stop" {
	run_hook 'We should add a retry loop here.'

	assert_success
	assert_equal "$(jq --raw-output 'has("decision") or has("continue")' <<< "$output")" false
}

@test "malformed hook input passes with a warning on stderr" {
	run --separate-stderr "$hook" <<< 'this is not json'

	assert_success
	assert_output ''
	assert_regex "$stderr" 'first-person-feedback\.sh: .*passing'
}

@test "a message with first-person words passes with a warning on stderr when jq is missing" {
	gmkdir "$test_temp_dir/no-jq"

	run --separate-stderr env PATH="$test_temp_dir/no-jq" "$BASH" "$hook" <<< '{"hook_event_name": "Stop", "last_assistant_message": "I refactored it."}'

	assert_success
	assert_output ''
	assert_regex "$stderr" 'jq is not installed'
}

@test "every message in the test set gets the result the placeholder matcher expects" {
	run --separate-stderr "$cases_runner"

	assert_success
	refute_output --partial FAIL
}

@test "the test set runner fails and shows expected against actual for a message that misses its expectation" {
	jq --null-input '[{name: "wrong-expectation", kind: "non-compliant", message: "I refactored it.", expected: [], ideal: ["I"]}]' > "$test_temp_dir/cases.json"

	run --separate-stderr "$cases_runner" "$test_temp_dir/cases.json"

	assert_failure
	assert_line --regexp '^FAIL +non-compliant +wrong-expectation +- +I +I '
}

@test "the test set runner refuses an empty test set" {
	echo '[]' > "$test_temp_dir/cases.json"

	run --separate-stderr "$cases_runner" "$test_temp_dir/cases.json"

	assert_failure 2
	assert_output ''
	assert_regex "$stderr" 'first-person-feedback-cases\.sh: .*empty'
}
