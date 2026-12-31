# My dotfiles

> Managed with [chezmoi](https://github.com/twpayne/chezmoi).

## Bootstrap

1. On macOS, install [Homebrew](https://brew.sh) first, which also installs the Xcode Command Line Tools. The bootstrap script stops and points back there when `brew` is missing.

1. On macOS, pin `HostName`. chezmoi takes the machine key from the hostname, and also uses the hostname to choose between work and personal configuration. While `HostName` is unset, macOS can change the hostname with the network. Use a name without dots, as chezmoi drops everything from the first dot on. When rebuilding a machine, reuse its old name, so it keeps the same machine key. The bootstrap script stops when `HostName` is not set:

    ``` shell
    sudo scutil --set HostName <name>
    ```

1. Run the bootstrap script, which installs mise to `~/bin/mise` and has it provide chezmoi for the first `chezmoi init --apply`:

    ``` shell
    curl --fail --location --silent https://raw.githubusercontent.com/jlucktay/dotfiles/main/bootstrap.sh | bash
    ```

1. Open a new terminal so mise activates, then finish off. Sign in to the 1Password CLI first, with `op signin` or the 1Password app's CLI integration, as chezmoi doesn't prompt for it. The first apply ran before `op` was installed, so secrets such as Git's email address and signing key are only filled in by this second apply, which also retries any `run_once_` script that failed:

    ``` shell
    mise install
    chezmoi apply
    ```

1. Seed this machine's eternal history from every history archive in the source directory. The second apply already archived this machine's new history, so first restore the committed archives: on a machine rebuilt under the same hostname, that brings back the archive of its earlier history, and otherwise it only discards a copy of what `~/.bash_eternal_history` already holds. The script then reads the age private key from 1Password, coalesces each archive with the eternal history already on this machine into `~/.bash_eternal_history`, keeping only the latest run of each command, and keeps the previous file as `~/.bash_eternal_history.bak`. A new terminal then picks up the coalesced history:

    ``` shell
    git -C "$(chezmoi source-path)" restore --source=HEAD --worktree -- bash_eternal_history/
    "$(chezmoi source-path)/coalesce-eternal-history.sh"
    ```

1. Add the `direct` remote, the owner's path for pushing quick fixes and chores straight to `main`. It goes through the `github.com-dotfiles-direct` SSH host, which authenticates with the repository's write deploy key from 1Password, so each push raises a 1Password approval. Everything else, including every agent's change, lands through a squash-merged pull request, as [ADR 0002](docs/adr/0002-land-changes-through-squash-merged-pull-requests.md) records.

    First, in the 1Password app, open Settings → Developer, turn on "Use the SSH agent", and in the SSH agent's advanced settings set "Ask approval for each new" to "request". By default an approval is remembered for the approving application until 1Password locks, so a later command from the same terminal app, an agent's included, could push on it; with "request", nothing is remembered and "Remember key approval" disappears. The setting belongs to each 1Password install, not the account, and covers every key the agent serves, so set it on every machine. Then add the remote:

    ``` shell
    git -C "$(chezmoi source-path)" remote add direct git@github.com-dotfiles-direct:jlucktay/dotfiles.git
    ```

1. Check the machine. The doctor walks every setup point above, plus the [Reminders](#reminders) below, reports each as pass, FAIL, manual or skip, prints the step that fixes each failure, and exits non-zero when any check fails. It changes nothing. `--with-prompts` also checks the 1Password CLI sign-in and that every target is in sync, first, since either may raise a 1Password prompt; leave it off to run without one:

    ``` shell
    dotfiles-doctor.sh --with-prompts
    ```

    A new step in this list comes with a new check in `bin/executable_dotfiles-doctor.sh`.

### Reminders

On macOS, after installing a modern version of Bash (probably with Homebrew) don't forget to (re)set the default shell, so that desktop/UI apps inherit all the things from the Bash profile.

First, append the path of the Homebrew-managed Bash binary to the list of available shells:

```shell
echo "$(brew --prefix)/bin/bash" | sudo tee -a /etc/shells
```

Next, use `chsh` to set it as your new default:

```shell
chsh -s "$(brew --prefix)/bin/bash"
```

Finally, reboot, and rejoice!
