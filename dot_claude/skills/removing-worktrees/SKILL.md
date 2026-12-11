---
name: removing-worktrees
description: Removing a worktree once its work has merged, with the checks that prove nothing is lost and the call that deletes it. Use when asked to remove or clean up a worktree, and before any ExitWorktree call with action remove.
---

# Removing worktrees after a squash merge

I squash-merge almost everywhere, so a merged worktree branch's commits are never ancestors of the default branch.
`ExitWorktree` with `action: "remove"` always refuses such a worktree on its first call, reporting commits that would be discarded.
That refusal says nothing about whether work would be lost, so don't make a call you expect to be refused, and don't compare files to find out.
A branch fast-forwarded instead of merged through a PR, and a worktree with initialised submodules, each take extra checks and their own removal, given in the sections after these checks.

When I've asked for a worktree to be removed, check these first, running each as a separate plain command because compound commands can be refused inside a worktree:

1. `git status --short` prints nothing.
  In a worktree with [initialised submodules](#submodules), run `git status --short --ignore-submodules=none`, because a submodule's `ignore` setting can hide its changes from the plain form.
2. `git rev-parse HEAD` gives the worktree's final commit.
3. `gh pr list --head <branch> --state merged --json number,headRefOid,mergeCommit` returns a PR whose `headRefOid` equals that commit.
  Add `--repo <owner>/<repo>` if the current directory doesn't identify the repository.

If all three hold, the merged PR contains everything committed in the worktree, so call `ExitWorktree` once with `action: "remove"` and `discard_changes: true`.
My request to remove the worktree plus these checks counts as the confirmation the tool asks for, so don't ask me again.
Afterwards, report the PR number and merge commit.

If any check fails, stop and tell me what doesn't match instead of using `discard_changes`: uncommitted files, commits made after the PR's final commit, or no merged PR and no [fast-forward merge](#fast-forward-merges).
A rebase merge or other project-specific flow also lands here, so check with me rather than working around it.

## Fast-forward merges

A branch fast-forwarded into the default branch has no merged PR, so check 3 returns `[]`. Run checks 4 to 6 in its place:

4. `git fetch origin` exits 0, bringing the remote-tracking branches up to date.
5. `git symbolic-ref --short refs/remotes/origin/HEAD` prints the remote default branch, such as `origin/main`.
  If it fails with `not a symbolic ref`, run `git remote set-head origin --auto` and then this check again.
6. `git merge-base --is-ancestor HEAD <default-branch>`, with the name check 5 printed, exits 0 with no output.
  Exit 1 means the default branch doesn't contain the worktree's final commit.

If checks 1, 2 and 4 to 6 hold, the default branch contains everything committed in the worktree, so call `ExitWorktree` once with `action: "remove"` and `discard_changes: true`.
Its warning that commits would be discarded measures them against the worktree's starting point, not the default branch.
Afterwards, report the default branch and the worktree's final commit.

## Submodules

A worktree has initialised submodules when `git submodule status --recursive` prints a line that doesn't start with `-`.
`git worktree remove` refuses such a worktree (`working trees containing submodules cannot be moved or removed`), and one `--force` overrides that along with any uncommitted work inside the submodules.
Run check 1 in its `--ignore-submodules=none` form, and add checks 7 and 8:

7. Every line `git submodule status --recursive` printed starts with a space or `-`.
  A space means the submodule is checked out at the commit the worktree pins, and `-` that it isn't initialised; `+` marks a different commit and `U` a merge conflict.
8. `git -C <path> log --all --not --remotes --oneline` prints nothing, run once for each path on a line that starts with a space.
  A submodule's branches, tags and stashes live in the worktree's own Git directory, so removing the worktree deletes any that exist nowhere else.

If checks 7 and 8 hold along with either set of merge checks, exit with `action: "keep"`, then from the main checkout run `git worktree remove --force <path>` and `git branch --delete --force <branch>`.
Afterwards, report what that merge path asks for.

## Beyond the worktree's own branch

- `ExitWorktree` only removes the worktree the session is in and created itself. For one left behind by a later switch, or entered with `path`, exit with `action: "keep"` and, once the checks above pass, remove it from the main checkout with `git worktree remove <path>`, or `git worktree remove --force <path>` when it has initialised submodules and checks 7 and 8 pass.
- `ExitWorktree` deletes only the branch it created. Other branches made in the worktree, such as one `gh stack` layer per pull request, stay behind: check each tip against its own merged PR's `headRefOid` as above, then delete them with `git branch --delete --force`.
- `gh stack` keeps its catalog in the shared Git directory. Before deleting a merged stack's branches, run `gh stack unstack --local` with one of them checked out; never without `--local`, which unstacks it on GitHub. A stack adopted with `gh stack init` and linked with `gh stack link` isn't tracked under its GitHub number, so `gh stack unstack --local <number>` reports it as untracked.

This doesn't authorise removing a worktree I haven't asked to remove, or one that's locked or belongs to another session.
