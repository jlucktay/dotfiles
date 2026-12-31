#!/usr/bin/env bash
# shellcheck disable=SC2310
set -euo pipefail

# Boilerplate to bring in library script(s).
script_dirname="$(gdirname "${BASH_SOURCE[-1]}")"
script_directory="$(cd "$script_dirname" &> /dev/null && pwd)"
readonly script_directory

for lib in "$script_directory"/lib/*.sh; do
	# shellcheck disable=SC1090
	source "$lib"
done

has_tool() {
	command -v "$1" &> /dev/null
}

# The real Dark Souls starts here.
dslog "start"
trap 'dslog "finish"' 0

dslog "🛜 Making sure MacBook wi-fi is turned on, and we have a live connection..."
networksetup -setairportpower en0 on

until curl --max-time 3 1.1.1.1 &> /dev/null; do
	gsleep 1
done

if has_tool op; then
	dslog "🟡 Retrieving GitHub token from 1Password..."

	if ght=$(op read "op://lsurvr4nmmcmue52fmmzmx6zlq/5sgl3dph3g562vhmxhkatrdumu/credential" --account my.1password.com); then
		dslog "✅ Got GitHub token from 1Password OK"

		export GITHUB_TOKEN=$ght
	else
		dslog "❌ 1Password CLI could not read the GitHub token; carrying on without it."
	fi
fi

# Docker comes up before topgrade, which pulls images.
if has_tool colima && ! docker info &> /dev/null; then
	dslog "🐳 Starting Colima..."

	colima start || dslog "❌ Colima did not start; carrying on without Docker."
fi

declare -a command_queue=()

# Check PR mentions on Mon-Fri only.
day_of_week="$(gdate +%u)"

if [[ $day_of_week -ge 1 ]] && [[ $day_of_week -le 5 ]]; then
	command_queue+=("open 'https://github.com/notifications?query=reason%3Amention'")
fi

# Always update all the things.
if has_tool topgrade; then
	command_queue+=("HOMEBREW_NO_ASK=1 topgrade --no-ask-retry --yes mise")
fi

if docker info &> /dev/null; then
	command_queue+=(
		# Remove all build cache more than 30 days old, without confirmation.
		"docker buildx prune --all --filter=\"until=$((30 * 24))h\" --force --verbose"

		# Remove stopped containers and dangling images more than 30 days old.
		"docker system prune --filter=\"until=$((30 * 24))h\" --force"

		# Remove anonymous volumes.
		"docker volume prune --force"
	)
fi

for cq in ${command_queue[@]+"${command_queue[@]}"}; do
	dslog "$cq"

	status=0
	(
		set -o errexit -o pipefail
		eval -- "$cq"
	) < /dev/null || status=$?

	if ((status != 0)); then
		pop_gum "❌ exit status $status from command: $cq"
	fi
done
