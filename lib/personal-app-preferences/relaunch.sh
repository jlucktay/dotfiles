#!/usr/bin/env bash

# Restarts a running app so it reads the preferences just written; an app that isn't running reads them at its next launch.
relaunch_if_running() {
	local process=$1 bundle_id=$2 caller=${BASH_SOURCE[1]:-$0}

	if ! pgrep -x "$process" > /dev/null; then
		return 0
	fi

	pkill -x "$process" || true

	local -i pgrep_wait=0
	local -ri max_checks=50

	while pgrep -x "$process" > /dev/null; do
		((++pgrep_wait))

		if [[ $pgrep_wait -gt $max_checks ]]; then
			echo >&2 "${caller##*/}: ${FUNCNAME[0]}: pgrep is still seeing process '$process'"

			return 1
		fi

		gsleep 0.1s
	done

	open -g -b "$bundle_id"
}
