---
name: wrap-it-up
description: Close out the session with its work pushed, memories promoted, loose ends recorded and worktrees removed.
disable-model-invocation: true
---

# Wrap it up

Work through the steps in order: the earlier ones can create changes that the later ones push, and removing worktrees comes after everything that might need one.

## 1. Promote memories

Read every memory file of each project this session touched.
Promote a memory into the agent instructions that load for every session it applies to, such as an `AGENTS.md`, a rule or a skill, when it is an enduring guardrail: one that will outlive the work item it came from.
Generalise its scope as far as it stays true, and keep user-specific and machine-specific memories out of any repo that other people share.

Propose each promotion with its destination and wording, and make the ones I approve.
Once a promotion has landed, delete the memory it replaces.

Done when every memory file read is either proposed for promotion or left as a memory.

## 2. Push the work

Get every piece of the session's work off this machine: commit what is uncommitted, and push each commit to a remote branch.

Done when, in every repo and worktree this session touched, `git status --short` prints nothing and `git log HEAD --not --remotes --oneline` prints nothing.
Name anything that has to stay local in the report, with the reason.

## 3. Record loose ends

A loose end is something this session raised and left unresolved, with no ticket or issue tracking it.
Keep them in one memory file per project, `loose-ends.md`, as a table of weight, date first raised and description.

- New: add it with a weight of 1.
- Came up again this session, still unresolved: add 1 to its weight, once per session.
- Resolved or now ticketed: delete it.

Done when every loose end from the session has a row, and every existing row has been checked against the three cases.

## 4. Remove worktrees

Running this skill is my request to remove the worktrees this session created.
Follow the `removing-worktrees` skill for each one.
A worktree that fails its checks stays on disk, and the report says which check failed.

Done when each of those worktrees is either removed or listed in the report with its reason.

## 5. Report

- **Work**: everything requested in the session, with what was achieved for each request and what was not, and links to every ticket, issue and pull request touched.
- **Left on this machine**: unpushed work and remaining worktrees, each with its reason.
- **Loose ends**: the three heaviest, at most 25 words each.
