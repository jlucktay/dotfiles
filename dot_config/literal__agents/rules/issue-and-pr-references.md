# Issue and pull request references

GitHub writes issues and pull requests alike as `#<number>` from one shared sequence, so every reference in terminal output names its kind, letting me tell them apart at a glance.

- Spell each one `issue #12` or `PR #61`, with `Issue #12` at the start of a sentence, in every item of a mixed table or list that has no kind column, and for another repository as `PR tj-farm/monorepo#61`.
- Discuss a commit subject's squash-merge suffix, such as `(#61)`, as `PR #61`.
- When the URL is known, make the whole label the link text: `[issue #12](https://github.com/<owner>/<repo>/issues/12)`, `[PR #61](https://github.com/<owner>/<repo>/pull/61)`.
- Text that GitHub renders (commit messages, issue and PR bodies, comments) keeps GitHub's own `#<number>` syntax, because autolinking and closing keywords such as `Closes #N` only work in that form.
