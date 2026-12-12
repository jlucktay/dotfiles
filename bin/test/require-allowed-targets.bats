# shellcheck disable=SC2312
bats_require_minimum_version 1.5.0

load "test_helper/bats-assert/load"
load "test_helper/bats-file/load"
load "test_helper/bats-support/load"

setup() {
	source_dir="$(cd "$(gdirname "${BATS_TEST_FILENAME:?}")" &> /dev/null && pwd)"
	check="$source_dir/../../require-allowed-targets.sh"
	test_temp_dir="$(temp_make)"
	pre_commit_home="${PRE_COMMIT_HOME:-${XDG_CACHE_HOME:-$HOME/.cache}/pre-commit}"

	export HOME="$test_temp_dir/home"
	export XDG_CONFIG_HOME="$HOME/.config" XDG_CACHE_HOME="$HOME/.cache" XDG_DATA_HOME="$HOME/.local/share" XDG_STATE_HOME="$HOME/.local/state"
	gmkdir --parents "$HOME"
	export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.com GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.com

	op_calls="$test_temp_dir/op-calls"
	gmkdir --parents "$test_temp_dir/stubs"
	printf '#!/usr/bin/env bash\necho "op $*" >> %q\nexit 1\n' "$op_calls" > "$test_temp_dir/stubs/op"
	gchmod +x "$test_temp_dir/stubs/op"
	export PATH="$test_temp_dir/stubs:$PATH"

	gmkdir --parents "$test_temp_dir/source"
	cd "$test_temp_dir/source" || return
	git init --quiet .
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

@test "top-level targets not on the allowlist fail, each one named" {
	file_with bin/executable_tool.sh 'true'
	file_with docs/agents/domain.md '# Domain'
	file_with GLOSSARY.md '# Glossary'

	run "$check"

	assert_failure
	assert_output $'require-allowed-targets.sh: GLOSSARY.md is not an allowed top-level target; list it in .chezmoiignore.tmpl, or add it to the allowlist in require-allowed-targets.sh if it belongs in $HOME\nrequire-allowed-targets.sh: docs is not an allowed top-level target; list it in .chezmoiignore.tmpl, or add it to the allowlist in require-allowed-targets.sh if it belongs in $HOME'
}

@test "allowed, hidden and ignored names pass silently, as do scripts and removals" {
	file_with bin/executable_tool.sh 'true'
	file_with private_Library/settings.json '{}'
	file_with Taskfile.yaml 'version: 3'
	file_with dot_bashrc 'true'
	file_with dot_config/tool/config.toml ''
	file_with symlink_dot_vimrc.tmpl '{{ .chezmoi.homeDir }}/.vim/vimrc'
	file_with run_once_install.sh 'true'
	file_with run_lists.sh.tmpl '{{ .chezmoi.os }}'
	file_with .chezmoiremove 'AGENTS.md'
	file_with .chezmoiignore.tmpl 'README.md' 'docs/' '{{ if eq .chezmoi.os .chezmoi.os }}lib/{{ end }}'
	file_with README.md '# Dotfiles'
	file_with docs/adr/0001-decision.md '# Decision'
	file_with lib/helper.sh 'true'
	file_with .scratch/notes.md 'notes'
	file_with .github/workflows/ci.yaml 'on: push'

	run "$check"

	assert_success
	assert_output ''
}

@test "an ignore template that fails to render fails the check" {
	file_with .chezmoiignore.tmpl '{{ if }}'
	file_with GLOSSARY.md '# Glossary'

	run "$check"

	assert_failure
	assert_line --partial '.chezmoiignore.tmpl'
	assert_line --regexp '^require-allowed-targets\.sh: chezmoi could not list the targets of the source state in .*/source$'
}

@test "pre-commit runs the check on the whole source state, whichever file is staged" {
	gcp "$source_dir/../../.pre-commit-config.yaml" "$check" .
	file_with .chezmoiignore.tmpl 'require-allowed-targets.sh'
	file_with GLOSSARY.md '# Glossary'
	git add .

	PRE_COMMIT_HOME="$pre_commit_home" run pre-commit run require-allowed-targets --files .chezmoiignore.tmpl

	assert_failure
	assert_line --partial 'require-allowed-targets.sh: GLOSSARY.md is not an allowed top-level target'
}

@test "pre-commit runs the check when the only staged change deletes an ignore file" {
	gcp "$source_dir/../../.pre-commit-config.yaml" "$check" .
	file_with .chezmoiignore.tmpl 'require-allowed-targets.sh' 'GLOSSARY.md'
	file_with GLOSSARY.md '# Glossary'
	git add .
	git commit --quiet --no-verify --message='Add a glossary'
	git rm --quiet .chezmoiignore.tmpl

	PRE_COMMIT_HOME="$pre_commit_home" run pre-commit run require-allowed-targets

	assert_failure
	assert_line --partial 'require-allowed-targets.sh: GLOSSARY.md is not an allowed top-level target'
}

@test "this source state passes, without calling 1Password" {
	cd "$source_dir/../.." || return

	run "$check"

	assert_success
	assert_output ''
	assert_file_not_exists "$op_calls"
}

@test "templates that read 1Password are not rendered" {
	file_with dot_terraformrc.tmpl '{{ onepasswordRead "op://vault/item/field" }}'
	file_with bin/executable_secret.sh.tmpl '{{ onepasswordRead "op://vault/item/field" }}'
	file_with secret.txt.tmpl '{{ onepasswordRead "op://vault/item/field" }}'

	run "$check"

	assert_failure
	assert_output --partial 'secret.txt is not an allowed top-level target'
	assert_file_not_exists "$op_calls"
}

@test "the op stub records a template that reads 1Password" {
	run chezmoi execute-template '{{ onepasswordRead "op://vault/item/field" }}'

	assert_failure
	assert_file_exists "$op_calls"
}

@test "run from a git worktree, the worktree's source state is read, not the main checkout's" {
	local main="$HOME/.local/share/chezmoi"
	local worktree="$main/.claude/worktrees/leak"

	gmkdir --parents "$main"
	cd "$main" || return
	git init --quiet .
	file_with bin/executable_tool.sh 'true'
	git add .
	git commit --quiet --message='Add a tool'
	git worktree add --quiet "$worktree"
	file_with notes.txt 'only in the main checkout'
	file_with "$worktree/GLOSSARY.md" '# Glossary'

	cd "$worktree" || return
	run "$check"

	assert_failure
	assert_output --partial 'GLOSSARY.md is not an allowed top-level target'
	refute_output --partial 'notes.txt'
}
