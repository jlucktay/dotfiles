#!/usr/bin/env bash
set -euo pipefail

mise_bin=$(command -v mise || true)

if [[ -z $mise_bin ]]; then
	curl --fail --location --silent --show-error https://mise.run | sh
	mise_bin="${MISE_INSTALL_PATH:-$HOME/.local/bin/mise}"
fi

if ! command -v chezmoi &> /dev/null; then
	curl --fail --location --silent https://raw.githubusercontent.com/twpayne/chezmoi/master/assets/scripts/install.sh \
		| BINDIR="$HOME/bin" sh
	sudo mkdir -p /usr/local/bin
	sudo mv "$HOME"/bin/chezmoi /usr/local/bin/chezmoi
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

"$mise_bin" exec aqua:pre-commit/pre-commit@latest -- chezmoi "${chezmoi_args[@]}"
