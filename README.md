# My dotfiles

> Managed with [chezmoi](https://github.com/twpayne/chezmoi).

## Bootstrap

Run this to bootstrap a new environment:

``` shell
curl --fail --location --silent https://raw.githubusercontent.com/jlucktay/dotfiles/main/bootstrap.sh | bash
```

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

### Settings

#### [Itsycal](https://www.mowglii.com/itsycal/)

```text
E d MMM HH:mm
```
