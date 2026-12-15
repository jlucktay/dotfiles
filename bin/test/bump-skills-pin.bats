# shellcheck disable=SC2016,SC2312
bats_require_minimum_version 1.5.0

load "test_helper/bats-assert/load"
load "test_helper/bats-file/load"
load "test_helper/bats-support/load"

setup() {
	source_dir="$(cd "$(gdirname "${BATS_TEST_FILENAME:?}")" &> /dev/null && pwd)"
	bump="$source_dir/../../.github/scripts/bump-skills-pin.sh"
	test_temp_dir="$(temp_make)"
	cd "$test_temp_dir" || return

	export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
	export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.com GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.com
	git init --quiet --initial-branch=main upstream

	old_sum=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
	new_sum=bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
}

teardown() {
	gchmod --recursive u+w "$test_temp_dir"
	temp_del "$test_temp_dir"
}

# Writes content to a path in the upstream repo, commits it, and prints the new commit.
upstream_commit() {
	local path=$1 content=$2

	gmkdir --parents "upstream/$(gdirname "$path")"
	printf '%s\n' "$content" > "upstream/$path"
	git -C upstream add --all
	git -C upstream commit --quiet --message="Change $path"
	git -C upstream rev-parse HEAD
}

# Removes a directory from the upstream repo, commits that, and prints the new commit.
upstream_remove() {
	local path=$1

	git -C upstream rm --quiet -r "$path"
	git -C upstream commit --quiet --message="Remove $path"
	git -C upstream rev-parse HEAD
}

# Prints a cut-down external template pinned to a commit and checksum, importing the given skills.
template_pinned_to() {
	local commit=$1 sum=$2 skill
	shift 2

	printf '%s\n' '{{- /* The checksum covers the whole tarball, so bump both values together. */ -}}' "{{- \$commit := \"$commit\" -}}" "{{- \$sha256 := \"$sum\" -}}" '' '{{- $skills := list'

	for skill in "$@"; do
		printf '  "%s"\n' "$skill"
	done

	printf '%s\n' '-}}' '' '{' '  // Upstream: https://github.com/mattpocock/skills (MIT), pinned to {{ trunc 7 $commit }}' '}'
}

@test "bumping the Skill pin rewrites only the commit and checksum lines" {
	local old new
	old=$(upstream_commit skills/engineering/tdd/SKILL.md 'red then green')
	new=$(upstream_commit skills/engineering/tdd/SKILL.md 'red, green, then review')
	template_pinned_to "$old" "$old_sum" engineering/tdd productivity/grilling > skills.jsonc.tmpl

	run "$bump" --template=skills.jsonc.tmpl --upstream=upstream --to="$new" --sha256="$new_sum" --body-file=body.md

	assert_success
	assert_equal "$(< skills.jsonc.tmpl)" "$(template_pinned_to "$new" "$new_sum" engineering/tdd productivity/grilling)"
}

@test "a Skill pin already at the target is left alone, with nothing missing" {
	local pinned
	pinned=$(upstream_commit skills/engineering/tdd/SKILL.md 'red then green')
	template_pinned_to "$pinned" "$old_sum" engineering/tdd > skills.jsonc.tmpl

	run "$bump" --template=skills.jsonc.tmpl --upstream=upstream --to="$pinned" --sha256="$new_sum" --body-file=body.md

	assert_success
	assert_output 'missing=0'
	assert_equal "$(< skills.jsonc.tmpl)" "$(template_pinned_to "$pinned" "$old_sum" engineering/tdd)"
	assert_equal "$(< body.md)" "The Skill pin is already at mattpocock/skills@${pinned:0:7}."
}

@test "a target that does not descend from the Skill pin is refused, naming both commits" {
	local older pinned
	older=$(upstream_commit skills/engineering/tdd/SKILL.md 'red then green')
	pinned=$(upstream_commit skills/engineering/tdd/SKILL.md 'red, green, then review')
	template_pinned_to "$pinned" "$old_sum" engineering/tdd > skills.jsonc.tmpl

	run "$bump" --template=skills.jsonc.tmpl --upstream=upstream --to="$older" --sha256="$new_sum" --body-file=body.md

	assert_failure 1
	assert_output "bump-skills-pin.sh: $older does not descend from the Skill pin $pinned"
	assert_equal "$(< skills.jsonc.tmpl)" "$(template_pinned_to "$pinned" "$old_sum" engineering/tdd)"
}

