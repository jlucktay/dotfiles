# shellcheck disable=SC2016,SC2312
bats_require_minimum_version 1.5.0

load "test_helper/bats-assert/load"
load "test_helper/bats-file/load"
load "test_helper/bats-support/load"

setup() {
	source_dir="$(cd "$(gdirname "${BATS_TEST_FILENAME:?}")" &> /dev/null && pwd)"
	check="$source_dir/../../require-matching-release-age.sh"
	test_temp_dir="$(temp_make)"
	pre_commit_home="${PRE_COMMIT_HOME:-${XDG_CACHE_HOME:-$HOME/.cache}/pre-commit}"

	export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
	cd "$test_temp_dir" || return
	git init --quiet .

	file_with dot_config/mise/config.toml.tmpl '[settings]' 'minimum_release_age = "7d"' 'self_update.minimum_release_age = "7d"'
	file_with bootstrap.sh 'MISE_MINIMUM_RELEASE_AGE=7d "$mise_bin" exec chezmoi@latest -- chezmoi init'
	file_with .github/workflows/bats.yaml '        env:' '          MISE_MINIMUM_RELEASE_AGE: 7d'
	file_with .github/workflows/pre-commit.yaml '        env:' '          MISE_MINIMUM_RELEASE_AGE: 7d'
}

teardown() {
	gchmod --recursive u+w "$test_temp_dir"
	temp_del "$test_temp_dir"
}

file_with() {
	local file=$1
	shift

	gmkdir --parents "$(gdirname "$file")"
	printf '%s\n' "$@" > "$file"
}

@test "a release age that differs in one file fails, listing every file's value" {
	file_with bootstrap.sh 'MISE_MINIMUM_RELEASE_AGE=3d "$mise_bin" exec chezmoi@latest -- chezmoi init'

	run "$check"

	assert_failure
	assert_output 'require-matching-release-age.sh: the minimum release age for mise must be the same in every file:
  dot_config/mise/config.toml.tmpl: 7d
  bootstrap.sh: 3d
  .github/workflows/bats.yaml: 7d
  .github/workflows/pre-commit.yaml: 7d'
}

@test "a file that sets no release age fails, even when the others match" {
	file_with .github/workflows/bats.yaml '        env:' '          # MISE_MINIMUM_RELEASE_AGE: 7d'

	run "$check"

	assert_failure
	assert_output 'require-matching-release-age.sh: the minimum release age for mise must be the same in every file:
  dot_config/mise/config.toml.tmpl: 7d
  bootstrap.sh: 7d
  .github/workflows/bats.yaml: not set
  .github/workflows/pre-commit.yaml: 7d'
}

@test "a second, different release age in one file fails, wherever on the line it is set" {
	file_with bootstrap.sh 'export MISE_MINIMUM_RELEASE_AGE=3d' 'MISE_YES=1 MISE_MINIMUM_RELEASE_AGE=0d "$mise_bin" install' 'MISE_MINIMUM_RELEASE_AGE=7d "$mise_bin" exec chezmoi@latest -- chezmoi init'
	file_with .github/workflows/bats.yaml '        env:' '          MISE_MINIMUM_RELEASE_AGE: 7d' '      - run: mise install' '        env: { MISE_MINIMUM_RELEASE_AGE: 4d }'
	file_with dot_config/mise/config.toml.tmpl '{{ if .work -}}' 'minimum_release_age = "7d"' '{{ else -}}' 'minimum_release_age="5d"' '{{ end -}}'

	run "$check"

	assert_failure
	assert_line '  dot_config/mise/config.toml.tmpl: 7d, 5d'
	assert_line '  bootstrap.sh: 3d, 0d, 7d'
	assert_line '  .github/workflows/bats.yaml: 7d, 4d'
}

@test "the same release age set twice in one file passes" {
	file_with bootstrap.sh 'MISE_MINIMUM_RELEASE_AGE=7d "$mise_bin" install' 'MISE_MINIMUM_RELEASE_AGE=7d "$mise_bin" exec chezmoi@latest -- chezmoi init'

	run "$check"

	assert_success
	assert_output ''
}

@test "a listed file that no longer exists fails, naming it" {
	grm .github/workflows/bats.yaml

	run "$check"

	assert_failure
	assert_output --partial '.github/workflows/bats.yaml'
}

@test "no file setting a release age fails" {
	local file

	for file in dot_config/mise/config.toml.tmpl bootstrap.sh .github/workflows/bats.yaml .github/workflows/pre-commit.yaml; do
		file_with "$file" ''
	done

	run "$check"

	assert_failure
	assert_line '  bootstrap.sh: not set'
}

@test "the same release age in every file passes silently, however it is quoted" {
	file_with .github/workflows/bats.yaml '        env:' "          MISE_MINIMUM_RELEASE_AGE: '7d'"
	file_with .github/workflows/pre-commit.yaml '        env:' '          MISE_MINIMUM_RELEASE_AGE: "7d" # a week'

	run "$check"

	assert_success
	assert_output ''
}

@test "a different age for mise's own updates passes" {
	file_with dot_config/mise/config.toml.tmpl '[settings]' 'minimum_release_age = "7d"' 'self_update.minimum_release_age = "14d"'

	run "$check"

	assert_success
	assert_output ''
}

@test "pre-commit runs the check, whichever file is staged" {
	gcp "$source_dir/../../.pre-commit-config.yaml" "$check" .
	file_with bootstrap.sh 'MISE_MINIMUM_RELEASE_AGE=3d "$mise_bin" exec chezmoi@latest -- chezmoi init'
	file_with README.md '# Dotfiles'
	git add .

	PRE_COMMIT_HOME="$pre_commit_home" run pre-commit run require-matching-release-age --files README.md

	assert_failure
	assert_line '  bootstrap.sh: 3d'
}

@test "this repository passes" {
	cd "$source_dir/../.." || return

	run "$check"

	assert_success
	assert_output ''
}
