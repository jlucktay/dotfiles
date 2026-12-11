# Issue and pull request references

GitHub writes issues and pull requests alike as `#<number>` from one shared sequence, so in terminal output I need each reference to name its kind at a glance.

- In terminal output, spell every reference `issue #12` or `PR #61` (`Issue #12` at the start of a sentence), including each item of a mixed table or list that has no kind column, a commit subject's squash-merge suffix `(#61)`, which is `PR #61`, and another repository's `PR tj-farm/monorepo#61`.
- When the URL is known, make the whole label the link text: `[issue #12](https://github.com/<owner>/<repo>/issues/12)`, `[PR #61](https://github.com/<owner>/<repo>/pull/61)`.
- Text that GitHub renders (commit messages, issue and PR bodies, comments) keeps its bare `#<number>`, because autolinking and closing keywords such as `Closes #N` only work in that form.
