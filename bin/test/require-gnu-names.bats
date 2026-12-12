# shellcheck disable=SC2016,SC2312
bats_require_minimum_version 1.5.0

load "test_helper/bats-assert/load"
load "test_helper/bats-file/load"
load "test_helper/bats-support/load"

setup() {
	source_dir="$(cd "$(gdirname "${BATS_TEST_FILENAME:?}")" &> /dev/null && pwd)"
	check="$source_dir/../../require-gnu-names.sh"
	test_temp_dir="$(temp_make)"
	cd "$test_temp_dir" || return
}

teardown() {
	gchmod --recursive u+w "$test_temp_dir"
	temp_del "$test_temp_dir"
}

script_with() {
	local file=$1
	shift

	printf '%s\n' "$@" > "$file"
}

@test "a script that calls plain sed fails, naming the file, the line and the GNU name" {
	script_with edit.sh '#!/usr/bin/env bash' 'set -euo pipefail' 'sed --in-place s/a/b/ file.txt'

	run "$check" edit.sh

	assert_failure
	assert_output "edit.sh:3: sed is a plain name; call gsed instead"
}

@test "a call is caught wherever a command can start" {
	local line

	for line in '	date +%s' 'gsort file.txt | sort --unique' 'x=$(date +%s)' 'echo "today is $(date +%u)"' 'x=`date +%s`' 'make && ls' 'true; ls' 'true || ls' '(ls)' '{ ls; }' 'TZ=UTC date' 'if stat file.txt; then true; fi' 'if true; then ls; fi' 'while true; do ls; done' '! ls' 'command ls' 'exec ls' 'genv LC_ALL=C ls' 'xargs --null ls' 'sudo ls' 'gnohup ls' 'time -p ls' $'case $1 in\n\t*) ls ;;\nesac' 'command "ls"' '/bin/ls' '"$(brew --prefix)/bin/sort"' $'gls \\\n\t| sort'; do
		script_with call.sh "$line"

		run "$check" call.sh

		assert_failure
		assert_output --regexp '^call\.sh:[12]: (date|sort|ls|stat) is a plain name; call g(date|sort|ls|stat) instead$'
	done
}

@test "a wrapper with a GNU name is flagged, and so is the command it wraps" {
	script_with wrap.sh 'env LC_ALL=C ls' 'nice -n 5 gls' 'nohup gsleep 1'

	run "$check" wrap.sh

	assert_failure
	assert_output $'wrap.sh:1: env is a plain name; call genv instead\nwrap.sh:1: ls is a plain name; call gls instead\nwrap.sh:2: nice is a plain name; call gnice instead\nwrap.sh:3: nohup is a plain name; call gnohup instead'
}

@test "a plain name that is not being called passes silently" {
	local line

	for line in '# sed --in-place is GNU only' 'gls # then; sed' 'echo "run sed; then ls | sort"' "echo 'a; sed' \"b && ls\"" $'gawk \'\n\t{ print }; sed\n\'' $'gcat <<EOF\nsed is the macOS sed\nEOF' $'gcat <<-\'END\'\n\tls; sort\n\tEND' 'command -v date &> /dev/null' 'command -V date' 'type date' 'hash date' 'which date' 'stat_binary=stat' "alias ls='gls --color'" 'tool_check rdctl awk' 'for tool in ls sort; do true; done' 'brew install sed' 'gcat <<< ls' 'echo x > ls' $'tools=(\n\tls\n\tsort\n)' $'case $1 in\n\tls) true ;;\nesac' 'echo ${#ls}'; do
		script_with mention.sh "$line"

		run "$check" mention.sh

		assert_success
		assert_output ''
	done
}

@test "case patterns pass silently, and the commands in each branch are checked" {
	script_with patterns.sh 'case $1 in' '	env | nohup) gls ;;' '	ls | sort | date)' '		true' '		;&' '	stat) sed x ;;&' '	*) gls ;;' 'esac' 'ls'

	run "$check" patterns.sh

	assert_failure
	assert_output $'patterns.sh:6: sed is a plain name; call gsed instead\npatterns.sh:9: ls is a plain name; call gls instead'
}

@test "the check resumes after a heredoc ends" {
	script_with heredoc.sh 'gcat <<EOF' 'sed is the macOS sed' 'EOF' 'sed --in-place s/a/b/ file.txt'

	run "$check" heredoc.sh

	assert_failure
	assert_output 'heredoc.sh:4: sed is a plain name; call gsed instead'
}

@test "a script template is checked as written, in every branch" {
	script_with run_once_install.sh.tmpl '{{- if eq .chezmoi.os "darwin" }}' 'gsed --in-place s/a/b/ {{ .chezmoi.homeDir }}/file.txt' '{{- else }}' 'sed --in-place s/a/b/ {{ .chezmoi.homeDir }}/file.txt' '{{- end }}'

	run "$check" run_once_install.sh.tmpl

	assert_failure
	assert_output 'run_once_install.sh.tmpl:4: sed is a plain name; call gsed instead'
}

@test "every call in every file is reported, and each file starts afresh" {
	script_with unterminated.sh 'echo "never closed' 'ls'
	script_with clean.sh 'gls'
	script_with calls.sh 'ls' 'gsort file.txt | sort'

	run "$check" unterminated.sh clean.sh calls.sh

	assert_failure
	assert_output $'calls.sh:1: ls is a plain name; call gls instead\ncalls.sh:2: sort is a plain name; call gsort instead'
}

@test "no files pass silently" {
	run "$check"

	assert_success
	assert_output ''
}

@test "pre-commit checks shell scripts and script templates, except the three exempt files" {
	git init --quiet .
	gcp "$source_dir/../../.pre-commit-config.yaml" "$check" .
	gmkdir --parents bin/lib
	script_with plain.sh '#!/usr/bin/env bash' 'sed --in-place s/a/b/ file.txt'
	script_with run_once_install.sh.tmpl 'sed --in-place s/a/b/ file.txt'
	script_with bootstrap.sh '#!/usr/bin/env bash' 'uname -s'
	script_with posh-git-prompt.sh '#!/usr/bin/env bash' 'sed -e s/a/b/ file.txt'
	script_with bin/lib/300.shflags.v1.3.0.sh '#!/usr/bin/env bash' 'expr 1 + 1'
	script_with notes.txt 'sed --in-place s/a/b/ file.txt'
	git add .

	run pre-commit run require-gnu-names --files plain.sh run_once_install.sh.tmpl bootstrap.sh posh-git-prompt.sh bin/lib/300.shflags.v1.3.0.sh notes.txt

	assert_failure
	assert_line --partial 'plain.sh:2: sed is a plain name; call gsed instead'
	assert_line --partial 'run_once_install.sh.tmpl:1: sed is a plain name; call gsed instead'
	refute_output --partial 'bootstrap.sh:'
	refute_output --partial 'posh-git-prompt.sh:'
	refute_output --partial 'shflags'
	refute_output --partial 'notes.txt:'
}

@test "GNU names, tools with no GNU formula and shell builtins pass silently" {
	script_with tools.sh 'gsed --in-place s/a/b/ file.txt' 'gls' 'git status' 'grep --quiet x file.txt' 'gh pr list' 'go test ./...' 'find . -name x' 'tar --create --file=x.tar x' 'bc --mathlib' 'xargs --null gls' 'echo x' 'printf "%s\n" x' 'test -e file.txt' '[ -e file.txt ]' 'true' 'false' 'pwd'

	run "$check" tools.sh

	assert_success
	assert_output ''
}
