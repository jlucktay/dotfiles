#!/usr/bin/env bash
set -euo pipefail
shopt -s inherit_errexit 2> /dev/null || true

# Bash before 4.2 (like the default one on Macs these days) doesn't support negative subscripts:
# https://stackoverflow.com/a/61345169/380599
script_name=$(gbasename "${BASH_SOURCE[${#BASH_SOURCE[@]} - 1]}")

### Check for presence of other tools

# chezmoi
if ! command -v chezmoi &> /dev/null; then
	echo >&2 "$script_name: 'chezmoi' is required but it's not installed:
  https://www.chezmoi.io/install/"
	exit 1
fi

# JQ
if ! command -v jq &> /dev/null; then
	echo >&2 "$script_name: 'jq' is required but it's not installed:
  https://github.com/stedolan/jq/wiki/Installation"
	exit 1
fi

# age
if ! command -v age &> /dev/null; then
	echo >&2 "$script_name: 'age' is required but it's not installed:
  https://github.com/FiloSottile/age"
	exit 1
fi

# 1Password - CLI
if ! command -v op &> /dev/null; then
	echo >&2 "$script_name: 'op' is required but it's not installed:
  https://developer.1password.com/docs/cli/get-started"
	exit 1
fi

if ! chezmoi_data=$(chezmoi data); then
	echo >&2 "$script_name: couldn't run 'chezmoi data'"
	exit 1
fi

chezmoi_source=${CHEZMOI_SOURCE_DIR:-}
if [[ -z $chezmoi_source ]] && ! chezmoi_source=$(jq --exit-status --raw-output '.chezmoi.sourceDir' <<< "$chezmoi_data"); then
	echo >&2 "$script_name: couldn't fetch source directory from 'chezmoi data'"
	exit 1
fi

# shellcheck source=lib/machine-outputs.sh
source "$chezmoi_source/lib/machine-outputs.sh"

if ! machine_key=$(jq --exit-status --raw-output "$machine_key_filter" <<< "$chezmoi_data"); then
	echo >&2 "$script_name: couldn't work out the machine key from 'chezmoi data'"
	exit 1
fi

archive_destination="$chezmoi_source/bash_eternal_history"
age_recipient=$(op read "$history_age_item/Public key" --account="$onepassword_account")

gmkdir -p "$archive_destination"

# Tar, GZip, and encrypt (with age) the eternal history file
tar --create --verbose --directory="$HOME" .bash_eternal_history \
	| gzip --best \
	| age --recipient "$age_recipient" > "$archive_destination/$machine_key.tar.gz.age"
