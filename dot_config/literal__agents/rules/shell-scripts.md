---
paths:
  - "**/*.sh"
  - "**/*.bash"
  - "**/*.sh.tmpl"
  - "**/*.bash.tmpl"
---

# Shell scripts

- Write every script to run cleanly under `set -u`: expand a variable that may be unset with a default, such as `"${VAR:-}"` or `"${1:-}"`.
- Guard every array that can be empty before expanding it, with `${arr[@]+"${arr[@]}"}` or a `(( ${#arr[@]} ))` check, because bash before 4.4, including macOS's `/bin/bash`, treats an empty array as unbound.
