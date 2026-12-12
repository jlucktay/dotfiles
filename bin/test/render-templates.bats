# shellcheck disable=SC2016,SC2312
bats_require_minimum_version 1.5.0

load "test_helper/bats-assert/load"
load "test_helper/bats-file/load"
load "test_helper/bats-support/load"

setup() {
	source_dir="$(cd "$(gdirname "${BATS_TEST_FILENAME:?}")" &> /dev/null && pwd)"
	check="$source_dir/../../render-templates.sh"
	test_temp_dir="$(temp_make)"
	cd "$test_temp_dir" || return
}

teardown() {
	gchmod --recursive u+w "$test_temp_dir"
	temp_del "$test_temp_dir"
}

template_with() {
	local file=$1
	shift

	printf '%s\n' "$@" > "$file"
}

@test "a template that references undefined data fails, naming the file" {
	template_with dot_gitconfig.tmpl '[user]' '	name = {{ .name }}'

	run "$check" dot_gitconfig.tmpl

	assert_failure
	assert_output --partial 'dot_gitconfig.tmpl'
	assert_output --partial 'map has no entry for key "name"'
}

@test "a template that reads 1Password renders without calling the 1Password CLI, whatever the chezmoi config says" {
	gmkdir --parents tripwire home/.config/chezmoi
	template_with tripwire/op '#!/bin/sh' 'gtouch "${0%/*}/op-was-called"' 'exit 1'
	gchmod +x tripwire/op
	jq --null-input --arg op "$test_temp_dir/tripwire/op" '{onepassword: {command: $op}}' > home/.config/chezmoi/chezmoi.json
	template_with dot_terraformrc.tmpl 'token = "{{ onepasswordRead "op://Personal/Terraform/token" "my.1password.com" }}"' 'work = "{{ onepasswordRead "op://Private/Terraform/token" "ovotech.1password.com" | trim }}"'

	HOME="$test_temp_dir/home" XDG_CONFIG_HOME="$test_temp_dir/home/.config" PATH="$test_temp_dir/tripwire:$PATH" run "$check" dot_terraformrc.tmpl

	assert_success
	assert_output ''
	assert_file_not_exists tripwire/op-was-called
}

@test "each template renders for both the work hostname and a personal one, and every failure is reported" {
	template_with work-only.tmpl '{{ if eq (printf "%.4s" .chezmoi.hostname | lower) "ovo-" }}{{ .workKey }}{{ end }}'
	template_with personal-only.tmpl '{{ if ne (printf "%.4s" .chezmoi.hostname | lower) "ovo-" }}{{ .personalKey }}{{ end }}'
	template_with clean.tmpl '{{ .chezmoi.hostname }}'

	run "$check" work-only.tmpl personal-only.tmpl clean.tmpl

	assert_failure
	assert_equal "${#lines[@]}" 2
	assert_line --index 0 --regexp '^work-only\.tmpl \(work hostname ovo-[^)]*\): .*map has no entry for key "workKey"$'
	assert_line --index 1 --regexp '^personal-only\.tmpl \(personal hostname [^)]*\): .*map has no entry for key "personalKey"$'
}

@test "a branch guarded by lookPath renders as if the tool were installed" {
	template_with dot_gitconfig.tmpl '{{ if lookPath "no-such-tool" }}{{ .toolKey }}{{ end }}'

	run "$check" dot_gitconfig.tmpl

	assert_failure
	assert_line --index 0 --partial 'map has no entry for key "toolKey"'
	assert_line --index 1 --partial 'map has no entry for key "toolKey"'
}

@test "no files pass silently" {
	run "$check"

	assert_success
	assert_output ''
}

@test "pre-commit renders every template, and nothing else" {
	git init --quiet .
	gcp "$source_dir/../../.pre-commit-config.yaml" "$check" .
	gmkdir dot_config
	template_with dot_config/broken.toml.tmpl 'key = "{{ .missingKey }}"'
	template_with .chezmoiignore.tmpl '{{ if .ignoreLibrary }}Library{{ end }}'
	template_with dot_config/clean.toml.tmpl 'home = "{{ .chezmoi.homeDir }}"'
	template_with notes.txt '{{ .missingKey }}'
	git add .

	run pre-commit run render-templates --files dot_config/broken.toml.tmpl .chezmoiignore.tmpl dot_config/clean.toml.tmpl notes.txt

	assert_failure
	assert_line --partial 'dot_config/broken.toml.tmpl (work hostname'
	assert_line --partial 'dot_config/broken.toml.tmpl (personal hostname'
	assert_line --partial '.chezmoiignore.tmpl (work hostname'
	refute_output --partial 'clean.toml.tmpl'
	refute_output --partial 'notes.txt'
}
