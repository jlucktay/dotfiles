#!/usr/bin/env bash
# shellcheck disable=SC2310

os_name=''
chezmoi_source=''
agent_socket=''
etc_shells=/etc/shells
with_prompts=false
script_name=${BASH_SOURCE[0]##*/}

# Usage: report <pass|fail|manual|skip> <setup point> [detail] [fix]
function report() {
	local verdict=$1 label=$2 detail=${3:-} fix=${4:-}
	local line

	case $verdict in
		pass | manual | skip) ;;
		fail) verdict=FAIL ;;
		*)
			echo >&2 "$script_name: unknown verdict '$verdict'"

			return 1
			;;
	esac

	line=$(printf '%-6s %s' "$verdict" "$label")

	if [[ -n $detail ]]; then
		line+=": ${detail%%$'\n'*}"
	fi

	printf '%s\n' "$line"

	if [[ $detail == *$'\n'* ]]; then
		printf '%s\n' "${detail#*$'\n'}" | gsed 's/^/       /'
	fi

	if [[ -n $fix ]]; then
		printf '       fix: %s\n' "$fix"
	fi
}

# Usage: skip_unless_macos <setup point> || return 0
function skip_unless_macos() {
	if [[ $os_name == Darwin ]]; then
		return 0
	fi

	report skip "$1" 'macOS only'

	return 1
}

function expand_tilde() {
	if [[ $1 == '~'* ]]; then
		printf '%s\n' "$HOME${1#\~}"
	else
		printf '%s\n' "$1"
	fi
}

# Usage: skip_unless_prompts_allowed <setup point> || return 0
function skip_unless_prompts_allowed() {
	if [[ $with_prompts == true ]]; then
		return 0
	fi

	report skip "$1" 'may raise a 1Password prompt; pass --with-prompts to run it'

	return 1
}

function check_op_signed_in() {
	local label='the 1Password CLI is signed in'
	local output

	skip_unless_prompts_allowed "$label" || return 0

	if output=$(op whoami 2>&1); then
		report pass "$label"
	else
		report fail "$label" "$output" "op signin, or turn on the 1Password app's CLI integration"
	fi
}

function check_homebrew() {
	local label='Homebrew is installed and on PATH'

	skip_unless_macos "$label" || return 0

	if command -v brew &> /dev/null; then
		report pass "$label"
	else
		report fail "$label" "'brew' is not on PATH" 'install Homebrew from https://brew.sh, then open a new terminal'
	fi
}

function check_host_name() {
	local label='HostName is pinned'

	skip_unless_macos "$label" || return 0

	if scutil --get HostName &> /dev/null; then
		report pass "$label"
	else
		report fail "$label" 'it is not set, so the machine key can change with the network' 'sudo scutil --set HostName <name>'
	fi
}

function check_mise_installed() {
	local label='mise is installed at ~/bin/mise'

	if [[ -x $HOME/bin/mise ]]; then
		report pass "$label"
	else
		report fail "$label" "'$HOME/bin/mise' is missing or not executable" 'curl --fail --location --silent https://raw.githubusercontent.com/jlucktay/dotfiles/main/bootstrap.sh | bash'
	fi
}

function check_mise_doctor() {
	local label='mise doctor reports no problems'
	local fix="open a new terminal so mise activates, then run 'mise doctor' for the full report"
	local output problems
	local -i status=0

	if ! command -v mise &> /dev/null; then
		report fail "$label" "'mise' is not on PATH" "$fix"

		return 0
	fi

	output=$(mise doctor 2>&1) || status=$?

	if ((status == 0)); then
		report pass "$label"

		return 0
	fi

	problems=$(gawk '/^[0-9]+ problems? found:$/ { found = 1; sub(/:$/, ""); print; next } found && NF { print }' <<< "$output")
	report fail "$label" "${problems:-exited with status $status}" "$fix"
}

function check_mise_tools() {
	local label='every mise tool is installed'
	local missing
	local -i count

	if ! missing=$(mise ls --missing 2>&1); then
		report fail "$label" "'mise ls --missing' failed"$'\n'"$missing" 'mise install'

		return 0
	fi

	if [[ -z $missing ]]; then
		report pass "$label"

		return 0
	fi

	count=$(grep --count '' <<< "$missing")
	report fail "$label" "$count missing"$'\n'"$missing" 'mise install'
}

