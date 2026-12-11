#!/usr/bin/env bash
set -euo pipefail

if (($# == 0)); then
	exit 0
fi

work_dir="$(gmktemp --directory --tmpdir render-templates.XXXXXX)"
trap 'grm --force --recursive -- "$work_dir"' EXIT

gmkdir "$work_dir/bin"

lookups=$(grep --only-matching --no-filename --extended-regexp 'lookPath +"[^"/]+"' -- "$@" || true)

while IFS= read -r lookup; do
	if [[ -n $lookup ]]; then
		tool=${lookup#*\"}
		printf '#!/bin/sh\nexit 1\n' > "$work_dir/bin/${tool%\"}"
	fi
done <<< "$lookups"

# The stub knows this repo's two 1Password accounts, and reads are comma-separated for templates that split a secret into fields.
gcat > "$work_dir/bin/op" <<- 'EOF'
	#!/bin/sh
	case $1 in
		account) printf '[{"url":"my.1password.com","email":"personal@example.com","user_uuid":"PERSONALUSER","account_uuid":"PERSONALACCOUNT"},{"url":"ovotech.1password.com","email":"work@example.com","user_uuid":"WORKUSER","account_uuid":"WORKACCOUNT"}]\n' ;;
		read) printf 'stub,stub,stub,stub' ;;
		*) exit 1 ;;
	esac
EOF

gchmod +x "$work_dir/bin/"*

jq --null-input --arg op "$work_dir/bin/op" '{onepassword: {command: $op, mode: "account", prompt: false}}' > "$work_dir/chezmoi.json"

chezmoi_flags=(--config="$work_dir/chezmoi.json" --persistent-state="$work_dir/chezmoistate.boltdb" --cache="$work_dir/cache" --source="$PWD" --no-tty)
declare -A hostnames=([work]=ovo-template-check [personal]=template-check)
failed=false

for template in "$@"; do
	for machine in work personal; do
		if ! errors=$(PATH="$work_dir/bin:$PATH" chezmoi "${chezmoi_flags[@]}" --override-data="{\"chezmoi\":{\"hostname\":\"${hostnames[$machine]}\"}}" execute-template < "$template" 2>&1 > /dev/null); then
			printf '%s (%s hostname %s): %s\n' "$template" "$machine" "${hostnames[$machine]}" "$errors"
			failed=true
		fi
	done
done

if [[ $failed == true ]]; then
	exit 1
fi
