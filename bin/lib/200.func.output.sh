#!/usr/bin/env bash

if [[ ${BASH_SOURCE[0]} == "${0}" ]]; then
	echo >&2 "${BASH_SOURCE[0]} is not being sourced."
	exit 1
fi

# Default logging, with date and script name.
dslog() {
	local log_date
	log_date=$(gdate +'%Y-%m-%dT%H:%M:%S%z')

	if mise which gum &> /dev/null; then
		local yellow_ld green_sn
		yellow_ld=$(mise exec -- gum style "$log_date" --foreground='#FFFF00')
		green_sn=$(mise exec -- gum style "${SCRIPT_NAME:?}" --foreground='#00FF00')

		mise exec -- gum join "[" "$yellow_ld" "] " "$green_sn" ": " "$*"
	else
		echo "[$log_date] $SCRIPT_NAME: $*"
	fi
}

# Error logging.
err() {
	local err_date
	err_date=$(gdate +'%Y-%m-%dT%H:%M:%S%z')
	echo >&2 "[$err_date] $SCRIPT_NAME: $*"

	exit 1
}

if mise which gum &> /dev/null; then
	# Make some output text more noticeable.
	pop_gum() {
		local input_text
		input_text="${*-}"
		mise exec -- gum style "$input_text" --foreground='#9400D3' --border=rounded --align=center --padding='0 1' --italic
	}
else
	pop_gum() {
		echo "${*-}"
	}
fi
