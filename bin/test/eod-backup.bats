# shellcheck disable=SC2016,SC2030,SC2031,SC2312
bats_require_minimum_version 1.5.0

load "test_helper/bats-assert/load"
load "test_helper/bats-file/load"
load "test_helper/bats-support/load"

setup() {
	source_dir="$(cd "$(gdirname "${BATS_TEST_FILENAME:?}")" &> /dev/null && pwd)"
	test_temp_dir="$(temp_make)"

	export HOME="$test_temp_dir/home"
	my_drive="$HOME/Library/CloudStorage/GoogleDrive-jlucktay@gmail.com/My Drive"
	memory="$HOME/.claude/projects/-a-project/memory"
	gmkdir --parents "$my_drive" "$memory" "$test_temp_dir/bin" "$test_temp_dir/fakes"

	gcp "$source_dir/../executable_eod-backup.sh" "$test_temp_dir/bin/eod-backup.sh"
	gcp --recursive "$source_dir/../lib" "$test_temp_dir/bin/lib"
	gchmod u+x "$test_temp_dir/bin/eod-backup.sh"

	export FAKE_HOSTNAME='Katerinas-MBP'
	fake chezmoi 'printf "{\"chezmoi\":{\"hostname\":\"%s\"}}\n" "$FAKE_HOSTNAME"'
	fake mise 'exit 1'
	fake osascript ':'
	fake pgrep 'echo 123'

	PATH="$test_temp_dir/bin:$test_temp_dir/fakes:$PATH"
}

teardown() {
	gchmod --recursive u+w "$test_temp_dir"
	temp_del "$test_temp_dir"
}

fake() {
	printf '#!/usr/bin/env bash\n%s\n' "$2" > "$test_temp_dir/fakes/$1"
	gchmod u+x "$test_temp_dir/fakes/$1"
}

@test "a personal machine backs its memories up under its own machine key" {
	echo 'a fact' > "$memory/fact.md"

	run eod-backup.sh

	assert_success
	assert_equal "$(< "$my_drive/Claude/katerinas-mbp/projects/-a-project/memory/fact.md")" 'a fact'
}

@test "a machine that is not listed as personal skips the backup with a warning and writes nothing" {
	echo 'a fact' > "$memory/fact.md"
	FAKE_HOSTNAME='New-Work-Laptop'

	run eod-backup.sh

	assert_failure 75
	assert_output --partial "'new-work-laptop' is not listed as a personal machine"
	assert_dir_not_exist "$my_drive/Claude"
}

@test "a deleted memory moves to the machine's own .deleted folder" {
	echo 'kept' > "$memory/kept.md"
	echo 'also kept' > "$memory/also-kept.md"
	echo 'unwanted' > "$memory/unwanted.md"
	eod-backup.sh
	grm "$memory/unwanted.md"

	run eod-backup.sh

	assert_success
	assert_file_not_exist "$my_drive/Claude/katerinas-mbp/projects/-a-project/memory/unwanted.md"
	assert_equal "$(gcat "$my_drive"/Claude/katerinas-mbp/.deleted/*/projects/-a-project/memory/unwanted.md)" 'unwanted'
}

@test "another machine's backup is left alone" {
	other_backup="$my_drive/Claude/another-mac/projects/-a-project/memory"
	gmkdir --parents "$other_backup"
	echo 'from elsewhere' > "$other_backup/elsewhere.md"
	echo 'a fact' > "$memory/fact.md"

	run eod-backup.sh

	assert_success
	assert_equal "$(< "$other_backup/elsewhere.md")" 'from elsewhere'
}

@test "a backup that would remove most of the backed up files stops before removing any" {
	echo 'one' > "$memory/one.md"
	echo 'two' > "$memory/two.md"
	echo 'three' > "$memory/three.md"
	eod-backup.sh
	grm "$memory/one.md" "$memory/two.md"

	run eod-backup.sh

	assert_failure 1
	assert_output --partial "backed up files count '3', planned removal count '2'"
	assert_file_exist "$my_drive/Claude/katerinas-mbp/projects/-a-project/memory/one.md"
}

@test "a signed-out Google Drive fails without creating a plain local folder in its place" {
	echo 'a fact' > "$memory/fact.md"
	grm --recursive "$HOME/Library/CloudStorage"

	run eod-backup.sh

	assert_failure 1
	assert_output --partial 'Google Drive is signed out or signed in as another account'
	assert_dir_not_exist "$HOME/Library/CloudStorage"
}

@test "a backup that Google Drive reports an error for fails and names the file" {
	echo 'a fact' > "$memory/fact.md"
	fake osascript 'printf "error\t/drive/fact.md\tquota exceeded\n"'

	run eod-backup.sh

	assert_failure 1
	assert_output --partial 'Google Drive has not accepted the backup'
	assert_output --partial '/drive/fact.md'
}

@test "files outside the memory folders are not backed up" {
	echo 'a fact' > "$memory/fact.md"
	echo 'a transcript' > "$HOME/.claude/projects/-a-project/session.jsonl"
	gmkdir --parents "$HOME/.claude/memory-stores/retired"
	echo 'retired' > "$HOME/.claude/memory-stores/retired/old.md"

	run eod-backup.sh

	assert_success
	run find "$my_drive/Claude/katerinas-mbp" -type f
	assert_output "$my_drive/Claude/katerinas-mbp/projects/-a-project/memory/fact.md"
}
