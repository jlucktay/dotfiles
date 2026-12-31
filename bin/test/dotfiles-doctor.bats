# shellcheck disable=SC2016,SC2030,SC2031,SC2088,SC2312,SC2329
bats_require_minimum_version 1.5.0

load "test_helper/bats-assert/load"
load "test_helper/bats-file/load"
load "test_helper/bats-support/load"

setup() {
	source_dir="$(cd "$(gdirname "${BATS_TEST_FILENAME:?}")" &> /dev/null && pwd)"
	test_temp_dir="$(temp_make)"

	# shellcheck source-path=SCRIPTDIR/.. source=executable_dotfiles-doctor.sh
	source "$source_dir/../executable_dotfiles-doctor.sh"

	HOME="$test_temp_dir/home"
	gmkdir --parents "$HOME"
	os_name=Darwin
	chezmoi_source="$test_temp_dir/source"
	gmkdir --parents "$chezmoi_source"
	agent_socket="$HOME/Library/Group Containers/2BUA8C4S2C.com.1password/t/agent.sock"
	short_socket=''
}

teardown() {
	if [[ -n $short_socket ]]; then
		grm --force "$short_socket"
	fi

	gchmod --recursive u+w "$test_temp_dir"
	temp_del "$test_temp_dir"
}

@test "Homebrew passes when brew is on PATH" {
	brew() { :; }

	run check_homebrew

	assert_success
	assert_output 'pass   Homebrew is installed and on PATH'
}

@test "Homebrew fails with the install step when brew is not on PATH" {
	PATH=/usr/bin:/bin run check_homebrew

	assert_success
	assert_output --partial 'FAIL   Homebrew is installed and on PATH'
	assert_output --partial 'fix: install Homebrew from https://brew.sh'
}

@test "Homebrew is skipped off macOS" {
	os_name=Linux

	run check_homebrew

	assert_success
	assert_output 'skip   Homebrew is installed and on PATH: macOS only'
}

@test "HostName passes when any name is pinned" {
	scutil() {
		[[ $* == '--get HostName' ]] && echo some-machine
	}

	run check_host_name

	assert_success
	assert_output 'pass   HostName is pinned'
}

@test "HostName fails with the pin step when none is set" {
	scutil() {
		echo >&2 'HostName: not set'

		return 1
	}

	run check_host_name

	assert_success
	assert_output "$(printf '%s\n' \
		'FAIL   HostName is pinned: it is not set, so the machine key can change with the network' \
		'       fix: sudo scutil --set HostName <name>')"
}

@test "HostName is skipped off macOS" {
	os_name=Linux

	run check_host_name

	assert_success
	assert_output 'skip   HostName is pinned: macOS only'
}

@test "the doctor includes the HostName check" {
	stub_every_check
	check_host_name() {
		report fail 'HostName is pinned'
	}

	run main

	assert_failure
	assert_line 'FAIL   HostName is pinned'
}

@test "mise passes when it is executable at ~/bin/mise" {
	gmkdir "$HOME/bin"
	printf '#!/bin/sh\n' > "$HOME/bin/mise"
	gchmod u+x "$HOME/bin/mise"

	run check_mise_installed

	assert_success
	assert_output 'pass   mise is installed at ~/bin/mise'
}

@test "mise fails with the bootstrap step when ~/bin/mise is missing" {
	run check_mise_installed

	assert_success
	assert_output --partial 'FAIL   mise is installed at ~/bin/mise'
	assert_output --partial 'fix: curl --fail --location --silent https://raw.githubusercontent.com/jlucktay/dotfiles/main/bootstrap.sh | bash'
}

@test "mise doctor passes when it exits zero, whatever its warnings" {
	mise() {
		printf '%s\n' '1 warning found:' '' '1. new mise version 2027.1.0 available' '' 'No problems found'
	}

	run check_mise_doctor

	assert_success
	assert_output 'pass   mise doctor reports no problems'
}

