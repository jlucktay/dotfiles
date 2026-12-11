#!/usr/bin/env bash

readonly unit_separator=$'\037'

# One line per history entry: "<epoch><TAB><command>", with a multi-line command's newlines folded into the unit separator.
function to_records() {
	LC_ALL=C gawk -v us="$unit_separator" '
		FNR == 1 && in_entry { print ts "\t" cmd; cmd = ""; has_lines = 0; in_entry = 0 }
		/^#[0-9]+$/ { if (in_entry) print ts "\t" cmd; ts = substr($0, 2); cmd = ""; has_lines = 0; in_entry = 1; next }
		{ if (!in_entry) { ts = 0; in_entry = 1 } cmd = has_lines ? cmd us $0 : $0; has_lines = 1 }
		END { if (in_entry) print ts "\t" cmd }
	' "$@"
}

function from_records() {
	LC_ALL=C gawk -v us="$unit_separator" '
		{
			tab = index($0, "\t")
			cmd = substr($0, tab + 1)
			gsub(us, "\n", cmd)
			printf "#%s\n%s\n", substr($0, 1, tab - 1), cmd
		}
	'
}

function erase_duplicates() {
	LC_ALL=C gawk '
		{
			line[NR] = $0
			cmd = substr($0, index($0, "\t") + 1)
			last[cmd] = NR
		}
		END {
			for (i = 1; i <= NR; i++) {
				cmd = substr(line[i], index(line[i], "\t") + 1)
				if (last[cmd] == i) print line[i]
			}
		}
	'
}

function coalesce_histories() {
	to_records "$@" \
		| LC_ALL=C gsort --stable --field-separator=$'\t' --key=1,1n \
		| erase_duplicates \
		| from_records
}

function main() {
	local script_name script_dirname script_dir target target_dir tool identity work_dir archive machine_key history_file staged snapshot_bytes entries
	local -a archives=() inputs=()

	script_name=$(gbasename "${BASH_SOURCE[0]}")
	script_dirname=$(gdirname "${BASH_SOURCE[0]}")
	script_dir=$(cd "$script_dirname" &> /dev/null && pwd)
	target=${1:-$HOME/.bash_eternal_history}
	target_dir=$(gdirname "$target")

	for tool in age gzip op tar; do
		if ! command -v "$tool" &> /dev/null; then
			echo >&2 "$script_name: '$tool' is required but it's not installed"
			return 1
		fi
	done

	if [[ ! -d $target_dir ]]; then
		echo >&2 "$script_name: the target's directory '$target_dir' doesn't exist"
		return 1
	fi

	if [[ -L $target ]]; then
		echo >&2 "$script_name: '$target' is a symlink; pass the path of the file it points to instead"
		return 1
	fi

	shopt -s nullglob
	archives=("$script_dir"/bash_eternal_history/*.tar.gz.age)
	shopt -u nullglob

	if ((${#archives[@]} == 0)); then
		echo >&2 "$script_name: no history archives found in '$script_dir/bash_eternal_history/'"
		return 1
	fi

	# shellcheck source=lib/machine-outputs.sh
	source "$script_dir/lib/machine-outputs.sh"
	identity=$(op read "$history_age_item/Private key" --account="$onepassword_account")

	work_dir=$(gmktemp -d)
	# shellcheck disable=SC2064
	trap "grm -rf $(printf '%q ' "$work_dir")" EXIT

	for archive in "${archives[@]}"; do
		machine_key=$(gbasename "$archive" .tar.gz.age)
		gmkdir "$work_dir/$machine_key"
		age --decrypt --identity <(printf '%s\n' "$identity") "$archive" \
			| tar --extract --gzip --directory="$work_dir/$machine_key"

		history_file=$(find "$work_dir/$machine_key" -type f -name .bash_eternal_history)
		if [[ -z $history_file || $history_file == *$'\n'* ]]; then
			echo >&2 "$script_name: '$archive' doesn't hold exactly one .bash_eternal_history"
			return 1
		fi

		inputs+=("$history_file")
		echo >&2 "$script_name: decrypted '$machine_key'"
	done

	staged=$(gmktemp "$target.XXXXXX")
	# shellcheck disable=SC2064
	trap "grm -rf $(printf '%q ' "$work_dir" "$staged")" EXIT

	snapshot_bytes=''
	if [[ -f $target ]]; then
		gcp -p "$target" "$target.bak"
		gcp -p "$target.bak" "$staged"
		snapshot_bytes=$(gwc -c < "$target.bak")
		inputs+=("$target.bak")
		echo >&2 "$script_name: kept the previous history as '$target.bak'"
	fi

	coalesce_histories "${inputs[@]}" > "$staged"

	if [[ -n $snapshot_bytes ]]; then
		# Carry over whatever running shells appended to the target while coalescing.
		gtail -c +"$((snapshot_bytes + 1))" "$target" >> "$staged"
	fi

	gmv -f "$staged" "$target"
	entries=$(grep --count --extended-regexp '^#[0-9]+$' "$target" || true)
	echo >&2 "$script_name: wrote $entries entries to '$target'"
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
	set -euo pipefail
	shopt -s inherit_errexit 2> /dev/null || true
	main "$@"
fi
