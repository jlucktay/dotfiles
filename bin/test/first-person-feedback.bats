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
	hook_args=()
	stop_hook_active=false
}

teardown() {
	gchmod --recursive u+w "$test_temp_dir"
	temp_del "$test_temp_dir"
}

run_hook() {
	local input

	input=$(jq --null-input --arg message "$1" --arg transcript "${2:-}" --argjson active "$stop_hook_active" '{session_id: "test", hook_event_name: "Stop", stop_hook_active: $active, last_assistant_message: $message} + (if $transcript == "" then {} else {transcript_path: $transcript} end)')
	run --separate-stderr "$hook" ${hook_args[@]+"${hook_args[@]}"} <<< "$input"
}

write_transcript() {
	jq --compact-output '.[]' > "$test_temp_dir/transcript.jsonl"
}

@test "first-person words in the last turn's thinking get feedback naming the thinking" {
	write_transcript <<- 'EOF'
		[
			{"type": "user", "message": {"role": "user", "content": "Check the logs."}},
			{"type": "assistant", "message": {"role": "assistant", "content": [{"type": "thinking", "thinking": "I'm going to grep the logs."}, {"type": "tool_use", "id": "t1", "name": "Bash", "input": {}}]}},
			{"type": "user", "message": {"role": "user", "content": [{"type": "tool_result", "tool_use_id": "t1", "content": "ok"}]}},
			{"type": "assistant", "message": {"role": "assistant", "content": [{"type": "thinking", "thinking": "Nothing there, so my answer is short."}, {"type": "text", "text": "Checked the logs."}]}}
		]
	EOF

	run_hook 'Checked the logs.' "$test_temp_dir/transcript.jsonl"

	assert_success
	assert_equal "$(jq --raw-output '.hookSpecificOutput.additionalContext' <<< "$output")" 'The thinking in the last turn used first-person words: "I'\''m", "my". Write later replies and thinking without first-person pronouns.'
}

@test "thinking from an earlier turn gets no feedback" {
	write_transcript <<- 'EOF'
		[
			{"type": "user", "message": {"role": "user", "content": "Check the logs."}},
			{"type": "assistant", "message": {"role": "assistant", "content": [{"type": "thinking", "thinking": "I'll grep the logs."}, {"type": "text", "text": "Checked the logs."}]}},
			{"type": "user", "message": {"role": "user", "content": "Now the metrics."}},
			{"type": "assistant", "message": {"role": "assistant", "content": [{"type": "thinking", "thinking": "Query the metrics next."}, {"type": "text", "text": "Checked the metrics."}]}}
		]
	EOF

	run_hook 'Checked the metrics.' "$test_temp_dir/transcript.jsonl"

	assert_success
	assert_output ''
	assert_equal "$stderr" ''
}

@test "first-person words inside code spans in thinking get no feedback" {
	write_transcript <<- 'EOF'
		[
			{"type": "user", "message": {"role": "user", "content": "Edit the file."}},
			{"type": "assistant", "message": {"role": "assistant", "content": [{"type": "thinking", "thinking": "Use `sed -i` on the `my.conf` file."}, {"type": "text", "text": "Edited the file."}]}}
		]
	EOF

	run_hook 'Edited the file.' "$test_temp_dir/transcript.jsonl"

	assert_success
	assert_output ''
}

@test "a reply and thinking that both break the ban get one sentence each" {
	write_transcript <<- 'EOF'
		[
			{"type": "user", "message": {"role": "user", "content": "Check the logs."}},
			{"type": "assistant", "message": {"role": "assistant", "content": [{"type": "thinking", "thinking": "We need the logs."}, {"type": "text", "text": "I checked the logs."}]}}
		]
	EOF

	run_hook 'I checked the logs.' "$test_temp_dir/transcript.jsonl"

	assert_success
	assert_equal "$(jq --raw-output '.hookSpecificOutput.additionalContext' <<< "$output")" 'The last reply used first-person words: "I". The thinking in the last turn used first-person words: "We". Write later replies and thinking without first-person pronouns.'
}

@test "a missing transcript leaves the reply check working" {
	run_hook 'I refactored it.' "$test_temp_dir/no-such-transcript.jsonl"

	assert_success
	assert_regex "$(jq --raw-output '.hookSpecificOutput.additionalContext' <<< "$output")" '^The last reply used first-person words: "I"\. '
	assert_equal "$stderr" ''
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

@test "in block mode, a reply with first-person words gets a block decision naming each word once" {
	hook_args=(block)
	run_hook 'I think we should retry. I agree, and we can.'

	assert_success
	assert_equal "$(jq --raw-output '.decision' <<< "$output")" block
	assert_equal "$(jq --raw-output '.reason' <<< "$output")" 'The reply used first-person words: "I", "we". Restate the reply without first-person pronouns.'
}

@test "in block mode, a reply with first-person words on a stop that is already a retry gets no block" {
	hook_args=(block)
	stop_hook_active=true
	run_hook 'I think we should retry.'

	assert_success
	assert_output ''
	assert_equal "$stderr" ''
}

@test "a reply with first-person words on a stop that is already a retry still gets feedback" {
	stop_hook_active=true
	run_hook 'I think we should retry.'

	assert_success
	assert_equal "$(jq --raw-output 'has("decision")' <<< "$output")" false
	assert_equal "$(jq --raw-output '.hookSpecificOutput.additionalContext' <<< "$output")" 'The last reply used first-person words: "I", "we". Write later replies and thinking without first-person pronouns.'
}

@test "first-person words only in the last turn's thinking get feedback and never a block" {
	write_transcript <<- 'EOF'
		[
			{"type": "user", "message": {"role": "user", "content": "Check the logs."}},
			{"type": "assistant", "message": {"role": "assistant", "content": [{"type": "thinking", "thinking": "I'll grep the logs."}, {"type": "text", "text": "Checked the logs."}]}}
		]
	EOF

	hook_args=(block)
	run_hook 'Checked the logs.' "$test_temp_dir/transcript.jsonl"

	assert_success
	assert_output ''

	hook_args=()
	run_hook 'Checked the logs.' "$test_temp_dir/transcript.jsonl"

	assert_success
	assert_equal "$(jq --raw-output 'has("decision")' <<< "$output")" false
	assert_equal "$(jq --raw-output '.hookSpecificOutput.additionalContext' <<< "$output")" 'The thinking in the last turn used first-person words: "I'\''ll". Write later replies and thinking without first-person pronouns.'
}

@test "a clean reply and clean thinking produce no output in either mode" {
	write_transcript <<- 'EOF'
		[
			{"type": "user", "message": {"role": "user", "content": "Check the logs."}},
			{"type": "assistant", "message": {"role": "assistant", "content": [{"type": "thinking", "thinking": "Grep the logs."}, {"type": "text", "text": "Checked the logs."}]}}
		]
	EOF

	hook_args=(block)
	run_hook 'Checked the logs.' "$test_temp_dir/transcript.jsonl"

	assert_success
	assert_output ''
	assert_equal "$stderr" ''

	hook_args=()
	run_hook 'Checked the logs.' "$test_temp_dir/transcript.jsonl"

	assert_success
	assert_output ''
	assert_equal "$stderr" ''
}

@test "in block mode, malformed hook input passes with a warning on stderr" {
	run --separate-stderr "$hook" block <<< 'this is not json'

	assert_success
	assert_output ''
	assert_regex "$stderr" 'first-person-feedback\.sh: .*passing'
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

@test "every message in the test set gets its expected result" {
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