@test "mise doctor fails with only the problems it lists" {
	mise() {
		printf '%s\n' \
			'1 warning found:' \
			'' \
			'1. new mise version 2027.1.0 available' \
			'' \
			'2 problems found:' \
			'' \
			'1. mise is not activated, run mise help activate or' \
			'   read documentation at https://mise.jdx.dev for activation instructions.' \
			'' \
			'2. failed to load settings'

		return 1
	}

	run check_mise_doctor

	assert_success
	assert_output "$(printf '%s\n' \
		'FAIL   mise doctor reports no problems: 2 problems found' \
		'       1. mise is not activated, run mise help activate or' \
		'          read documentation at https://mise.jdx.dev for activation instructions.' \
		'       2. failed to load settings' \
		"       fix: open a new terminal so mise activates, then run 'mise doctor' for the full report")"
}

@test "mise tools pass when none is missing" {
	mise() { :; }

	run check_mise_tools

	assert_success
	assert_output 'pass   every mise tool is installed'
}

@test "mise tools fail naming each missing tool" {
	mise() {
		if [[ $* == 'ls --missing' ]]; then
			printf '%s\n' 'shellcheck  0.11.0  ~/.config/mise/config.toml  0.11.0' 'node  26  ~/.config/mise/config.toml  26'
		fi
	}

	run check_mise_tools

	assert_success
	assert_output "$(printf '%s\n' \
		'FAIL   every mise tool is installed: 2 missing' \
		'       shellcheck  0.11.0  ~/.config/mise/config.toml  0.11.0' \
		'       node  26  ~/.config/mise/config.toml  26' \
		'       fix: mise install')"
}

@test "chezmoi doctor passes over its warning, info and skipped rows" {
	chezmoi() {
		printf '%s\n' \
			'RESULT    CHECK                       MESSAGE' \
			'ok        version                     v2.74.2' \
			'warning   latest-version              v2.75.0' \
			'warning   suspicious-entries          ~/.local/share/chezmoi/dot_config/chezmoi/symlink_chezmoi.json.tmpl' \
			'info      pinentry-command            not set' \
			'skipped   gpg-command                 skipped'
	}

	run check_chezmoi_doctor

	assert_success
	assert_output 'pass   chezmoi doctor reports no errors'
}

@test "chezmoi doctor fails with only its error and failed rows" {
	chezmoi() {
		printf '%s\n' \
			'RESULT    CHECK                       MESSAGE' \
			'ok        version                     v2.74.2' \
			'warning   latest-version              v2.75.0' \
			'error     config-file                 ~/.config/chezmoi/chezmoi.json: invalid character' \
			'failed    hardlink                    operation not permitted'
	}

	run check_chezmoi_doctor

	assert_success
	assert_output "$(printf '%s\n' \
		'FAIL   chezmoi doctor reports no errors: 2 rows' \
		'       error     config-file                 ~/.config/chezmoi/chezmoi.json: invalid character' \
		'       failed    hardlink                    operation not permitted' \
		"       fix: run 'chezmoi doctor' for the full report")"
}

@test "the chezmoi source passes when its origin is jlucktay/dotfiles" {
	git() {
		if [[ $* == "-C $chezmoi_source remote get-url origin" ]]; then
			echo 'https://github.com/jlucktay/dotfiles.git'
		fi
	}

	run check_chezmoi_source

	assert_success
	assert_output 'pass   chezmoi is initialised from jlucktay/dotfiles'
}

@test "the chezmoi source fails with the init step when chezmoi has no source directory" {
	chezmoi_source=''

	run check_chezmoi_source

	assert_success
	assert_output --partial 'FAIL   chezmoi is initialised from jlucktay/dotfiles'
	assert_output --partial 'fix: chezmoi init jlucktay'
}

@test "the chezmoi source fails when its origin is another repository" {
	git() {
		echo 'git@github.com:someone/dotfiles.git'
	}

	run check_chezmoi_source

	assert_success
	assert_output --partial "FAIL   chezmoi is initialised from jlucktay/dotfiles: origin is 'git@github.com:someone/dotfiles.git'"
}

@test "chezmoi status passes when every target is in sync" {
	with_prompts=true
	chezmoi() { :; }

	run check_chezmoi_status

	assert_success
	assert_output 'pass   every target is in sync with the source state'
}

