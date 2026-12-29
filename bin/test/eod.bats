# shellcheck disable=SC2016,SC2030,SC2031,SC2312
bats_require_minimum_version 1.5.0

load "test_helper/bats-assert/load"
load "test_helper/bats-file/load"
load "test_helper/bats-support/load"

setup() {
	source_dir="$(cd "$(gdirname "${BATS_TEST_FILENAME:?}")" &> /dev/null && pwd)"
	test_temp_dir="$(temp_make)"

	export HOME="$test_temp_dir/home"
	export EOD_APPLICATIONS_DIR="$test_temp_dir/Applications"
	export CALLS="$test_temp_dir/calls"
	gmkdir --parents "$HOME" "$EOD_APPLICATIONS_DIR" "$test_temp_dir/bin" "$test_temp_dir/fakes"
	: > "$CALLS"

	gcp "$source_dir/../executable_eod.sh" "$test_temp_dir/bin/eod.sh"
	gcp --recursive "$source_dir/../lib" "$test_temp_dir/bin/lib"
	gchmod u+x "$test_temp_dir/bin/eod.sh"

	for tool in bash gbasename gdate gdirname; do
		gln --symbolic "$(command -v "$tool")" "$test_temp_dir/fakes/$tool"
	done

	fake mise 'exit 1'
	fake osascript
	fake open
	fake killall
	fake pgrep 'exit 1'
	fake_backup 'exit 0'
}

teardown() {
	gchmod --recursive u+w "$test_temp_dir"
	temp_del "$test_temp_dir"
}

# Each fake records its name and arguments in the calls file, then runs the given body.
fake() {
	printf '#!/bin/bash\necho "%s $*" >> "$CALLS"\n%s\n' "$1" "${2:-}" > "$test_temp_dir/fakes/$1"
	gchmod u+x "$test_temp_dir/fakes/$1"
}

fake_backup() {
	fake eod-backup.sh "$1"
	gmv "$test_temp_dir/fakes/eod-backup.sh" "$test_temp_dir/bin/eod-backup.sh"
}

# Leaves Homebrew and mise off PATH, so a tool a test doesn't fake is missing even where it is really installed.
run_eod() {
	PATH="$test_temp_dir/fakes:/usr/bin:/bin" run "$test_temp_dir/bin/eod.sh"
}

@test "a machine with none of the optional tools or apps still backs up and releases keep-awake" {
	run_eod

	assert_success
	run gcat "$CALLS"
	assert_line --partial 'eod-backup.sh'
	assert_line --partial 'killall'
	refute_line --partial 'osascript'
}

@test "a running KeepingYouAwake is switched off, after the backup, and caffeinate is left alone" {
	gmkdir "$EOD_APPLICATIONS_DIR/KeepingYouAwake.app"
	fake pgrep '[[ $* == "-x KeepingYouAwake" ]]'

	run_eod

	assert_success
	run grep --extended-regexp '^(eod-backup.sh|open|killall)' "$CALLS"
	assert_line --index 0 --partial 'eod-backup.sh'
	assert_line --index 1 'open --background keepingyouawake:///deactivate'
	assert_equal "${#lines[@]}" 2
}

@test "a closed KeepingYouAwake is not launched, since it can switch itself on at launch" {
	gmkdir "$EOD_APPLICATIONS_DIR/KeepingYouAwake.app"

	run_eod

	assert_success
	run gcat "$CALLS"
	refute_line --partial 'open'
	refute_line --partial 'killall'
}

@test "a skipped backup is reported as skipped, not failed" {
	fake_backup 'exit 75'

	run_eod

	assert_success
	assert_output --partial 'Claude Code memory backup skipped'
	refute_output --partial 'backup failed'
}

@test "a failed backup is reported, and keep-awake is still released" {
	fake_backup 'exit 3'

	run_eod

	assert_success
	assert_output --partial 'Claude Code memory backup failed'
	run gcat "$CALLS"
	assert_line --partial 'killall'
}

# Docker with one ordinary container and a kind cluster called 'dev' running.
fake_docker() {
	fake docker 'if [[ $1 == ps ]]; then printf "%s\n" web dev-control-plane; fi'
}

@test "confirming the cleanup removes containers, and removes a kind cluster through kind" {
	fake_docker
	fake gum
	fake kind

	run_eod

	assert_success
	run gcat "$CALLS"
	assert_line 'docker rm --force web'
	assert_line 'kind delete cluster --name=dev'
	refute_line 'docker rm --force dev-control-plane'
}

@test "without kind, a kind cluster's container is removed like any other" {
	fake_docker
	fake gum

	run_eod

	assert_success
	run gcat "$CALLS"
	assert_line 'docker rm --force web'
	assert_line 'docker rm --force dev-control-plane'
	assert_line --partial 'eod-backup.sh'
}

@test "declining the cleanup removes nothing and carries on to the backup" {
	fake_docker
	fake gum 'exit 1'
	fake kind

	run_eod

	assert_success
	run gcat "$CALLS"
	refute_line --partial 'docker rm'
	refute_line --partial 'kind delete'
	assert_line --partial 'eod-backup.sh'
}

@test "each work step runs where its tool, app or config file is present" {
	fake warp-cli
	fake ob
	fake yq
	gmkdir --parents "$HOME/.kube" "$EOD_APPLICATIONS_DIR/Slack.app" "$HOME/Applications/Chrome Apps.localized/Google Chat.app"
	: > "$HOME/.kube/config"

	run_eod

	assert_success
	run gcat "$CALLS"
	assert_line 'warp-cli disconnect'
	assert_line "yq eval --inplace del(.current-context) $HOME/.kube/config"
	refute_line --partial 'argocd'
	assert_line 'osascript -e quit app "Google Chat"'
	assert_line 'osascript -e quit app "Slack"'
	assert_line "ob sync --path $HOME/jlucktay-obsidian"
}
