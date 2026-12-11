#!/usr/bin/env bash
set -euo pipefail

script_dirname="$(gdirname "${BASH_SOURCE[${#BASH_SOURCE[@]} - 1]}")"
script_dir="$(cd "$script_dirname" &> /dev/null && pwd)"

# A leading '-' in 'git submodule status' marks a submodule that was never initialised.
if git -C "$script_dir" submodule status -- test_helper | grep --quiet '^-'; then
	git -C "$script_dir" submodule update --init -- test_helper
fi

bats_args=(--print-output-on-failure)

# Without GNU parallel, 'bats --jobs' runs no tests at all.
if parallel --version 2> /dev/null | grep --quiet '^GNU parallel'; then
	bats_args+=(--jobs 8)
fi

bats "${bats_args[@]}" "$script_dir"
