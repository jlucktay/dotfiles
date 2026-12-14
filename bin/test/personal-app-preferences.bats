# shellcheck disable=SC2016,SC2312
bats_require_minimum_version 1.5.0

load "test_helper/bats-assert/load"
load "test_helper/bats-file/load"
load "test_helper/bats-mock/load"
load "test_helper/bats-support/load"

setup() {
	source_dir="$(cd "$(gdirname "${BATS_TEST_FILENAME:?}")" &> /dev/null && pwd)"
	scripts_dir="$source_dir/../../lib/personal-app-preferences"
	test_temp_dir="$(temp_make)"
	calls="$test_temp_dir/calls"
	gtouch "$calls"
	gmkdir "$test_temp_dir/bin"

	for command in defaults gsleep open pgrep pkill; do
		mock_create > "$test_temp_dir/mock-$command"
		gln --symbolic "$(< "$test_temp_dir/mock-$command")" "$test_temp_dir/bin/$command"
	done

	for command in defaults open pgrep pkill; do
		mock_set_side_effect "$(< "$test_temp_dir/mock-$command")" "echo \"$command \$*\" >> '$calls'"
	done

	PATH="$test_temp_dir/bin:$PATH"
}

teardown() {
	gchmod --recursive u+w "$test_temp_dir"
	temp_del "$test_temp_dir"
}

mock_of() {
	gcat "$test_temp_dir/mock-$1"
}

