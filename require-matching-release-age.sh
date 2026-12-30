#!/usr/bin/env bash
set -euo pipefail

script_name=$(gbasename "${BASH_SOURCE[0]}")

files=(
	dot_config/mise/config.toml.tmpl
	bootstrap.sh
	.github/workflows/bats.yaml
	.github/workflows/pre-commit.yaml
)

report=''
declare -A distinct=()

for file in "${files[@]}"; do
	age=$(gsed --quiet --regexp-extended 's/^\s*(minimum_release_age = |MISE_MINIMUM_RELEASE_AGE(=|: ))["'\'']?([^"'\''[:space:]]+).*$/\3/p' "$file")
	age=${age:-not set}
	distinct[$age]=1
	report+=$'\n'"  $file: $age"
done

if [[ ${#distinct[@]} -gt 1 || -n ${distinct[not set]+set} ]]; then
	echo >&2 "$script_name: the minimum release age for mise must be the same in every file:$report"

	exit 1
fi
