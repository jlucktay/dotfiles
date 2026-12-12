#!/usr/bin/env bash
# Claude Code Stop hook: names the first-person pronouns in Claude's last message as feedback for the turns that follow, without blocking the stop.
set -uo pipefail

script_name=${BASH_SOURCE[0]##*/}

pass_with_warning() {
	echo >&2 "$script_name: $1; passing"
	exit 0
}

main() {
	command -v jq &> /dev/null || pass_with_warning "jq is not installed"

	local input
	input=$(gcat) || pass_with_warning "could not read the hook input"

	jq --compact-output '
		def first_person: "\\b(?:(?:I|we)(?:[\u0027\u2019](?:d|m|ll|ve|re))?|me|my|mine|myself|us|our|ours|ourselves)\\b";
		def strip_code_spans: gsub("(?<fence>`+)[\\s\\S]*?\\k<fence>"; " ");

		[(.last_assistant_message // "") | strings | strip_code_spans | match(first_person; "gi").string]
		| reduce .[] as $word ([]; if any(.[]; . == $word) then . else . + [$word] end)
		| select(length > 0)
		| {
			hookSpecificOutput: {
				hookEventName: "Stop",
				additionalContext: "The last message used first-person words: \(map(@json) | join(", ")). Write later messages without first-person pronouns."
			}
		}
	' <<< "$input" 2> /dev/null || pass_with_warning "could not parse the hook input as JSON"
}

main "$@"