@test "the body reports the commits, stats and diffs of changed Imported skills only, with a compare link" {
	local pinned tdd_change to
	upstream_commit skills/productivity/grilling/SKILL.md 'ask one question at a time' > /dev/null
	upstream_commit skills/engineering/wizard/SKILL.md 'walk a human through it' > /dev/null
	pinned=$(upstream_commit skills/engineering/tdd/SKILL.md 'red then green')
	tdd_change=$(upstream_commit skills/engineering/tdd/SKILL.md 'red, green, then review')
	upstream_commit README.md 'a collection of skills' > /dev/null
	to=$(upstream_commit skills/engineering/wizard/SKILL.md 'walk a human through every stage')
	template_pinned_to "$pinned" "$old_sum" engineering/tdd productivity/grilling > skills.jsonc.tmpl

	run "$bump" --template=skills.jsonc.tmpl --upstream=upstream --to="$to" --sha256="$new_sum" --body-file=body.md

	assert_success

	run gcat body.md

	assert_line --index 0 "Bumps the Skill pin from mattpocock/skills@${pinned:0:7} to mattpocock/skills@${to:0:7} ([compare](https://github.com/mattpocock/skills/compare/$pinned...$to))."
	assert_line '## Commits touching Imported skills'
	assert_line "- ${tdd_change:0:7} Change skills/engineering/tdd/SKILL.md"
	assert_line '## Changed Imported skills'
	assert_line '| `engineering/tdd` | 1 | +1 | -1 |'
	assert_line '<summary><code>engineering/tdd</code></summary>'
	assert_line '+red, green, then review'
	assert_line -- '-red then green'
	refute_output --partial 'README'
	refute_output --partial 'grilling'
	refute_output --partial 'wizard'
}

@test "an Imported skill gone upstream is counted and warned about, and a new upstream skill is listed" {
	local pinned to
	upstream_commit skills/productivity/grilling/SKILL.md 'ask one question at a time' > /dev/null
	pinned=$(upstream_commit skills/engineering/tdd/SKILL.md 'red then green')
	upstream_remove skills/productivity/grilling > /dev/null
	to=$(upstream_commit skills/engineering/wizard/SKILL.md 'walk a human through it')
	template_pinned_to "$pinned" "$old_sum" engineering/tdd productivity/grilling > skills.jsonc.tmpl

	run "$bump" --template=skills.jsonc.tmpl --upstream=upstream --to="$to" --sha256="$new_sum" --body-file=body.md

	assert_success
	assert_output 'missing=1'

	run gcat body.md

	assert_line '> [!WARNING]'
	assert_line '> - `productivity/grilling`'
	assert_line --partial 'through a pull request to `main`'
	assert_line '## New upstream skills'
	assert_line '- `engineering/wizard`'
	refute_line '- `engineering/tdd`'
}

@test "a body over GitHub's limit leaves out whole skill diffs, largest first, and says so" {
	local pinned to
	upstream_commit skills/productivity/grilling/SKILL.md 'ask one question at a time' > /dev/null
	upstream_commit skills/engineering/wizard/SKILL.md 'walk a human through it' > /dev/null
	pinned=$(upstream_commit skills/engineering/tdd/SKILL.md 'red then green')
	upstream_commit skills/productivity/grilling/SKILL.md "$(printf 'line %d of a long grilling skill\n' {1..1600})" > /dev/null
	upstream_commit skills/engineering/wizard/SKILL.md "$(printf 'line %d of a long wizard skill\n' {1..1200})" > /dev/null
	to=$(upstream_commit skills/engineering/tdd/SKILL.md 'red, green, then review')
	template_pinned_to "$pinned" "$old_sum" engineering/tdd engineering/wizard productivity/grilling > skills.jsonc.tmpl

	run "$bump" --template=skills.jsonc.tmpl --upstream=upstream --to="$to" --sha256="$new_sum" --body-file=body.md

	assert_success
	assert [ "$(gwc --chars < body.md)" -le 65536 ]

	run gcat body.md

	assert_line '`productivity/grilling`: diff omitted, see the compare link.'
	refute_line '<summary><code>productivity/grilling</code></summary>'
	assert_line '<summary><code>engineering/wizard</code></summary>'
	assert_line '<summary><code>engineering/tdd</code></summary>'
}

@test "a long diff line wraps at spaces within 100 columns, each piece keeping its marker" {
	local pinned to long_line
	long_line=$(printf 'step%02d ' {1..40})
	pinned=$(upstream_commit skills/engineering/tdd/SKILL.md 'red then green')
	to=$(upstream_commit skills/engineering/tdd/SKILL.md "${long_line% }")
	template_pinned_to "$pinned" "$old_sum" engineering/tdd > skills.jsonc.tmpl

	run "$bump" --template=skills.jsonc.tmpl --upstream=upstream --to="$to" --sha256="$new_sum" --body-file=body.md

	assert_success

	run gcat body.md

	assert_line '+step01 step02 step03 step04 step05 step06 step07 step08 step09 step10 step11 step12 step13 step14'
	assert_line '+step15 step16 step17 step18 step19 step20 step21 step22 step23 step24 step25 step26 step27 step28'
	assert_line '+step29 step30 step31 step32 step33 step34 step35 step36 step37 step38 step39 step40'
	assert_line -- '-red then green'
}
