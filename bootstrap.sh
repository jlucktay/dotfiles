#!/usr/bin/env bash
set -euo pipefail

os_name=$(uname -s)

if [[ $os_name == Darwin ]]; then
	if ! command -v brew &> /dev/null; then
		for brew_bin in /opt/homebrew/bin/brew /usr/local/bin/brew; do
			if [[ -x $brew_bin ]]; then
				brew_env=$("$brew_bin" shellenv)
				eval "$brew_env"
				break
			fi
		done
	fi

	if ! command -v brew &> /dev/null; then
		echo >&2 "bootstrap.sh: Homebrew is required; install it from https://brew.sh, then run this again."
		exit 1
	fi

	if ! scutil --get HostName &> /dev/null; then
		echo >&2 'bootstrap.sh: HostName is not set, so the machine key can change with the network; pin it with "sudo scutil --set HostName <name>", then run this again.'

		exit 1
	fi
fi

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
