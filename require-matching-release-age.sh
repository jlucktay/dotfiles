#!/usr/bin/env bash
set -euo pipefail

script_name=$(gbasename "${BASH_SOURCE[0]}")

files=(
	dot_config/mise/config.toml.tmpl
	bootstrap.sh
	.github/workflows/bats.yaml
	.github/workflows/pre-commit.yaml
)

# Prints each distinct release age a file sets, skipping comments and the separate age for mise's own updates.
release_ages() {
	gawk '
		/^[[:space:]]*#/ { next }
		{
			gsub(/self_update\.minimum_release_age/, "")

			while (match($0, /(minimum_release_age|MISE_MINIMUM_RELEASE_AGE)"?[[:space:]]*[=:][[:space:]]*["\047]?([^"\047[:space:],}]+)/, found)) {
				if (!seen[found[2]]++) print found[2]

				$0 = substr($0, RSTART + RLENGTH)
			}
		}
	' "$1"
}

report=''
declare -A distinct=()

for file in "${files[@]}"; do
	ages=$(release_ages "$file")
	ages=${ages:-not set}

	while read -r age; do
		distinct[$age]=1
	done <<< "$ages"

	report+=$'\n'"  $file: ${ages//$'\n'/, }"
done

if [[ ${#distinct[@]} -gt 1 || -n ${distinct[not set]+set} ]]; then
	echo >&2 "$script_name: the minimum release age for mise must be the same in every file:$report"

	exit 1
fi
