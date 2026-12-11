#!/usr/bin/env bash
set -euo pipefail

script_name=$(gbasename "${BASH_SOURCE[0]}")

allowed_targets=(
	Library
	Taskfile.yaml
	bash-cheat-sheet.txt
	bin
	etc
	git
	ltex.dictionary.en-AU.txt
	posh-git-prompt.sh
	rsync_tmbackup_exclude.txt
)

declare -A is_allowed=()

for target in "${allowed_targets[@]}"; do
	is_allowed[$target]=1
done

source_dir=$(git rev-parse --show-toplevel)

if ! managed=$(chezmoi --source="$source_dir" managed --include=dirs,files,symlinks --exclude=externals --path-style=relative); then
	echo >&2 "$script_name: chezmoi could not list the targets of the source state in $source_dir"
	exit 1
fi

mapfile -t targets <<< "$managed"

declare -i status=0

for target in ${targets[@]+"${targets[@]}"}; do
	if [[ -z $target || $target == */* || $target == .* || -n ${is_allowed[$target]+set} ]]; then
		continue
	fi

	echo >&2 "$script_name: $target is not an allowed top-level target; list it in .chezmoiignore.tmpl, or add it to the allowlist in $script_name if it belongs in \$HOME"
	status=1
done

exit "$status"
