# Coding standards

Judgement calls for reviewing a change to this repo. ShellCheck already runs through `.pre-commit-config.yaml` and CI, so these cover what it can't check.

## Shell scripts

- **Errors go to stderr.** A script reports each error with `echo >&2 "$script_name: …"`, keeping stdout for its output, so a caller capturing it with `$(…)` or a pipe gets only data.
- **Shell options live inside the run-directly guard.** A script whose functions a bats test sources sets `set -euo pipefail` and `shopt -s inherit_errexit` only inside `if [[ ${BASH_SOURCE[0]} == "$0" ]]; then … main "$@"; fi`, so sourcing it leaves the test shell's options alone. `coalesce-eternal-history.sh` is the model.
- **User-facing messages speak the glossary.** Error messages, usage text and README steps use the terms defined in `GLOSSARY.md`, such as machine key, history archive, coalesce and seed, rather than synonyms for them.
