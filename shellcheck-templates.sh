#!/usr/bin/env bash
set -euo pipefail

shellcheck_flags=()
templates=()

for arg in "$@"; do
	if [[ $arg == -* ]]; then
		shellcheck_flags+=("$arg")
	else
		templates+=("$arg")
	fi
done

declare -i status=0

for template in ${templates[@]+"${templates[@]}"}; do
	printf "Rendering template '%s'...\n" "$template"

	if ! rendered=$(chezmoi --source="$PWD" execute-template < "$template"); then
		((++status))

		continue
	fi

	printf "Checking render of template '%s':\n" "$template"

	if ! shellcheck ${shellcheck_flags[@]+"${shellcheck_flags[@]}"} - <<< "$rendered"; then
		((++status))
	fi
done

exit "$status"
