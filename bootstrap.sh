#!/usr/bin/env bash
set -euo pipefail

mise_bin=$(command -v mise || true)

if [[ -z $mise_bin ]]; then
	curl --fail --location --silent --show-error https://mise.run | sh
	mise_bin="${MISE_INSTALL_PATH:-$HOME/.local/bin/mise}"
fi

chezmoi_args=(
	init
	jlucktay
	--apply
	--depth 1
	--force
	--keep-going
)

if [[ ${CHEZMOI_PURGE:-0} == 1 ]]; then
	chezmoi_args+=(--purge)
fi

MISE_MINIMUM_RELEASE_AGE=7d "$mise_bin" exec github:twpayne/chezmoi@latest aqua:pre-commit/pre-commit@latest -- chezmoi "${chezmoi_args[@]}"
