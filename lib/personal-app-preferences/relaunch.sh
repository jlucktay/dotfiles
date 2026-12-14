#!/usr/bin/env bash

# Restarts a running app so it reads the preferences just written; an app that isn't running reads them at its next launch.
relaunch_if_running() {
	local process=$1 bundle_id=$2 caller=${BASH_SOURCE[1]:-$0}

	if ! pgrep -x "$process" > /dev/null; then
		return 0
	fi

	if ! pkill -x "$process"; then
		return 0
	fi

	local -i checks=0
	local -ri max_checks=50

	while pgrep -x "$process" > /dev/null; do
		((++checks))

		if [[ $checks -gt $max_checks ]]; then
			echo >&2 "${caller##*/}: ${FUNCNAME[0]}: pgrep is still seeing process '$process'"

			return 1
		fi

		gsleep 0.1s
	done

	open --background -b "$bundle_id"
}
