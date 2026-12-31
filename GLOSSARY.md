# Dotfiles

A chezmoi source directory that configures every **Machine** it is applied to, and keeps a record of what each one has.

## Machines

**Machine**:
One computer this source directory is applied to.
_Avoid_: Host, box, laptop

**Machine key**:
The lowercased hostname that names a **Machine**'s **Machine outputs**.
_Avoid_: Machine name, hostname

**Personal machine**:
A **Machine** whose private data may be copied to the personal Google Drive, listed by its **Machine key**. A **Machine** that isn't listed counts as a work one.
_Avoid_: Home machine, non-work machine

## Machine outputs

**Machine output**:
A record a **Machine** writes back into the source directory on every apply, filed under its **Machine key**.
_Avoid_: Snapshot, inventory

**Package list**:
A **Machine output** naming what one package manager has installed on that **Machine**.
_Avoid_: Inventory, manifest

**Eternal history**:
A **Machine**'s bash command history, never truncated.
_Avoid_: Bash history, HISTFILE

**History archive**:
The encrypted **Machine output** holding a full copy of one **Machine**'s **Eternal history**.
_Avoid_: Backup

## Seeding

**Coalesce**:
To merge every **History archive**, and the **Machine**'s own **Eternal history**, into one **Eternal history** that keeps only the latest run of each command.
_Avoid_: Merge, combine, restore

**Seed**:
To give a new **Machine** its first **Eternal history** by **coalescing**, once, during bootstrap.
_Avoid_: Restore, import, sync

## Repositories

**Communal repo**:
A repository whose code runs on computers, or CI runners, whose platform its author does not decide.
_Avoid_: Shared repo, public repo

## Tools

**GNU name**:
The `g`-prefixed name under which Homebrew installs a GNU tool beside the macOS tool of the same **plain name**, such as `gsed` beside `sed`.
_Avoid_: g-name, prefixed tool, gnubin name

**Plain name**:
A tool's unprefixed name, which on a **Machine** resolves to the macOS build rather than the GNU one.
_Avoid_: Portable name

## Apps

**App defaults**:
The values an app falls back to, as it was installed, for any setting that holds no stored value.
_Avoid_: Factory settings, stock settings

**Personal app preferences**:
The settings in an app's macOS preference domain that the source directory sets, in place of its **App defaults**, on every **Machine** where that app is installed.
_Avoid_: Managed preferences, settings backup, prefs

## Skills

**Imported skill**:
An agent skill the source directory takes from an upstream repository rather than writing itself.
_Avoid_: Vendored skill, external skill

**Skill pin**:
The one upstream commit that every **Imported skill** is taken from, recorded with the checksum of that commit's archive.
_Avoid_: Skills version, lock

## Agent safeguards

**Agent worktree**:
A worktree an agent creates for one task, on its own branch, under the repository's `.claude/worktrees/`.
_Avoid_: Claude worktree, scratch checkout

**Landing guard**:
The check, scoped to this repository, that refuses any agent action which would put a change on `main` outside a squash-merged pull request.
_Avoid_: The hook, guard-landing

**Git checkpoint**:
The check on every **Machine** that asks the user before an agent's action reaches shared history (a commit anywhere but an **Agent worktree**'s own branch, a push to a default branch, opening or merging a pull request) and refuses force pushes.
_Avoid_: The hook, git guard, commit hook