# Usage: require_chezmoi_source <setup point> || return 0
function require_chezmoi_source() {
	if [[ -n $chezmoi_source ]]; then
		return 0
	fi

	report fail "$1" 'chezmoi has no source directory' 'chezmoi init jlucktay'

	return 1
}

function check_chezmoi_doctor() {
	local label='chezmoi doctor reports no errors'
	local output rows
	local -i count

	if ! command -v chezmoi &> /dev/null; then
		report fail "$label" "'chezmoi' is not on PATH" 'mise install'

		return 0
	fi

	output=$(chezmoi doctor 2>&1) || true
	rows=$(gawk '$1 == "error" || $1 == "failed"' <<< "$output")

	if [[ -z $rows ]]; then
		report pass "$label"

		return 0
	fi

	count=$(grep --count '' <<< "$rows")
	report fail "$label" "$count rows"$'\n'"$rows" "run 'chezmoi doctor' for the full report"
}

function check_chezmoi_source() {
	local label='chezmoi is initialised from jlucktay/dotfiles'
	local origin

	require_chezmoi_source "$label" || return 0

	origin=$(git -C "$chezmoi_source" remote get-url origin 2> /dev/null) || true

	if [[ $origin =~ github\.com[:/]jlucktay/dotfiles(\.git)?$ ]]; then
		report pass "$label"
	elif [[ -z $origin ]]; then
		report fail "$label" "the source directory '$chezmoi_source' has no origin remote" "git -C '$chezmoi_source' remote add origin https://github.com/jlucktay/dotfiles.git"
	else
		report fail "$label" "origin is '$origin'" "git -C '$chezmoi_source' remote set-url origin https://github.com/jlucktay/dotfiles.git"
	fi
}

function check_chezmoi_status() {
	local label='every target is in sync with the source state'
	local output
	local -i count

	skip_unless_prompts_allowed "$label" || return 0

	if ! output=$(chezmoi status 2>&1); then
		report fail "$label" "'chezmoi status' failed"$'\n'"$output" 'chezmoi apply'

		return 0
	fi

	if [[ -z $output ]]; then
		report pass "$label"

		return 0
	fi

	count=$(grep --count '' <<< "$output")
	report fail "$label" "$count targets differ"$'\n'"$output" 'chezmoi apply'
}

function check_brewfile() {
	local label='every Brewfile dependency is installed'
	local brewfile

	skip_unless_macos "$label" || return 0
	require_chezmoi_source "$label" || return 0

	brewfile="$chezmoi_source/Brewfile"

	if brew bundle check --file="$brewfile" &> /dev/null; then
		report pass "$label"
	else
		report fail "$label" "unmet dependencies; 'brew bundle check --verbose --file=$brewfile' lists them" "brew bundle install --file=$brewfile"
	fi
}

