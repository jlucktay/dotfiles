#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=lib/personal-app-preferences/relaunch.sh
source "${BASH_SOURCE[0]%/*}/relaunch.sh"

readonly domain=com.dwarvesv.minimalbar

defaults write "$domain" isAutoHide -bool false
defaults write "$domain" isShowPreferences -bool false
defaults write "$domain" numberOfSecondForAutoHide -float 15

relaunch_if_running 'Hidden Bar' "$domain"
