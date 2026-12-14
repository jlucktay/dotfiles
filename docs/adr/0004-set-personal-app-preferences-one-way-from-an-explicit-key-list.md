# Set personal app preferences one way, from an explicit key list

The source directory is the only authority for **Personal app preferences**: applying it writes each listed key into the app's preference domain on a **Machine**, and nothing on a **Machine** writes a preference back into the source directory. Each app's keys are named one by one in the source, and every key left unnamed keeps its **App defaults** value or whatever that **Machine** already stores. A change made in an app's own settings window therefore stays local, and the way to carry it to every **Machine** is to read it with `defaults read <domain> <key>` and add it to the source by hand.

## Considered options

- **Two-way, with a capture step that exports each domain into the source directory on every apply**, as **Package lists** are written back. Rejected because a **Package list** is a record of a **Machine**, while preferences are configuration: capturing them would make whichever **Machine** applied last the authority, and would pull **Machine**-specific keys into the source.
- **A whole-domain snapshot, filtered through a list of known Machine-specific keys.** Rejected because the domains hold values that are meaningless or harmful on another **Machine**: menu-bar item positions, window frames sized to one display, updater state, a security-scoped bookmark, and Itsycal's `SelectedCalendars`, whose EventKit identifiers are local to one **Machine**. Any key a later app version adds would sync unreviewed.
- **Rectangle's own JSON export, placed at `~/Library/Application Support/Rectangle/RectangleConfig.json`.** Rejected because Rectangle asks for confirmation in a modal dialog at its next launch, and deletes the file unread if it is a symlink or writable by every user, so it can't apply unattended.

## Consequences

- `chezmoi diff` never shows drift in **Personal app preferences**, because they are written by scripts rather than kept as managed files.
- A setting changed in an app's own settings window survives until that app's script next runs, which happens only when the script's rendered text changes, and then reverts to the source's value if the key is listed.
- Launch at login is never a listed key, and is set by hand once per **Machine** in each app's settings window: Rectangle's `launchOnLogin` can register its login item but never remove it, Hidden Bar's `isAutoStart` stops registering its login item after v1.13.4, and Itsycal keeps no such key.
- Rectangle's `wasWelcomeDisplayed` is listed although it records the app's own state rather than a personal choice: on a **Machine** where Rectangle has never run, its welcome dialog would otherwise wait for a click and then overwrite `alternateDefaultShortcuts` and `subsequentExecutionMode`.
- Rectangle's `allowAnyShortcut` is not listed although a long-standing install stores `false`: a new install sets it to `true` at first launch whenever `lastVersion` is missing, so a listed value would hold only if `lastVersion` were seeded too, a second piece of app state kept for a setting that only widens which shortcuts the recorder accepts.
