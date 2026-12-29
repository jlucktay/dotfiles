# dotfiles

A [chezmoi](https://www.chezmoi.io/) source directory. This file guides work inside the repo itself. A file at the source root maps to a target of the same name in `$HOME`, so the root `.chezmoiignore.tmpl` lists this one to keep it from deploying.

## Edit source state, never the target

- Change files here and ship them with the steps in [Applying a change](#applying-a-change). A file edited under `$HOME` is overwritten by the next `chezmoi apply`.
- Agent instructions: the machine-wide ones live in `dot_config/literal__agents/AGENTS.md` and its `rules/` directory, deployed to `~/.config/_agents/`. `~/.claude/CLAUDE.md`, `~/.claude/rules` and, on a machine with `agy` installed, `~/.gemini/config/AGENTS.md` are symlinks to that deployed copy, so an edit through any of them is still a target edit. Other symlinked targets work the same way, except `~/.config/chezmoi/chezmoi.json`, which points into this repo at `chezmoi-config.json`.
- Agent permissions: keep the `permissions` block of `dot_claude/private_settings.json.tmpl` to `defaultMode` alone, and leave agents' git actions to the **git checkpoint** and the **landing guard**. Permission rules match command prefixes, so a global option before the verb, as in `git -C <dir> push`, slips past them, and the work Machine's managed policy sets `allowManagedPermissionRulesOnly: true`, so rendered rules never load there.
- `literal_` stops attribute parsing in a source name (`literal__agents` becomes `_agents`), and `symlink_` makes a symlink whose target is the file's content, rendered first when the name ends in `.tmpl`. `run_` scripts are covered in step 3 of [Applying a change](#applying-a-change).
- `run_once_100.install.sh.tmpl` sets up a new system, so it stays `run_once_`: installing the `Brewfile` packages once, and not again when `Brewfile` changes, is intended.
- `.chezmoiignore` and `.chezmoiremove` match target paths, not source paths. Every ignore file here is a `.chezmoiignore.tmpl`, and a nested one matches paths relative to its own directory's target: `test/` in `bin/.chezmoiignore.tmpl` means `~/bin/test/`.
- `.chezmoiignore` wins over `.chezmoiremove`: a target listed in both is left in place, so a target to remove goes in `.chezmoiremove` alone.

## Machine pivots

Each signal answers a different question; branch on the one that matches what varies.

- Hostname, `{{ if eq (printf "%.4s" .chezmoi.hostname | lower) "ovo-" }}`: which machine, and with it which accounts. The work machine gets the OVO credentials, cloud CLI configuration and mise version pins; every other machine gets the personal ones.
- OS, `.chezmoi.os`: macOS-only targets, excluded on other systems through `.chezmoiignore.tmpl` or a template guard.
- Tool presence, `lookPath "<tool>"`: configuration that only works with a tool installed, such as `op` or `delta`.
- App presence, `stat "/Applications/<App>.app"`: settings for an app the repo doesn't install, such as the personal app preferences in `lib/personal-app-preferences/`. `render-templates` stubs `lookPath` but not `stat`, so keep template logic outside the guard and only the call to a plain script inside it, where CI still lints it.

## Externals

- Each `.chezmoiexternal.jsonc.tmpl` pins its upstream in two variables at the top of the file, `$commit` and `$sha256`, shared by every entry in it. Bump both together, or the apply fails on the checksum.
- Compute a new checksum with `curl --fail --location --silent https://github.com/<owner>/<repo>/archive/<commit>.tar.gz | sha256sum`, the archive URL the template builds from `$commit`.
- The skills external, `dot_claude/skills/.chezmoiexternal.jsonc.tmpl`, holds the **Skill pin**, and the `bump-skills` workflow moves it every Monday through one rolling pull request on the `bump-skills` branch, as [ADR 0005](docs/adr/0005-bump-the-skill-pin-through-a-pull-request-opened-by-a-github-app.md) records. A Skill pin change arrives as that pull request, and `gh workflow run bump-skills.yaml` refreshes it on demand. Change the skill list through a pull request of its own to `main`, since each run rebuilds the `bump-skills` branch from `main`.
- `chezmoi re-add` skips every target that comes from an external. In a directory that mixes both, such as `~/.local/share/ghostty-blackhole/`, `chezmoi managed --include=externals` and `--exclude=externals` show which mechanism owns each target, and only the source-state files can be re-added.

## Applying a change

From a git worktree of this repo, pass `--source=<worktree>` to each `chezmoi` command below; it reads that checkout against the live home directory without touching the real source directory.

1. Check each edited file on its own:
   - Template: run `pre-commit run render-templates --files <file>.tmpl`, which renders it for a work and a personal hostname, with every tool it passes to `lookPath` present and 1Password stubbed, so it raises no unlock. To read the output, render it with `chezmoi execute-template < <file>.tmpl`. Pipe a JSON render through `jq .` to catch comma mistakes around conditional blocks. The `.chezmoiexternal.jsonc.tmpl` files render JSONC, whose comments and trailing commas chezmoi accepts, so check those with `chezmoi managed --include=externals`, which parses them the way apply does.
   - Shell script: run `pre-commit run shellcheck --files <file>`, which applies the settings in `.pre-commit-config.yaml`. The hook reports a `.tmpl` script as Skipped and still exits 0, so render that one with `chezmoi execute-template` and pipe it to `shellcheck -` with the hook's `args`. `lint-bash.sh` lints too, but it also runs `shfmt --write` and `shellharden --replace` on every script it finds, rewriting them in place, so review its changes before committing them.
2. Run `chezmoi diff --recursive --use-builtin-diff --no-pager --color=false <target>…`, naming every target the change touches. `--recursive` shows the changed files inside a directory target: `chezmoi apply` recurses by default, while `chezmoi diff` doesn't and prints nothing for them. A configured `diff.command` such as `delta` writes colour codes and terminal hyperlinks even into redirected output, and the other flags swap it for a plain unified diff. The step is done when the diff shows exactly those targets, each with only the intended change. `chezmoi diff` exits 0 whether or not a target differs, so empty output, not the exit status, shows a target is clean. Naming targets keeps the render to those files. A template that calls `onepasswordRead` raises the 1Password unlock whenever it renders, so a bare `chezmoi diff` raises it on every run; when a named target reads 1Password, say so before running.
3. Run `chezmoi apply <target>…` with the same targets. Scripts are targets too, listed by `chezmoi managed --include=scripts`: a `run_` or `run_once_` script runs only when its target, such as `~/200.eternal_history.sh`, is named. A scoped apply therefore leaves out the every-apply scripts, which read 1Password and rewrite this machine's outputs under `lists/` and `bash_eternal_history/`; naming one runs it, so say so before running.

   Inside a `run_` script, `$CHEZMOI_SOURCE_DIR` names the source being applied and follows `--source`. A nested `chezmoi data` reads the configured source directory and ignores `--source`, so a script that takes `.chezmoi.sourceDir` from it reads from or writes to the main checkout during an apply from a worktree. Read `$CHEZMOI_SOURCE_DIR` first, and fall back to `.chezmoi.sourceDir` from `chezmoi data` only for a script run by hand.

## Landing a change

Agents land changes on `main` only through a squash-merged pull request from a worktree branch, never by a direct push. [ADR 0002](docs/adr/0002-land-changes-through-squash-merged-pull-requests.md) records why, and the ruleset that enforces it.

## Portability

- Committed scripts call each tool from the `coreutils`, `gawk` and `gnu-sed` packages in `Brewfile` by its GNU name, such as `gsed` and `gdate`. Every Machine is a Mac with those packages installed, where a plain name such as `sed` is the macOS build. The `require-gnu-names` pre-commit hook enforces this and holds the exemptions; [ADR 0003](docs/adr/0003-call-gnu-tools-by-their-gnu-names-and-test-on-macos.md) records why.

## Tests

`bin/test/run.sh` runs the bats suite under `bin/test/`, the same command CI runs.

## Agent skills

### Issue tracker

Issues live in the repo's GitHub Issues (`jlucktay/dotfiles`), managed with the `gh` CLI. See `docs/agents/issue-tracker.md`.

### Triage labels

The five canonical triage roles use the default label strings. See `docs/agents/triage-labels.md`.

### Domain docs

Single-context: one `GLOSSARY.md` and `docs/adr/` at the repo root, created lazily. See `docs/agents/domain.md`.