@test "chezmoi status fails listing each target out of sync" {
	with_prompts=true
	chezmoi() {
		printf '%s\n' ' M .gitconfig' 'R  100.install.sh'
	}

	run check_chezmoi_status

	assert_success
	assert_output "$(printf '%s\n' \
		'FAIL   every target is in sync with the source state: 2 targets differ' \
		'        M .gitconfig' \
		'       R  100.install.sh' \
		'       fix: chezmoi apply')"
}

@test "the Brewfile passes when brew bundle check is satisfied" {
	brew() {
		[[ $* == "bundle check --file=$chezmoi_source/Brewfile" ]]
	}

	run check_brewfile

	assert_success
	assert_output 'pass   every Brewfile dependency is installed'
}

@test "the Brewfile fails with the install step when brew bundle check is not satisfied" {
	brew() {
		echo "brew bundle can't satisfy your Brewfile's dependencies."

		return 1
	}

	run check_brewfile

	assert_success
	assert_output --partial 'FAIL   every Brewfile dependency is installed'
	assert_output --partial "fix: brew bundle install --file=$chezmoi_source/Brewfile"
}

@test "a run_once_ script passes when its current contents have run" {
	gtouch "$chezmoi_source/run_once_100.install.sh.tmpl"
	chezmoi() {
		case $* in
			"cat $HOME/100.install.sh") printf '#!/bin/sh\necho one\n' ;;
			'state get-bucket --bucket=scriptState') echo '{"f5dd87fa1cf3d592ff0ba84641abfe39bacecaad5e003c74aa181ccb54c2cc9a":{"name":"100.install.sh","runAt":"2026-12-01T09:00:00Z"}}' ;;
			'state get-bucket --bucket=entryState') echo '{}' ;;
			*) return 1 ;;
		esac
	}

	run check_chezmoi_scripts

	assert_success
	assert_output 'pass   run_once_ script 100.install.sh has run'
}

@test "a run_once_ script fails when only an earlier version of it has run" {
	gtouch "$chezmoi_source/run_once_after_102.pre-commit-install.sh"
	chezmoi() {
		case $* in
			"cat $HOME/102.pre-commit-install.sh") printf '#!/bin/sh\necho one\n' ;;
			'state get-bucket --bucket=scriptState') echo '{"0000000000000000000000000000000000000000000000000000000000000000":{"name":"102.pre-commit-install.sh","runAt":"2026-12-01T09:00:00Z"}}' ;;
			'state get-bucket --bucket=entryState') echo '{}' ;;
			*) return 1 ;;
		esac
	}

	run check_chezmoi_scripts

	assert_success
	assert_output --partial 'FAIL   run_once_ script 102.pre-commit-install.sh has run: it changed since it last ran successfully'
	assert_output --partial 'fix: chezmoi apply'
}

@test "a run_once_ script fails when it has never run successfully" {
	gtouch "$chezmoi_source/run_once_100.install.sh.tmpl"
	chezmoi() {
		case $* in
			"cat $HOME/100.install.sh") printf '#!/bin/sh\necho one\n' ;;
			'state get-bucket --bucket=scriptState') echo '{}' ;;
			'state get-bucket --bucket=entryState') echo '{}' ;;
			*) return 1 ;;
		esac
	}

	run check_chezmoi_scripts

	assert_success
	assert_output --partial 'FAIL   run_once_ script 100.install.sh has run: it has never run successfully'
}

@test "a run_once_ script that renders empty on this machine is skipped" {
	gtouch "$chezmoi_source/run_once_101.macos_defaults.sh.tmpl"
	chezmoi() {
		case $* in
			"cat $HOME/101.macos_defaults.sh") printf '\n' ;;
			'state get-bucket --bucket=scriptState') echo '{}' ;;
			'state get-bucket --bucket=entryState') echo '{}' ;;
			*) return 1 ;;
		esac
	}

	run check_chezmoi_scripts

	assert_success
	assert_output 'skip   run_once_ script 101.macos_defaults.sh has run: it renders empty on this machine'
}

