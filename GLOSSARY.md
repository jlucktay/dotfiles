# Dotfiles

A chezmoi source directory that configures every **Machine** it is applied to, and keeps a record of what each one has.

## Machines

**Machine**:
One computer this source directory is applied to.
_Avoid_: Host, box, laptop

**Machine key**:
The lowercased hostname that names a **Machine**'s **Machine outputs**.
_Avoid_: Machine name, hostname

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
