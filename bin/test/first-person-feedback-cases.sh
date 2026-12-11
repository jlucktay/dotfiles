#!/usr/bin/env bash
# Runs each message in the first-person feedback test set through the Stop hook and prints the words it expects, finds, and ideally would find.
set -euo pipefail

script_name=${BASH_SOURCE[0]##*/}
script_dirname="$(gdirname "${BASH_SOURCE[0]}")"
script_dir="$(cd "$script_dirname" &> /dev/null && pwd)"

readonly hook="$script_dir/../../dot_claude/hooks/executable_first-person-feedback.sh"
readonly row_format='%-6s %-13s %-34s %-30s %-30s %-30s %s\n'

main() {
	local cases=${1:-$script_dir/first-person-feedback-cases.json}
	local case_lines case_json input response row failures=0
	local -a fields

	case_lines=$(jq --compact-output '.[]' "$cases") || {
		echo >&2 "$script_name: cannot read the test set '$cases' as a JSON array"
		exit 2
	}
	[[ -n $case_lines ]] || {
		echo >&2 "$script_name: the test set '$cases' is empty"
		exit 2
	}

	# shellcheck disable=SC2059 # the format string is a constant
	printf "$row_format" STATUS KIND CASE EXPECTED ACTUAL IDEAL MEETS-IDEAL

	while IFS= read -r case_json; do
		input=$(jq --compact-output '{hook_event_name: "Stop", stop_hook_active: false, last_assistant_message: .message}' <<< "$case_json")
		response=$("$hook" <<< "$input")

		row=$(jq --slurp --raw-output --argjson case "$case_json" '
			def display_list: if length == 0 then "-" else join(",") end;

			[.[0].hookSpecificOutput.additionalContext // "" | scan("\"([^\"]+)\"") | .[0]] as $actual
			| [
				(if $actual == $case.expected then "pass" else "FAIL" end),
				$case.kind,
				$case.name,
				($case.expected | display_list),
				($actual | display_list),
				($case.ideal | display_list),
				(if $actual == $case.ideal then "yes" else "no" end)
			]
			| join("\t")
		' <<< "$response")

		IFS=$'\t' read -r -a fields <<< "$row"
		# shellcheck disable=SC2059 # the format string is a constant
		printf "$row_format" "${fields[@]}"

		[[ ${fields[0]} == pass ]] || failures=$((failures + 1))
	done <<< "$case_lines"

	if ((failures > 0)); then
		echo >&2 "$script_name: $failures message(s) did not get the expected result"
		exit 1
	fi
}

main "$@"
