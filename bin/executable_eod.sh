#!/usr/bin/env bash
# shellcheck disable=SC2310
set -euo pipefail

# Boilerplate to bring in library script(s).
script_dirname="$(gdirname "${BASH_SOURCE[${#BASH_SOURCE[@]} - 1]}")"
script_directory="$(cd "$script_dirname" &> /dev/null && pwd)"
readonly script_directory

if ((BASH_VERSINFO[0] < 4)); then
	echo >&2 "$0 needs Bash 4 or later; this is $BASH_VERSION."

	exit 1
fi

for lib in "$script_directory"/lib/*.sh; do
	# shellcheck disable=SC1090
	source "$lib"
done

applications_dir="${EOD_APPLICATIONS_DIR:-/Applications}"

has_tool() {
	command -v "$1" &> /dev/null
}

# Chrome installs web apps such as Google Chat one folder down, in '~/Applications/Chrome Apps.localized'.
has_app() {
	local candidate

	for candidate in "$applications_dir/$1.app" "$HOME/Applications/$1.app" "$HOME"/Applications/*/"$1.app"; do
		if [[ -d $candidate ]]; then
			return 0
		fi
	done

	return 1
}

# The real Dark Souls starts here.
dslog "start"
trap 'dslog "finish"' 0

# Headless Obsidian Sync won't work later if WARP is connected, and it takes a moment to go into effect after this call is made.
if has_tool warp-cli; then
	(
		set -x

		warp-cli disconnect
	)
fi

if ! has_tool docker || ! has_tool gum; then
	dslog "🐳 Skipping container cleanup, which needs both docker and gum."
elif docker info &> /dev/null; then
	dslog "✅ Docker daemon is running."

	if ! dpfn=$(docker ps --format='{{.Names}}'); then
		err "could not get names of running containers from host"
	fi

	mapfile -t running_names < <(printf "%s" "$dpfn")

	if [[ ${#running_names[@]} -gt 0 ]]; then
		echo
		docker ps
		echo
		dslog "🔶 non-zero number of containers/clusters still running"
		echo

		if gum confirm "Remove all running containers/clusters?" --show-output; then
			echo

			# Create a map to track any kind clusters that are currently running.
			# Depending on how the cluster is configured, it may have multiple containers running.
			declare -A running_kind_clusters=()

			for running_name in "${running_names[@]}"; do
				# Are any of the containers kind cluster control planes? If so, use 'kind delete cluster' instead.
				if has_tool kind && [[ $running_name =~ -control-plane$ ]]; then
					running_name=${running_name%"-control-plane"}

					# Use pre-increment — where ++ is before the reference to the map — and increase the number value stored against the key.
					# If the key does not already exist, it will be created with a value of 1.
					# Do not use post-increment — where ++ is after the reference to the map — as it will return non-zero for new keys, and halt the script.
					((++running_kind_clusters[$running_name]))
				else
					(
						set -x
						docker rm --force "$running_name"
					)
				fi
			done

			# Iterate through the running kind clusters and run the appropriate delete command just once per cluster, rather than once per container.
			for rkc in "${!running_kind_clusters[@]}"; do
				(
					set -x
					kind delete cluster --name="$rkc"
				)
			done

		fi

		echo
	fi
else
	dslog "🐳❌ Docker daemon is not running."
fi

# Unset the current contexts for kubectl and argocd.
if has_tool yq; then
	for ctx in "$HOME/.kube/config" "$HOME/.config/argocd/config"; do
		if [[ -f $ctx ]]; then
			(
				set -x
				yq eval --inplace 'del(.current-context)' "$ctx"
			)
		fi
	done
fi

# Close down chat apps.
for chat_app in "Google Chat" "Slack"; do
	if has_app "$chat_app"; then
		(
			set -x
			osascript -e "quit app \"$chat_app\""
		)
	fi
done

# Back up Claude Code memories while the machine is still held awake, since the backup waits for Google Drive to confirm each upload.
backup_status=0
"$script_directory/eod-backup.sh" || backup_status=$?

case $backup_status in
	0) dslog "✅ Claude Code memories backed up to Google Drive." ;;
	75) dslog "⚠️ Claude Code memory backup skipped; the reason is logged above." ;;
	*) dslog "❌ Claude Code memory backup failed; the reason is logged above." ;;
esac

# check if the Claude Code CLI is currently running
#   - also maybe list/summarise any sessions still open

# Sync Obsidian using the headless client, installed only where the Obsidian app itself is blocked; doesn't work if WARP is connected.
if has_tool ob; then
	(
		set -x

		ob sync --path "$HOME/jlucktay-obsidian"
	)
fi

# Put the coffee mug down; caffeinate is only used directly where KeepingYouAwake is missing.
if ! has_app KeepingYouAwake; then
	(
		set -x
		killall -q -v caffeinate || true
	)
elif pgrep -x KeepingYouAwake > /dev/null; then
	# Only a running app gets the URL, since opening it would launch a closed one, which can keep the machine awake from launch.
	(
		set -x
		open --background 'keepingyouawake:///deactivate'
	)
fi