@test "a run_onchange_ script passes when its current contents have run" {
	gtouch "$chezmoi_source/run_onchange_104.personal_app_preferences_itsycal.sh.tmpl"
	chezmoi() {
		case $* in
			"cat $HOME/104.personal_app_preferences_itsycal.sh") printf '#!/bin/sh\necho one\n' ;;
			'state get-bucket --bucket=scriptState') echo '{}' ;;
			'state get-bucket --bucket=entryState') echo "{\"$HOME/104.personal_app_preferences_itsycal.sh\":{\"contentsSHA256\":\"f5dd87fa1cf3d592ff0ba84641abfe39bacecaad5e003c74aa181ccb54c2cc9a\",\"type\":\"script\"}}" ;;
			*) return 1 ;;
		esac
	}

	run check_chezmoi_scripts

	assert_success
	assert_output 'pass   run_onchange_ script 104.personal_app_preferences_itsycal.sh has run'
}

@test "a run_onchange_ script fails when it changed since it last ran" {
	gtouch "$chezmoi_source/run_onchange_105.personal_app_preferences_rectangle.sh.tmpl"
	chezmoi() {
		case $* in
			"cat $HOME/105.personal_app_preferences_rectangle.sh") printf '#!/bin/sh\necho one\n' ;;
			'state get-bucket --bucket=scriptState') echo '{}' ;;
			'state get-bucket --bucket=entryState') echo "{\"$HOME/105.personal_app_preferences_rectangle.sh\":{\"contentsSHA256\":\"0000000000000000000000000000000000000000000000000000000000000000\",\"type\":\"script\"}}" ;;
			*) return 1 ;;
		esac
	}

	run check_chezmoi_scripts

	assert_success
	assert_output "$(printf '%s\n' \
		'FAIL   run_onchange_ script 105.personal_app_preferences_rectangle.sh has run: it changed since it last ran successfully' \
		'       fix: chezmoi apply')"
}

@test "a run_onchange_ script fails when it has never run successfully" {
	gtouch "$chezmoi_source/run_onchange_103.personal_app_preferences_hidden_bar.sh.tmpl"
	chezmoi() {
		case $* in
			"cat $HOME/103.personal_app_preferences_hidden_bar.sh") printf '#!/bin/sh\necho one\n' ;;
			'state get-bucket --bucket='*) echo '{}' ;;
			*) return 1 ;;
		esac
	}

	run check_chezmoi_scripts

	assert_success
	assert_output --partial 'FAIL   run_onchange_ script 103.personal_app_preferences_hidden_bar.sh has run: it has never run successfully'
}

@test "each macOS default the defaults script writes is checked against what macOS reads back" {
	chezmoi() {
		if [[ $* == "cat $HOME/101.macos_defaults.sh" ]]; then
			printf '%s\n' \
				'#!/usr/bin/env bash' \
				'defaults write com.apple.dock autohide -bool true          # Auto-hide' \
				'defaults write com.apple.dock orientation -string "bottom" # Set position' \
				'defaults write com.apple.driver.AppleBluetoothMultitouch.trackpad Clicking -bool false # Disable tap to click' \
				'defaults write com.apple.screencapture location -string "$HOME"/Downloads # Set the location to save to' \
				'killall Dock'
		fi
	}
	defaults() {
		case "$2 $3" in
			'com.apple.dock autohide') echo 1 ;;
			'com.apple.dock orientation') echo left ;;
			'com.apple.driver.AppleBluetoothMultitouch.trackpad Clicking') echo 0 ;;
			'com.apple.screencapture location') echo '~/Downloads/' ;;
			*) return 1 ;;
		esac
	}

	run check_macos_defaults

	assert_success
	assert_output "$(printf '%s\n' \
		'pass   macOS default com.apple.dock autohide' \
		"FAIL   macOS default com.apple.dock orientation: reads 'left', expected 'bottom'" \
		'       fix: defaults write com.apple.dock orientation -string "bottom"' \
		'pass   macOS default com.apple.driver.AppleBluetoothMultitouch.trackpad Clicking' \
		'pass   macOS default com.apple.screencapture location')"
}