# Every pgrep check finds the app running until the given number of checks have passed, or forever with no argument.
app_running_for_checks() {
	local mock
	mock=$(mock_of pgrep)

	if (($# == 0)); then
		mock_set_status "$mock" 0

		return
	fi

	mock_set_status "$mock" 1
	local check

	for ((check = 1; check <= $1; check++)); do
		mock_set_status "$mock" 0 "$check"
	done
}

relaunch() {
	run bash -c 'set -euo pipefail; source "$1"; relaunch_if_running "$2" "$3"' _ "$scripts_dir/relaunch.sh" "$@"
}

@test "an app that isn't running is left closed" {
	app_running_for_checks 0

	relaunch Rectangle com.knollsoft.Rectangle

	assert_success
	assert_equal "$(< "$calls")" 'pgrep -x Rectangle'
}

@test "a running app is stopped, then reopened in the background" {
	app_running_for_checks 1

	relaunch Rectangle com.knollsoft.Rectangle

	assert_success
	assert_equal "$(< "$calls")" "$(printf '%s\n' 'pgrep -x Rectangle' 'pkill -x Rectangle' 'pgrep -x Rectangle' 'open --background -b com.knollsoft.Rectangle')"
}

@test "a running app that takes a few checks to stop is reopened only once a check finds it stopped" {
	app_running_for_checks 3

	relaunch Rectangle com.knollsoft.Rectangle

	assert_success
	assert_equal "$(grep --count '^pgrep' "$calls")" 4
	assert_equal "$(gtail --lines=2 "$calls")" "$(printf '%s\n' 'pgrep -x Rectangle' 'open --background -b com.knollsoft.Rectangle')"
}

@test "a running app that never stops fails the relaunch, naming the app, and isn't reopened" {
	app_running_for_checks

	relaunch Rectangle com.knollsoft.Rectangle

	assert_failure
	assert_output --regexp "^_: relaunch_if_running: .*'Rectangle'"
	assert_file_not_contains "$calls" '^open'
}

@test "Hidden Bar's script writes its personal app preferences, then relaunches it" {
	app_running_for_checks 1

	run "$scripts_dir/hidden-bar.sh"

	assert_success
	assert_equal "$(< "$calls")" "$(printf '%s\n' \
		'defaults write com.dwarvesv.minimalbar isAutoHide -bool false' \
		'defaults write com.dwarvesv.minimalbar isShowPreferences -bool false' \
		'defaults write com.dwarvesv.minimalbar numberOfSecondForAutoHide -float 15' \
		'pgrep -x Hidden Bar' \
		'pkill -x Hidden Bar' \
		'pgrep -x Hidden Bar' \
		'open --background -b com.dwarvesv.minimalbar')"
}

@test "Hidden Bar's script stops at the first write that fails, without relaunching it" {
	app_running_for_checks 1
	mock_set_status "$(mock_of defaults)" 1

	run "$scripts_dir/hidden-bar.sh"

	assert_failure
	assert_equal "$(< "$calls")" 'defaults write com.dwarvesv.minimalbar isAutoHide -bool false'
}

@test "Itsycal's script writes its personal app preferences, clock format first, then relaunches it" {
	app_running_for_checks 1

	run "$scripts_dir/itsycal.sh"

	assert_success
	assert_equal "$(< "$calls")" "$(printf '%s\n' \
		'defaults write com.mowglii.ItsycalApp ClockFormat -string E d MMM HH:mm' \
		'defaults write com.mowglii.ItsycalApp HideIcon -bool true' \
		'defaults write com.mowglii.ItsycalApp HighlightedDOWs -int 65' \
		'defaults write com.mowglii.ItsycalApp MoCalendarNumRows -int 10' \
		'defaults write com.mowglii.ItsycalApp ShowWeeks -bool true' \
		'defaults write com.mowglii.ItsycalApp UseColoredDots -bool false' \
		'defaults write com.mowglii.ItsycalApp WindowPosition -int 1' \
		'defaults write com.mowglii.ItsycalApp kShowEventDots -bool false' \
		'pgrep -x Itsycal' \
		'pkill -x Itsycal' \
		'pgrep -x Itsycal' \
		'open --background -b com.mowglii.ItsycalApp')"
}

@test "Itsycal's script stops at the first write that fails, without relaunching it" {
	app_running_for_checks 1
	mock_set_status "$(mock_of defaults)" 1

	run "$scripts_dir/itsycal.sh"

	assert_failure
	assert_equal "$(< "$calls")" 'defaults write com.mowglii.ItsycalApp ClockFormat -string E d MMM HH:mm'
}

@test "Rectangle's script writes its personal app preferences and shortcuts, then relaunches it" {
	app_running_for_checks 1

	run "$scripts_dir/rectangle.sh"

	assert_success
	assert_equal "$(< "$calls")" "$(printf '%s\n' \
		'defaults write com.knollsoft.Rectangle wasWelcomeDisplayed -bool true' \
		'defaults write com.knollsoft.Rectangle windowSnapping -int 2' \
		'defaults write com.knollsoft.Rectangle maximize -dict keyCode -int 126 modifierFlags -int 1835008' \
		'defaults write com.knollsoft.Rectangle center -dict keyCode -int 125 modifierFlags -int 1835008' \
		'defaults write com.knollsoft.Rectangle bottomLeft -dict keyCode -int 123 modifierFlags -int 1310720' \
		'defaults write com.knollsoft.Rectangle topLeft -dict keyCode -int 126 modifierFlags -int 1310720' \
		'defaults write com.knollsoft.Rectangle bottomRight -dict keyCode -int 125 modifierFlags -int 1310720' \
		'pgrep -x Rectangle' \
		'pkill -x Rectangle' \
		'pgrep -x Rectangle' \
		'open --background -b com.knollsoft.Rectangle')"
}

@test "Rectangle's script stops at the first write that fails, without relaunching it" {
	app_running_for_checks 1
	mock_set_status "$(mock_of defaults)" 1

	run "$scripts_dir/rectangle.sh"

	assert_failure
	assert_equal "$(< "$calls")" 'defaults write com.knollsoft.Rectangle wasWelcomeDisplayed -bool true'
}

@test "an app that quits by itself just before it is stopped is left closed" {
	app_running_for_checks 1
	mock_set_status "$(mock_of pkill)" 1

	relaunch Rectangle com.knollsoft.Rectangle

	assert_success
	assert_file_not_contains "$calls" '^open'
}
