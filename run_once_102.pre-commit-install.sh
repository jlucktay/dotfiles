#!/usr/bin/env bash
set -euo pipefail

# Bash before 4.4 (like the default one on Macs these days) doesn't have this option:
# https://news.ycombinator.com/item?id=24738359
shopt -s inherit_errexit 2> /dev/null || true

# Bash before 4.2 (like the default one on Macs these days) doesn't support negative subscripts:
# https://stackoverflow.com/a/61345169/380599
script_name=$(gbasename "${BASH_SOURCE[${#BASH_SOURCE[@]} - 1]}")

if ! command -v pre-commit &> /dev/null; then
	echo >&2 "$script_name: 'pre-commit' is not on PATH; run 'mise install', then 'chezmoi apply' again to install the Git hooks."
	exit 1
fi

cd "${CHEZMOI_SOURCE_DIR:?}"
pre-commit install
