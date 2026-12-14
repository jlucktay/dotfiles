#!/usr/bin/env bash
# Claude Code Stop hook: names the first-person words in Claude's last reply and in the last turn's thinking as feedback for the turns that follow; with the argument `block`, it instead blocks a stop whose reply has them, once per stop, so the reply is restated.
# shellcheck disable=SC2016 # the single-quoted strings are jq programs, and jq expands their $ names
set -uo pipefail

script_name=${BASH_SOURCE[0]##*/}

readonly word_defs='
	def first_person: "(?<![\\w/-])(?:(?:I|[Ww]e)(?:[\u0027\u2019](?:d|m|ll|ve|re))?|[Ll]et[\u0027\u2019]s|[Mm]e|[Mm]y|[Mm]ine|[Mm]yself|[Uu]s|[Oo]ur|[Oo]urs|[Oo]urselves)(?![\\w/-])";
	def strip_blockquotes: gsub("(?:^|\n)[ \\t]*>[^\\n]*"; " ");
	def strip_code_spans: gsub("(?<fence>`+)[\\s\\S]*?\\k<fence>"; " ");
	def strip_double_quotes: gsub("(?:(?<![^\\s(])\"(?=\\S)[^\"\\n]*(?<!\\s)\"|“[^“”\\n]*”)"; " ");
	def first_person_words: [strings | strip_blockquotes | strip_code_spans | strip_double_quotes | match(first_person; "g").string] | reduce .[] as $word ([]; if any(.[]; . == $word) then . else . + [$word] end);
	def reply_words: (.last_assistant_message // "") | first_person_words;
	def word_list: map(@json) | join(", ");
'

readonly last_turn_thinking_words='
	def human_prompt: .type == "user" and (.message.content | type) == "string";

	. as $entries
	| (map(human_prompt) | rindex(true) // -1) as $start
	| [$entries[$start + 1:][] | select(.type == "assistant") | .message.content[]? | select(.type == "thinking") | .thinking]
	| join("\n")
	| first_person_words
'

readonly feedback='
	reply_words as $reply
	| select(($reply + $thinking) | length > 0)
	| [
		(if ($reply | length) > 0 then "The last reply used first-person words: \($reply | word_list)." else empty end),
		(if ($thinking | length) > 0 then "The thinking in the last turn used first-person words: \($thinking | word_list)." else empty end),
		"Write later replies and thinking without first-person pronouns."
	]
	| {hookSpecificOutput: {hookEventName: "Stop", additionalContext: join(" ")}}
'

readonly block='
	select(.stop_hook_active != true)
	| reply_words as $reply
	| select(($reply | length) > 0)
	| {decision: "block", reason: "The reply used first-person words: \($reply | word_list). Restate the reply without first-person pronouns."}
'

pass_with_warning() {
	echo >&2 "$script_name: $1; passing"
	exit 0
}

main() {
	command -v jq &> /dev/null || pass_with_warning "jq is not installed"

	local input transcript thinking='[]'
	input=$(gcat) || pass_with_warning "could not read the hook input"

	if [[ ${1:-} == block ]]; then
		jq --compact-output "$word_defs $block" <<< "$input" 2> /dev/null || pass_with_warning "could not parse the hook input as JSON"

		return
	fi

	transcript=$(jq --raw-output '.transcript_path // empty' <<< "$input" 2> /dev/null) || pass_with_warning "could not parse the hook input as JSON"

	if [[ -n $transcript && -r $transcript ]]; then
		thinking=$(jq --slurp --compact-output "$word_defs $last_turn_thinking_words" "$transcript" 2> /dev/null) || thinking='[]'
	fi

	jq --compact-output --argjson thinking "$thinking" "$word_defs $feedback" <<< "$input" 2> /dev/null || pass_with_warning "could not parse the hook input as JSON"
}

main "$@"
