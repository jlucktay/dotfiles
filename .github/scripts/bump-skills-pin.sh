#!/usr/bin/env bash
# shellcheck disable=SC2016 # the single-quoted strings are sed programs and Markdown, where $ and backticks are literal
set -euo pipefail

script_name=$(gbasename "${BASH_SOURCE[0]}")

template='' upstream='' to='' sha256='' body_file=''

for arg in "$@"; do
	case $arg in
		--template=*) template=${arg#*=} ;;
		--upstream=*) upstream=${arg#*=} ;;
		--to=*) to=${arg#*=} ;;
		--sha256=*) sha256=${arg#*=} ;;
		--body-file=*) body_file=${arg#*=} ;;
		*)
			echo >&2 "$script_name: unknown argument: $arg"

			exit 2
			;;
	esac
done

pinned=$(gsed --quiet --regexp-extended 's/^\{\{- \$commit := "([0-9a-f]{40})" -\}\}$/\1/p' "$template")

if [[ $pinned == "$to" ]]; then
	echo "The Skill pin is already at mattpocock/skills@${to:0:7}." > "$body_file"
	printf 'missing=0\n'

	exit 0
fi

if ! git -C "$upstream" merge-base --is-ancestor "$pinned" "$to"; then
	echo >&2 "$script_name: $to does not descend from the Skill pin $pinned"

	exit 1
fi

skill_list=$(gsed --quiet --regexp-extended 's/^  "([a-z0-9-]+\/[a-z0-9-]+)"$/\1/p' "$template")
mapfile -t skills <<< "$skill_list"
paths=("${skills[@]/#/skills/}")
changed=() missing=()

for skill in "${skills[@]}"; do
	if ! git -C "$upstream" diff --quiet "$pinned" "$to" -- "skills/$skill"; then
		changed+=("$skill")
	fi

	if ! git -C "$upstream" cat-file -e "$to:skills/$skill" 2> /dev/null; then
		missing+=("$skill")
	fi
done

skill_dirs() {
	git -C "$upstream" ls-tree -r -d --name-only "$1" -- skills | gawk --field-separator=/ 'NF == 3 { print $2 "/" $3 }'
}

old_dirs=$(skill_dirs "$pinned")
new_dirs=$(skill_dirs "$to")
declare -A known=()
added=()

for skill in "${skills[@]}"; do
	known[$skill]=1
done

while read -r skill; do
	if [[ -n $skill ]]; then
		known[$skill]=1
	fi
done <<< "$old_dirs"

while read -r skill; do
	if [[ -n $skill && -z ${known[$skill]+set} ]]; then
		added+=("$skill")
	fi
done <<< "$new_dirs"

# A fence longer than any backtick run in a skill, since a diff line such as " ```" would close a shorter one.
fence='``````````'
work=$(gmktemp --directory)
trap 'grm --recursive --force -- "$work"' EXIT

# GitHub never wraps a fenced code block, so a long diff line would scroll sideways in the pull request body.
wrap_diff_lines() {
	gawk --assign=width=100 '
		length($0) <= width {
			print; next
		} {
			marker = substr($0, 1, 1);
			n = split(substr($0, 2), words, " ");
			piece = words[1]

			for (i = 2; i <= n; i++) {
				if (1 + length(piece) + 1 + length(words[i]) <= width) {
					piece = piece " " words[i]
				} else {
					printf "%s%s\n", marker, piece
					piece = words[i]
				}
			}

			printf "%s%s\n", marker, piece
		}
	'
}

{
	printf 'Bumps the Skill pin from mattpocock/skills@%s to mattpocock/skills@%s ([compare](https://github.com/mattpocock/skills/compare/%s...%s)).\n' "${pinned:0:7}" "${to:0:7}" "$pinned" "$to"

	if ((${#missing[@]})); then
		printf '\n> [!WARNING]\n> These Imported skills no longer exist upstream, so applying this Skill pin would empty their directories. Remove or rename them in the skill list through a pull request to `main`; the next run of bump-skills then marks this pull request ready for review.\n>\n'
		printf "> - \`%s\`\n" "${missing[@]}"
	fi

	printf '\n## Commits touching Imported skills\n\n'
	git -C "$upstream" log --format='- %h %s' "$pinned..$to" -- "${paths[@]}"
	printf '\n## Changed Imported skills\n\n| Skill | Files | Added | Removed |\n| --- | --: | --: | --: |\n'

	for skill in ${changed[@]+"${changed[@]}"}; do
		git -C "$upstream" diff --numstat "$pinned" "$to" -- "skills/$skill" | gawk --assign=skill="$skill" '{ files++; added += $1; removed += $2 } END { printf "| `%s` | %d | +%d | -%d |\n", skill, files, added, removed }'
	done

	if ((${#added[@]})); then
		printf '\n## New upstream skills\n\nNot imported; add one to the skill list to import it.\n\n'
		printf -- "- \`%s\`\n" "${added[@]}"
	fi

} > "$work/head.md"

sizes=() markers=()

for i in ${changed[@]+"${!changed[@]}"}; do
	{
		printf '\n<details>\n<summary><code>%s</code></summary>\n\n%sdiff\n' "${changed[i]}" "$fence"
		git -C "$upstream" diff "$pinned" "$to" -- "skills/${changed[i]}" | wrap_diff_lines
		printf '%s\n\n</details>\n' "$fence"
	} > "$work/$i.md"

	sizes[i]=$(gwc --chars < "$work/$i.md")
	markers[i]=$(printf '\n`%s`: diff omitted, see the compare link.\n_' "${changed[i]}")
	markers[i]=${markers[i]%_}
done

# GitHub refuses a pull request body over 65,536 characters, so the head and a marker for every changed skill come out of that first.
budget=$((65536 - $(gwc --chars < "$work/head.md")))

for marker in ${markers[@]+"${markers[@]}"}; do
	budget=$((budget - ${#marker}))
done

declare -A omitted=()
declare -i total=0

for i in ${sizes[@]+"${!sizes[@]}"}; do
	((total += sizes[i]))
done

unsorted_sizes=$(
	for i in ${sizes[@]+"${!sizes[@]}"}; do
		printf '%s %s\n' "${sizes[i]}" "$i"
	done
)

sorted_sizes=$(gsort --numeric-sort --reverse <<< "$unsorted_sizes")

while read -r size index; do
	if [[ $total -gt $budget ]]; then
		total=$((total - size))
		omitted[$index]=1
	fi
done <<< "$sorted_sizes"

{
	gcat "$work/head.md"

	for i in ${changed[@]+"${!changed[@]}"}; do
		if [[ -n ${omitted[$i]+set} ]]; then
			printf '%s' "${markers[i]}"
		else
			gcat "$work/$i.md"
		fi
	done
} > "$body_file"

gsed --in-place --regexp-extended \
	--expression='s/^(\{\{- \$commit := ")[0-9a-f]{40}(" -\}\})$/\1'"$to"'\2/' \
	--expression='s/^(\{\{- \$sha256 := ")[0-9a-f]{64}(" -\}\})$/\1'"$sha256"'\2/' \
	"$template"

printf 'missing=%d\n' "${#missing[@]}"
