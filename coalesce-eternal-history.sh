#!/usr/bin/env bash
set -euo pipefail

readonly unit_separator=$'\037'

# One line per history entry: "<epoch><TAB><command>", with a multi-line command's newlines folded into the unit separator.
function to_records() {
	LC_ALL=C awk -v us="$unit_separator" '
		FNR == 1 && n { print ts "\t" cmd; cmd = ""; started = 0; n = 0 }
		/^#[0-9]+$/ { if (n) print ts "\t" cmd; ts = substr($0, 2); cmd = ""; started = 0; n = 1; next }
		{ if (!n) { ts = 0; n = 1 } cmd = started ? cmd us $0 : $0; started = 1 }
		END { if (n) print ts "\t" cmd }
	' "$@"
}

function from_records() {
	LC_ALL=C awk -v us="$unit_separator" '
		{
			tab = index($0, "\t")
			cmd = substr($0, tab + 1)
			gsub(us, "\n", cmd)
			printf "#%s\n%s\n", substr($0, 1, tab - 1), cmd
		}
	'
}

function erase_duplicates() {
	LC_ALL=C awk '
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
		| LC_ALL=C sort --stable --field-separator=$'\t' --key=1,1n \
		| erase_duplicates \
		| from_records
}

function main() {
	local script_name script_dir target identity work_dir archive name staged entries
	local -a archives=() inputs=()

	script_name=$(basename "${BASH_SOURCE[0]}")
	script_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" &> /dev/null && pwd)
	target=${1:-$HOME/.bash_eternal_history}

	for tool in age op tar; do
		if ! command -v "$tool" &> /dev/null; then
			echo >&2 "$script_name: '$tool' is required but it's not installed"
			return 1
		fi
	done

	shopt -s nullglob
	archives=("$script_dir"/bash_eternal_history/*.tar.gz.age)
	shopt -u nullglob

	if ((${#archives[@]} == 0)); then
		echo >&2 "$script_name: no history archives found in '$script_dir/bash_eternal_history/'"
		return 1
	fi

	identity=$(op read "op://Personal/bash-eternal - age-keygen/Private key" --account=my.1password.com)

	work_dir=$(mktemp -d)
	# shellcheck disable=SC2064
	trap "rm -rf '$work_dir'" EXIT

	for archive in "${archives[@]}"; do
		name=$(basename "$archive" .tar.gz.age)
		age --decrypt --identity <(printf '%s\n' "$identity") "$archive" \
			| tar --extract --gzip --to-stdout > "$work_dir/$name"
		inputs+=("$work_dir/$name")
		echo >&2 "$script_name: decrypted '$name'"
	done

	if [[ -f $target ]]; then
		inputs+=("$target")
	fi

	staged=$(mktemp "$target.XXXXXX")
	coalesce_histories "${inputs[@]}" > "$staged"

	if [[ -f $target ]]; then
		cp -p "$target" "$target.bak"
		echo >&2 "$script_name: kept the previous history as '$target.bak'"
	fi

	mv -f "$staged" "$target"
	entries=$(grep --count --extended-regexp '^#[0-9]+$' "$target")
	echo >&2 "$script_name: wrote $entries entries to '$target'"
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
	main "$@"
fi
