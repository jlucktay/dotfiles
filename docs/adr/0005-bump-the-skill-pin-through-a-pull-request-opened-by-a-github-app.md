# Bump the Skill pin through a pull request opened by a GitHub App

Every **Imported skill** comes from one **Skill pin**, an upstream commit of `mattpocock/skills` on its `main` branch, recorded in `dot_claude/skills/.chezmoiexternal.jsonc.tmpl` with the checksum of that commit's archive. Skills are instructions that agents follow with tool access on every **Machine**, so an upstream change reaches them only through review: a scheduled workflow, `bump-skills.yaml`, runs every Monday at 06:00 Europe/London, moves the **Skill pin** forward to upstream `main` and never backwards, and keeps one rolling pull request whose body carries the upstream diff limited to the **Imported skills**. The pull request is opened by a GitHub App installed on this repository alone, and lands only when the owner squash-merges it, as [ADR 0002](0002-land-changes-through-squash-merged-pull-requests.md) requires; nothing enables auto-merge. When an **Imported skill** no longer exists upstream, the pull request opens as a draft, because the external's `"exact": true` would otherwise empty that skill's directory on the next apply.

## Considered options

- **Track upstream HEAD from the external itself**, with a `refreshPeriod` and no checksum. Rejected because it drops the checksum, lets unreviewed instructions reach agents, lets each **Machine** drift to a different upstream commit, and leaves no record of which one it runs.
- **Open the pull request with the workflow's `GITHUB_TOKEN`.** Rejected because GitHub starts no workflow runs from events that token causes, so the `pre-commit` and `bats` checks the `main` ruleset requires would never report and the pull request could never merge.
- **A fine-grained personal access token.** Rejected because it expires and needs rotating, and its pull requests appear as the owner's own work rather than as automated bumps.
- **A deploy key.** Rejected because the ruleset's only bypass covers every deploy key on the repository, which therefore holds no other.
- **Follow upstream release tags.** Rejected because the **Skill pin** was already past the newest tag when the workflow was introduced, and releases lag `main` by weeks.
