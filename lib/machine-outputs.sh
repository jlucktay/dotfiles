#!/usr/bin/env bash
# shellcheck disable=SC2034

readonly history_age_item='op://Personal/bash-eternal - age-keygen'
readonly onepassword_account='my.1password.com'

# A jq filter over the JSON that 'chezmoi data' prints.
readonly machine_key_filter='.chezmoi.hostname | ascii_downcase'
