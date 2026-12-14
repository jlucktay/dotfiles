#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=lib/personal-app-preferences/relaunch.sh
source "${BASH_SOURCE[0]%/*}/relaunch.sh"

readonly domain=com.mowglii.ItsycalApp

# HideIcon only holds while ClockFormat is non-empty.
defaults write "$domain" ClockFormat -string 'E d MMM HH:mm'
defaults write "$domain" HideIcon -bool true
defaults write "$domain" HighlightedDOWs -int 65
defaults write "$domain" MoCalendarNumRows -int 10
defaults write "$domain" ShowWeeks -bool true
defaults write "$domain" UseColoredDots -bool false
defaults write "$domain" WindowPosition -int 1
defaults write "$domain" kShowEventDots -bool false

relaunch_if_running Itsycal "$domain"
