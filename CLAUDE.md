# dotfiles

A [chezmoi](https://www.chezmoi.io/) source directory. This file guides work inside the repo itself; it is ignored as a target and never deployed.

The machine-wide agent instructions live in `dot_config/literal__agents/AGENTS.md` and its `rules/` directory, deployed to `~/.config/_agents/`. Claude Code reaches them through the `~/.claude/CLAUDE.md` and `~/.claude/rules` symlinks, and Gemini through the matching links under `~/.gemini/`.

## Edit source state, never the target

- Change files here and ship them with the steps in [Applying a change](#applying-a-change). A file edited under `$HOME` is overwritten by the next `chezmoi apply`.
- Several targets are symlinks into other targets, so an edit through `~/.claude/CLAUDE.md` or `~/.claude/rules/` lands in `~/.config/_agents/` and is still a target edit.
- Source names carry attributes: `dot_` becomes a leading `.`, `private_` sets owner-only permissions, `executable_` sets the execute bit, `symlink_` makes a symlink whose target is the file's content, `literal_` stops attribute parsing (`literal__agents` becomes `_agents`), and a `.tmpl` suffix renders the file as a Go template.
- `.chezmoiignore` and `.chezmoiremove` match target paths, not source paths.
- `.chezmoiignore` wins over `.chezmoiremove`: a target listed in both is left in place, so never ignore a target that is meant to be removed. A file at the source root always maps to a target of the same name in `$HOME`, which is why this file is `CLAUDE.md` rather than `AGENTS.md`.

## Machine pivots

Each signal answers a different question; branch on the one that matches what varies.

- Hostname, `{{ if eq (printf "%.4s" .chezmoi.hostname | lower) "ovo-" }}`: which machine, and with it which accounts. The work machine gets the OVO credentials, cloud CLI configuration and mise version pins; every other machine gets the personal ones.
- OS, `.chezmoi.os`: macOS-only targets, excluded on other systems through `.chezmoiignore.tmpl` or a template guard.
- Tool presence, `lookPath "<tool>"`: configuration that only works with a tool installed, such as `op` or `delta`.

## Externals

- Each `.chezmoiexternal.*` entry pins an upstream commit in its URL and the archive's `sha256` in `checksum`. Bump both together, or the apply fails on the checksum.
- Compute a new checksum with `curl --fail --location --silent <url> | sha256sum`.
- `chezmoi re-add` skips every target that comes from an external. In a directory that mixes both, such as `~/.local/share/ghostty-blackhole/`, `chezmoi managed --include=externals` and `--exclude=externals` show which mechanism owns each target, and only the source-state files can be re-added.

## Applying a change

From a git worktree of this repo, pass `--source=<worktree>` to each `chezmoi` command below; it reads that checkout against the live home directory without touching the real source directory.

1. Check each edited file on its own:
   - Template: render it with `chezmoi execute-template < <file>.tmpl`. Pipe a JSON render through `jq .` to catch comma mistakes around conditional blocks. The `.chezmoiexternal.jsonc.tmpl` files render JSONC, whose comments and trailing commas chezmoi accepts, so check those with `chezmoi managed --include=externals`, which parses them the way apply does.
   - Shell script: it must pass the shellcheck settings in `.pre-commit-config.yaml`.
2. Run `chezmoi diff <target>…`, naming every target the change touches. The step is done when the diff shows exactly those targets, each with only the intended change. Naming targets keeps the render to those files. A template that calls `onepasswordRead` raises the 1Password unlock whenever it renders, so a bare `chezmoi diff` raises it on every run; when a named target reads 1Password, say so before running.
3. Run `chezmoi apply <target>…` with the same targets.

## Portability

- Committed scripts must not call `g`-prefixed GNU tools such as `gsed` or `gls`; those exist only on one macOS machine.
