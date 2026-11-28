#!/usr/bin/env bash
set -euo pipefail

mise_bin="$HOME/bin/mise"

if [[ ! -x $mise_bin ]]; then
	curl --fail --location --silent --show-error https://mise.run | MISE_INSTALL_PATH="$mise_bin" sh
fi

chezmoi_args=(
	init
	jlucktay
	--apply
	--depth 1
	--force
	--keep-going
)

MISE_MINIMUM_RELEASE_AGE=7d "$mise_bin" exec github:twpayne/chezmoi@latest aqua:pre-commit/pre-commit@latest -- chezmoi "${chezmoi_args[@]}"