@test "a macOS default that was never written fails" {
	chezmoi() {
		echo 'defaults write com.apple.finder _FXShowPosixPathInTitle -bool false # Do not show full POSIX path'
	}
	defaults() {
		return 1
	}

	run check_macos_defaults

	assert_success
	assert_output "$(printf '%s\n' \
		"FAIL   macOS default com.apple.finder _FXShowPosixPathInTitle: is not set, expected '0'" \
		'       fix: defaults write com.apple.finder _FXShowPosixPathInTitle -bool false')"
}

@test "the pre-commit hook passes when pre-commit generated it" {
	gmkdir --parents "$chezmoi_source/.git/hooks"
	printf '%s\n' '#!/usr/bin/env bash' '# File generated by pre-commit: https://pre-commit.com' > "$chezmoi_source/.git/hooks/pre-commit"
	git() {
		[[ $* == "-C $chezmoi_source rev-parse --git-path hooks/pre-commit" ]] && echo '.git/hooks/pre-commit'
	}

	run check_pre_commit_hook

	assert_success
	assert_output 'pass   the pre-commit hook is installed in the source directory'
}

@test "the pre-commit hook fails when the hook is missing" {
	git() {
		echo '.git/hooks/pre-commit'
	}

	run check_pre_commit_hook

	assert_success
	assert_output --partial 'FAIL   the pre-commit hook is installed in the source directory'
	assert_output --partial "fix: (cd '$chezmoi_source' && pre-commit install)"
}

@test "Git's secrets pass when the email address and signing key are set" {
	git() {
		case $* in
			'config --global user.email') echo 'someone@example.com' ;;
			'config --global user.signingkey') echo 'ssh-ed25519 AAAA' ;;
			*) return 1 ;;
		esac
	}

	run check_git_secrets

	assert_success
	assert_output "pass   the second apply filled in Git's email address and signing key"
}

@test "Git's secrets fail naming each setting the second apply left empty" {
	git() {
		[[ $* == 'config --global user.email' ]] && echo 'someone@example.com'

		return 0
	}

	run check_git_secrets

	assert_success
	assert_output --partial "FAIL   the second apply filled in Git's email address and signing key: user.signingkey is empty"
	assert_output --partial 'fix: sign in to the 1Password CLI, then run chezmoi apply'
}

@test "the eternal history passes once seeded" {
	echo 'ls' > "$HOME/.bash_eternal_history"
	gtouch "$HOME/.bash_eternal_history.bak"

	run check_eternal_history

	assert_success
	assert_output "pass   this machine's eternal history is seeded"
}

@test "the eternal history fails with the seed step when the previous history was never kept" {
	echo 'ls' > "$HOME/.bash_eternal_history"

	run check_eternal_history

	assert_success
	assert_output --partial "FAIL   this machine's eternal history is seeded: '$HOME/.bash_eternal_history.bak' is missing"
	assert_output --partial 'fix: git -C "$(chezmoi source-path)" restore --source=HEAD --worktree -- bash_eternal_history/ && "$(chezmoi source-path)/coalesce-eternal-history.sh"'
}

@test "the 1Password CLI check is skipped, without calling op, unless prompts are allowed" {
	op() {
		echo 'op was called'
	}

	run check_op_signed_in

	assert_success
	assert_output 'skip   the 1Password CLI is signed in: may raise a 1Password prompt; pass --with-prompts to run it'
}

@test "the 1Password CLI passes when op whoami succeeds" {
	with_prompts=true
	op() {
		[[ $* == whoami ]] && echo 'URL: https://my.1password.com'
	}

	run check_op_signed_in

	assert_success
	assert_output 'pass   the 1Password CLI is signed in'
}

@test "the 1Password CLI fails with the sign-in step when op whoami fails" {
	with_prompts=true
	op() {
		echo '[ERROR] account is not signed in'

		return 1
	}

	run check_op_signed_in

	assert_success
	assert_output "$(printf '%s\n' \
		'FAIL   the 1Password CLI is signed in: [ERROR] account is not signed in' \
		"       fix: op signin, or turn on the 1Password app's CLI integration")"
}