function check_chezmoi_scripts() {
	local overall='every run_once_ and run_onchange_ script has run'
	local script kind name label script_state entry_state rendered hash ran
	local -i found=0

	require_chezmoi_source "$overall" || return 0

	if ! script_state=$(chezmoi state get-bucket --bucket=scriptState 2>&1); then
		report fail "$overall" "chezmoi could not read its run_once_ script state"$'\n'"$script_state" "run 'chezmoi doctor'"

		return 0
	fi

	if ! entry_state=$(chezmoi state get-bucket --bucket=entryState 2>&1); then
		report fail "$overall" "chezmoi could not read its run_onchange_ script state"$'\n'"$entry_state" "run 'chezmoi doctor'"

		return 0
	fi

	for script in "$chezmoi_source"/run_once_* "$chezmoi_source"/run_onchange_*; do
		if [[ ! -e $script ]]; then
			continue
		fi

		found+=1
		name=${script##*/}

		case $name in
			run_once_*) kind=run_once_ ;;
			*) kind=run_onchange_ ;;
		esac

		name=${name#"$kind"}
		name=${name#before_}
		name=${name#after_}
		name=${name%.tmpl}
		label="$kind script $name has run"

		# The trailing 'x' keeps the command substitution from stripping trailing newlines, which the hash covers.
		if ! rendered=$(chezmoi cat "$HOME/$name" 2>&1 && printf x); then
			report fail "$label" "chezmoi could not render it"$'\n'"$rendered" "chezmoi cat ~/$name"

			continue
		fi

		rendered=${rendered%x}

		if [[ -z ${rendered//[[:space:]]/} ]]; then
			report skip "$label" 'it renders empty on this machine'

			continue
		fi

		hash=$(printf '%s' "$rendered" | gsha256sum)
		hash=${hash%% *}
		if [[ $kind == run_once_ ]]; then
			ran=$(jq --raw-output --arg hash "$hash" --arg name "$name" 'if has($hash) then "current" elif any(.[]; .name == $name) then "earlier" else "never" end' <<< "$script_state")
		else
			ran=$(jq --raw-output --arg hash "$hash" --arg target "$HOME/$name" 'if .[$target] == null then "never" elif .[$target].contentsSHA256 == $hash then "current" else "earlier" end' <<< "$entry_state")
		fi

		case $ran in
			current) report pass "$label" ;;
			earlier) report fail "$label" 'it changed since it last ran successfully' 'chezmoi apply' ;;
			*) report fail "$label" 'it has never run successfully' 'chezmoi apply' ;;
		esac
	done

	if ((found == 0)); then
		report fail "$overall" "no run_once_ or run_onchange_ scripts in '$chezmoi_source'" 'chezmoi init jlucktay'
	fi
}

function check_macos_defaults() {
	local label='every macOS default the defaults script writes is set'
	local script line command domain key type value expected actual
	local -i found=0

	skip_unless_macos "$label" || return 0

	if ! script=$(chezmoi cat "$HOME/101.macos_defaults.sh" 2>&1); then
		report fail "$label" "chezmoi could not render the defaults script"$'\n'"$script" 'chezmoi cat ~/101.macos_defaults.sh'

		return 0
	fi

	while IFS= read -r line; do
		if [[ ! $line =~ ^defaults\ write\  ]]; then
			continue
		fi

		found+=1
		command=${line%%#*}
		command=${command%"${command##*[![:space:]]}"}
		read -r _ _ domain key type value <<< "$command"
		value=${value//\"/}
		value=${value//\$HOME/$HOME}

		case $type in
			-bool)
				expected=0

				if [[ $value == true ]]; then
					expected=1
				fi
				;;
			-string | -int | -integer | -float) expected=${value%/} ;;
			*)
				report manual "macOS default $domain $key" "check the $type value by hand: $command"

				continue
				;;
		esac

		if ! actual=$(defaults read "$domain" "$key" 2> /dev/null); then
			report fail "macOS default $domain $key" "is not set, expected '$expected'" "$command"

			continue
		fi

		actual=$(expand_tilde "$actual")
		actual=${actual%/}

		if [[ $actual == "$expected" ]]; then
			report pass "macOS default $domain $key"
		else
			report fail "macOS default $domain $key" "reads '$actual', expected '$expected'" "$command"
		fi
	done <<< "$script"

	if ((found == 0)); then
		report fail "$label" "the defaults script writes no defaults" 'chezmoi cat ~/101.macos_defaults.sh'
	fi
}

function check_pre_commit_hook() {
	local label='the pre-commit hook is installed in the source directory'
	local hook

	require_chezmoi_source "$label" || return 0

	hook=$(git -C "$chezmoi_source" rev-parse --git-path hooks/pre-commit 2> /dev/null) || hook=''

	if [[ -n $hook && $hook != /* ]]; then
		hook="$chezmoi_source/$hook"
	fi

	if [[ -n $hook ]] && grep --quiet --fixed-strings 'File generated by pre-commit' "$hook" 2> /dev/null; then
		report pass "$label"
	else
		report fail "$label" "'${hook:-$chezmoi_source/.git/hooks/pre-commit}' is missing or not pre-commit's" "(cd '$chezmoi_source' && pre-commit install)"
	fi
}

function check_git_secrets() {
	local label="the second apply filled in Git's email address and signing key"
	local fix='sign in to the 1Password CLI, then run chezmoi apply'
	local setting
	local -a empty=()

	for setting in user.email user.signingkey; do
		if [[ -z $(git config --global "$setting" 2> /dev/null || true) ]]; then
			empty+=("$setting")
		fi
	done

	case ${#empty[@]} in
		0) report pass "$label" ;;
		1) report fail "$label" "${empty[0]} is empty" "$fix" ;;
		*) report fail "$label" "${empty[0]} and ${empty[1]} are empty" "$fix" ;;
	esac
}

function check_eternal_history() {
	local label="this machine's eternal history is seeded"
	local history=$HOME/.bash_eternal_history
	local -a problems=()

	if [[ ! -s $history ]]; then
		problems+=("'$history' is missing or empty")
	fi

	if [[ ! -e $history.bak ]]; then
		problems+=("'$history.bak' is missing")
	fi

	if ((${#problems[@]} == 0)); then
		report pass "$label"

		return 0
	fi

	# shellcheck disable=SC2016
	report fail "$label" "$(printf '%s\n' "${problems[@]}")" 'git -C "$(chezmoi source-path)" restore --source=HEAD --worktree -- bash_eternal_history/ && "$(chezmoi source-path)/coalesce-eternal-history.sh"'
}

function check_ssh_agent() {
	local label='the 1Password SSH agent is running'

	if [[ -S $agent_socket ]]; then
		report pass "$label"
	else
		report fail "$label" "'$agent_socket' is not a socket" 'in the 1Password app, open Settings → Developer and turn on "Use the SSH agent"'
	fi
}

function check_ssh_agent_approval() {
	report manual '1Password asks approval for each new request' 'in the 1Password app, open Settings → Developer, and in the SSH agent'\''s advanced settings check "Ask approval for each new" is set to "request"'
}

# Usage: ssh_config_value <key> <ssh -G output>
function ssh_config_value() {
	local value

	value=$(gawk -v key="$1" '$1 == key { sub(/^[^ ]+ /, ""); print; exit }' <<< "$2")
	value=${value#\"}
	value=${value%\"}
	expand_tilde "$value"
}

function check_ssh_direct_host() {
	local label='the github.com-dotfiles-direct SSH host resolves through the 1Password agent'
	local config key actual
	local -a problems=()
	local -A wanted=(
		[hostname]=github.com
		[identityagent]=$agent_socket
		[identityfile]=$HOME/.ssh/github.com-dotfiles-direct.pub
	)

	if ! config=$(ssh -G github.com-dotfiles-direct 2>&1); then
		report fail "$label" "'ssh -G' failed"$'\n'"$config" 'chezmoi apply ~/.ssh/config'

		return 0
	fi

	for key in hostname identityagent identityfile; do
		actual=$(ssh_config_value "$key" "$config")

		if [[ $actual != "${wanted[$key]}" ]]; then
			problems+=("$key is '$actual', expected '${wanted[$key]}'")
		fi
	done

	if ((${#problems[@]} == 0)); then
		report pass "$label"
	else
		report fail "$label" "$(printf '%s\n' "${problems[@]}")" 'chezmoi apply ~/.ssh/config'
	fi
}

function check_direct_remote() {
	local label='the direct remote is added'
	local expected='git@github.com-dotfiles-direct:jlucktay/dotfiles.git'
	local url

	require_chezmoi_source "$label" || return 0

	url=$(git -C "$chezmoi_source" remote get-url direct 2> /dev/null) || url=''

	if [[ $url == "$expected" ]]; then
		report pass "$label"
	elif [[ -z $url ]]; then
		# shellcheck disable=SC2016
		report fail "$label" 'the source directory has no direct remote' "git -C \"\$(chezmoi source-path)\" remote add direct $expected"
	else
		# shellcheck disable=SC2016
		report fail "$label" "direct is '$url'" "git -C \"\$(chezmoi source-path)\" remote set-url direct $expected"
	fi
}

function homebrew_bash() {
	local prefix

	prefix=$(brew --prefix 2> /dev/null) || return 0

	if [[ -n $prefix ]]; then
		printf '%s/bin/bash\n' "$prefix"
	fi
}

function check_etc_shells() {
	local label='Homebrew Bash is listed in /etc/shells'
	local bash_path

	skip_unless_macos "$label" || return 0

	bash_path=$(homebrew_bash)

	if [[ -z $bash_path ]]; then
		report fail "$label" "'brew --prefix' failed" 'install Homebrew from https://brew.sh, then open a new terminal'
	elif grep --quiet --fixed-strings --line-regexp "$bash_path" "$etc_shells" 2> /dev/null; then
		report pass "$label"
	else
		# shellcheck disable=SC2016
		report fail "$label" "'$bash_path' is not listed in '$etc_shells'" 'echo "$(brew --prefix)/bin/bash" | sudo tee -a /etc/shells'
	fi
}

function check_login_shell() {
	local label='Homebrew Bash is the login shell'
	local bash_path shell

	skip_unless_macos "$label" || return 0

	bash_path=$(homebrew_bash)
	shell=$(dscl . -read "/Users/${USER:-}" UserShell 2> /dev/null) || shell=''
	shell=${shell#UserShell: }

	if [[ -z $bash_path ]]; then
		report fail "$label" "'brew --prefix' failed" 'install Homebrew from https://brew.sh, then open a new terminal'
	elif [[ $shell == "$bash_path" ]]; then
		report pass "$label"
	else
		# shellcheck disable=SC2016
		report fail "$label" "it is '${shell:-unknown}'" 'chsh -s "$(brew --prefix)/bin/bash"'
	fi
}

function usage() {
	gcat << EOF
Usage: $script_name [--with-prompts]

Checks every setup point that bootstrap.sh, its run_once_ scripts and the README perform, reporting each as pass, FAIL, manual or skip, with the step that fixes each failure. Exits 1 when any check fails.

  --with-prompts  also run the checks that may raise a 1Password prompt (op whoami, chezmoi status), before every other check
  -h, --help      show this help
EOF
}

function main() {
	local arg check tool output counts
	local -i missing=0 status passed=0 failed=0 manual=0 skipped=0 p f m s
	local -a checks=(
		check_op_signed_in
		check_chezmoi_status
		check_homebrew
		check_host_name
		check_mise_installed
		check_mise_doctor
		check_mise_tools
		check_chezmoi_doctor
		check_chezmoi_source
		check_brewfile
		check_chezmoi_scripts
		check_macos_defaults
		check_pre_commit_hook
		check_git_secrets
		check_eternal_history
		check_ssh_agent
		check_ssh_agent_approval
		check_ssh_direct_host
		check_direct_remote
		check_etc_shells
		check_login_shell
	)

	for arg in "$@"; do
		case $arg in
			--with-prompts) with_prompts=true ;;
			-h | --help)
				usage

				return 0
				;;
			*)
				echo >&2 "$script_name: unknown option '$arg'"
				usage >&2

				return 2
				;;
		esac
	done

	if ((BASH_VERSINFO[0] < 4)); then
		echo >&2 "$script_name: Bash $BASH_VERSION is too old; run 'brew bundle install --file=\"\$(chezmoi source-path)/Brewfile\"', then open a new terminal"

		return 1
	fi

	for tool in gawk gcat gsed gsha256sum jq; do
		if ! command -v "$tool" &> /dev/null; then
			echo >&2 "$script_name: '$tool' is not on PATH"
			missing+=1
		fi
	done

	if ((missing > 0)); then
		echo >&2 "$script_name: run 'brew bundle install --file=\"\$(chezmoi source-path)/Brewfile\"', then run $script_name again"

		return 1
	fi

	case ${OSTYPE:-} in
		darwin*) os_name=Darwin ;;
		*) os_name=${OSTYPE:-unknown} ;;
	esac

	chezmoi_source=$(chezmoi source-path 2> /dev/null) || chezmoi_source=''

	if [[ $os_name == Darwin ]]; then
		agent_socket="$HOME/Library/Group Containers/2BUA8C4S2C.com.1password/t/agent.sock"
	else
		agent_socket="$HOME/.1password/agent.sock"
	fi

	# Each check runs in its own errexit subshell, so one that stops early can't end the run.
	local -
	set +e

	for check in "${checks[@]}"; do
		output=$(
			set -e
			"$check"
		)
		status=$?

		if ((status != 0)); then
			output+=${output:+$'\n'}$(report fail "$check ran to completion" "it stopped with status $status" "trace it with 'bash -x ~/bin/$script_name'")
		fi

		if [[ -n $output ]]; then
			printf '%s\n' "$output"
		fi

		counts=$(gawk '/^pass / { p++ } /^FAIL / { f++ } /^manual / { m++ } /^skip / { s++ } END { print p + 0, f + 0, m + 0, s + 0 }' <<< "$output")
		read -r p f m s <<< "$counts"
		passed+=$p
		failed+=$f
		manual+=$m
		skipped+=$s
	done

	printf '\n%d passed, %d failed, %d manual, %d skipped\n' "$passed" "$failed" "$manual" "$skipped"

	if ((failed > 0)); then
		return 1
	fi
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
	set -euo pipefail
	shopt -s inherit_errexit 2> /dev/null || true
	main "$@"
fi
