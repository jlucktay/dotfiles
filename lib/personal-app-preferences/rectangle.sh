#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=lib/personal-app-preferences/relaunch.sh
source "${BASH_SOURCE[0]%/*}/relaunch.sh"

readonly domain=com.knollsoft.Rectangle

# Skips the first-launch welcome dialog, which waits for a click and then overwrites the shortcut set and subsequent execution mode.
defaults write "$domain" wasWelcomeDisplayed -bool true
defaults write "$domain" windowSnapping -int 2

defaults write "$domain" maximize -dict keyCode -int 126 modifierFlags -int 1835008
defaults write "$domain" center -dict keyCode -int 125 modifierFlags -int 1835008
# bottomLeft takes topLeft's default keys, so topLeft must be rebound with it.
defaults write "$domain" bottomLeft -dict keyCode -int 123 modifierFlags -int 1310720
defaults write "$domain" topLeft -dict keyCode -int 126 modifierFlags -int 1310720
defaults write "$domain" bottomRight -dict keyCode -int 125 modifierFlags -int 1310720

relaunch_if_running Rectangle "$domain"