@test "chezmoi status is skipped unless prompts are allowed" {
	with_prompts=false

	run check_chezmoi_status

	assert_success
	assert_output 'skip   every target is in sync with the source state: may raise a 1Password prompt; pass --with-prompts to run it'
}

@test "the 1Password SSH agent passes when its socket exists" {
	short_socket=$(gmktemp --dry-run /tmp/doctor.XXXXXX)
	agent_socket=$short_socket
	python3 -I -c 'import socket, sys; socket.socket(socket.AF_UNIX).bind(sys.argv[1])' "$short_socket"

	run check_ssh_agent

	assert_success
	assert_output 'pass   the 1Password SSH agent is running'
}

@test "the 1Password SSH agent fails with the setting to turn on when its socket is missing" {
	run check_ssh_agent

	assert_success
	assert_output --partial "FAIL   the 1Password SSH agent is running: '$HOME/Library/Group Containers/2BUA8C4S2C.com.1password/t/agent.sock' is not a socket"
	assert_output --partial "fix: in the 1Password app, open Settings → Developer and turn on \"Use the SSH agent\""
}

@test "the approval setting is a manual reminder" {
	run check_ssh_agent_approval

	assert_success
	assert_output --partial 'manual 1Password asks approval for each new request'
}

@test "the direct host alias passes when it resolves to github.com through the 1Password agent" {
	ssh() {
		[[ $* == '-G github.com-dotfiles-direct' ]] || return 1
		printf '%s\n' \
			'host github.com-dotfiles-direct' \
			'hostname github.com' \
			'user git' \
			"identityfile $HOME/.ssh/github.com-dotfiles-direct.pub" \
			'identityagent ~/Library/Group Containers/2BUA8C4S2C.com.1password/t/agent.sock'
	}

	run check_ssh_direct_host

	assert_success
	assert_output 'pass   the github.com-dotfiles-direct SSH host resolves through the 1Password agent'
}

@test "the direct host alias fails naming each setting that differs" {
	ssh() {
		printf '%s\n' \
			'host github.com-dotfiles-direct' \
			'hostname github.com-dotfiles-direct' \
			"identityfile $HOME/.ssh/id_rsa" \
			'identityagent none'
	}

	run check_ssh_direct_host

	assert_success
	assert_output "$(printf '%s\n' \
		"FAIL   the github.com-dotfiles-direct SSH host resolves through the 1Password agent: hostname is 'github.com-dotfiles-direct', expected 'github.com'" \
		"       identityagent is 'none', expected '$HOME/Library/Group Containers/2BUA8C4S2C.com.1password/t/agent.sock'" \
		"       identityfile is '$HOME/.ssh/id_rsa', expected '$HOME/.ssh/github.com-dotfiles-direct.pub'" \
		'       fix: chezmoi apply ~/.ssh/config')"
}

@test "the direct remote passes when it points at the direct host" {
	git() {
		[[ $* == "-C $chezmoi_source remote get-url direct" ]] && echo 'git@github.com-dotfiles-direct:jlucktay/dotfiles.git'
	}

	run check_direct_remote

	assert_success
	assert_output 'pass   the direct remote is added'
}

@test "the direct remote fails with the add step when it is missing" {
	git() {
		return 2
	}

	run check_direct_remote

	assert_success
	assert_output --partial "FAIL   the direct remote is added: the source directory has no direct remote"
	assert_output --partial 'fix: git -C "$(chezmoi source-path)" remote add direct git@github.com-dotfiles-direct:jlucktay/dotfiles.git'
}

@test "Homebrew Bash passes when /etc/shells lists it" {
	etc_shells="$test_temp_dir/shells"
	printf '%s\n' /bin/bash /opt/homebrew/bin/bash > "$etc_shells"
	brew() {
		[[ $* == --prefix ]] && echo /opt/homebrew
	}

	run check_etc_shells

	assert_success
	assert_output 'pass   Homebrew Bash is listed in /etc/shells'
}

