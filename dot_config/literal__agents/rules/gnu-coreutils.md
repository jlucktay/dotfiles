# GNU coreutils

A macOS BSD tool handed the long-form flags I ask for either errors with `illegal option -- -` or, as `ls --time-style=long-iso` does, prints nothing, which reads as an empty result rather than a mistake, so pick each tool's build from the list below: a GNU name that isn't installed fails just as hard.

- **Call by GNU name**: every coreutils tool, such as `gls`, `gdate`, `gstat` and `gtimeout`, since the whole formula is installed; `gsed`, since BSD `sed` rejects `--in-place` and `--expression` and demands an argument to `-i`; and `gawk`, since `/usr/bin/awk` is BWK awk without `--posix`, `--file` or the GNU extensions.
- **Keep the plain name, which already takes long flags**: `grep` and `find`, which Claude Code shadows with its embedded `ugrep -G` and `bfs`, taking GNU long flags and predicates such as `--ignore-case` and `-maxdepth`; libarchive's `tar`, which takes `--create`, `--extract`, `--file=` and the rest of the GNU spelling; and BSD `xargs`, which takes `--no-run-if-empty`, so check the flag you want rather than assuming either dialect.
- **No GNU build installed**: `gfind`, `gxargs`, `ggrep`, `gtar`, `gmake` and `gdiff` don't exist, because the `findutils`, `grep`, `gnu-tar`, `make` and `diffutils` formulae are absent; use the system tool and read its own flags.

## Portability boundary

- Code committed to a communal repo, one whose code runs on computers or CI runners whose platform its author does not decide, calls tools by their plain names. The dotfiles repo is not communal: its committed scripts call tools by their GNU names.
- Reach for GNU names only on a local Mac where Homebrew's `coreutils`, `gawk` and `gnu-sed` formulae are installed, as the dotfiles `Brewfile` does. Any virtualisation or remote-system-access layer voids this whole rule.
