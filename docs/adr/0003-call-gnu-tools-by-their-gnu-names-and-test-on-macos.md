# Call GNU tools by their GNU names, and test on macOS

Committed scripts call every tool that Homebrew's `coreutils`, `gawk` and `gnu-sed` formulae provide by its **GNU name**, such as `gsed`, `gawk` and `gdate`, never by its **plain name**. Shell builtins such as `echo` and `printf` are the exception. Every **Machine** is a Mac with the `Brewfile` installed, where a plain name resolves to the macOS build, and the owner prefers the GNU builds in scripts as well as interactively. This source directory is public but not a **Communal repo**, so the machine-wide rule that keeps GNU names out of communal repos doesn't reach it.

A pre-commit hook, `require-gnu-names`, enforces the rule, and both CI jobs run on macOS with the three formulae installed, so tests meet the same mix of macOS and GNU tools a Machine has. Vendored third-party scripts and `bootstrap.sh`, which runs before Homebrew's GNU formulae are installed, are exempt by name.

## Considered options

- **Plain names everywhere**, the original rule. Rejected because a plain name on a Machine is the macOS build, so portability to Linux bought nothing on any computer that applies this repo.
- **GNU names only where a script relies on GNU behaviour.** Rejected because "relies on" takes judgement that no check can make, so the rule would drift.
- **Keep CI on Ubuntu**, with a directory of `g`-prefixed symlinks to the plain GNU tools, or with Homebrew on Linux. Rejected because tests would never meet the macOS builds, and template checks would keep rendering the unsupported Linux branches.

## Consequences

The existing Linux branches in templates stay but are unsupported: nothing tests them, and no change extends them.