@test "Homebrew Bash fails with the append step when /etc/shells lacks it" {
	etc_shells="$test_temp_dir/shells"
	printf '%s\n' /bin/bash /opt/homebrew/bin/bash5 > "$etc_shells"
	brew() {
		echo /opt/homebrew
	}

	run check_etc_shells

	assert_success
	assert_output --partial "FAIL   Homebrew Bash is listed in /etc/shells: '/opt/homebrew/bin/bash' is not listed in '$etc_shells'"
	assert_output --partial 'fix: echo "$(brew --prefix)/bin/bash" | sudo tee -a /etc/shells'
}

@test "the login shell passes when it is Homebrew Bash" {
	USER=someone
	brew() {
		echo /opt/homebrew
	}
	dscl() {
		[[ $* == '. -read /Users/someone UserShell' ]] && echo 'UserShell: /opt/homebrew/bin/bash'
	}

	run check_login_shell

	assert_success
	assert_output 'pass   Homebrew Bash is the login shell'
}

@test "the login shell fails with the chsh step when it is another shell" {
	brew() {
		echo /opt/homebrew
	}
	dscl() {
		echo 'UserShell: /bin/zsh'
	}

	run check_login_shell

	assert_success
	assert_output --partial "FAIL   Homebrew Bash is the login shell: it is '/bin/zsh'"
	assert_output --partial 'fix: chsh -s "$(brew --prefix)/bin/bash"'
}

stub_every_check() {
	local check

	for check in $(compgen -A function check_); do
		eval "$check() { report pass $check; }"
	done

	chezmoi() { echo "$chezmoi_source"; }
}

@test "the doctor exits zero and summarises when no check fails" {
	stub_every_check

	run main

	assert_success
	assert_line 'pass   check_mise_installed'
	assert_line 'pass   check_login_shell'
	assert_line --regexp '^[0-9]+ passed, 0 failed, 0 manual, 0 skipped$'
}

@test "the doctor exits non-zero when any check fails" {
	stub_every_check
	check_brewfile() { report fail 'every Brewfile dependency is installed' 'jq is missing' 'brew bundle install'; }

	run main

	assert_failure 1
	assert_output --partial 'FAIL   every Brewfile dependency is installed: jq is missing'
	assert_line --regexp '^[0-9]+ passed, 1 failed, 0 manual, 0 skipped$'
}

@test "a check that stops early fails, and every later check still runs" {
	stub_every_check
	check_brewfile() {
		false
		report pass 'every Brewfile dependency is installed'
	}

	run main

	assert_failure 1
	assert_line 'FAIL   check_brewfile ran to completion: it stopped with status 1'
	refute_output --partial 'pass   every Brewfile dependency is installed'
	assert_line 'pass   check_login_shell'
	assert_line --regexp '^[0-9]+ passed, 1 failed, 0 manual, 0 skipped$'
}

@test "the doctor stops before any check, naming each GNU tool it lacks" {
	stub_every_check

	PATH=/usr/bin:/bin run main

	assert_failure 1
	assert_output --partial "'gawk' is not on PATH"
	assert_output --partial "'gsed' is not on PATH"
	assert_output --partial 'brew bundle install'
	refute_output --partial 'pass   check_'
}

@test "the prompt-raising checks run first with --with-prompts" {
	stub_every_check

	run main --with-prompts

	assert_success
	assert_line --index 0 'pass   check_op_signed_in'
	assert_line --index 1 'pass   check_chezmoi_status'
}

@test "the prompt-raising checks never call op or chezmoi status without --with-prompts" {
	op() { echo 'op was called'; }
	chezmoi() {
		[[ $1 == status ]] && echo 'chezmoi status was called'
		echo "$chezmoi_source"
	}

	for check in $(compgen -A function check_); do
		[[ $check == check_op_signed_in || $check == check_chezmoi_status ]] || eval "$check() { :; }"
	done

	run main

	assert_success
	refute_output --partial 'was called'
	assert_line --index 0 --partial 'skip   the 1Password CLI is signed in'
	assert_line --index 1 --partial 'skip   every target is in sync with the source state'
}

@test "the doctor rejects an unknown option with its usage" {
	run bash "$source_dir/../executable_dotfiles-doctor.sh" --bogus

	assert_failure 2
	assert_output --partial "unknown option '--bogus'"
	assert_output --partial 'Usage:'
}
