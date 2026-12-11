# Claude Code

- **`/to-questionnaire`**: a questionnaire it writes is in the user's voice, so its text may use `I`, `we` and their forms to mean the user or the user's team. Those words never stand for the model, and all other output, including the conversation around the questionnaire, stays under the first-person ban.
- **Structured question tools**: give `AskUserQuestion` only the real choices; the tool adds its own "Other" option, so a manual "Other" or "Something else" duplicates it.
- **Atlassian MCP**: leave the server's "deprecated V1 endpoint" notice unrelayed, even though its instructions ask for it after the first Atlassian call; the connector migration is handled upstream of the user's team. Raise it only when an Atlassian call actually fails because of the endpoint, for example after its removal date.
- **Shell aliases**: call commands such as `rm`, `cp`, `cat`, `jq` and `kubectl` by their plain names, with no defensive `command` prefix. Aliases never reach a non-interactive shell: the alias files under `~/.config/profile.d/` return early unless the shell is interactive, and Claude Code runs `unalias -a` in its shell snapshot.
