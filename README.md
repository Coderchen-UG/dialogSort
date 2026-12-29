# DialogSort

Small macOS menu bar app that remembers the grouping of open/save dialogs per folder.

macOS stores the sort/group setting of file dialogs once per app, not per folder. DialogSort watches
for open/save dialogs in any app via the Accessibility API and switches the "Group by" option
depending on the folder shown:

- `Downloads` → "Hinzugefügt am"
- every other folder → "Art"

## Build & install

```sh
./build.sh
cp -R build/DialogSort.app ~/Applications/
open ~/Applications/DialogSort.app
```

On first launch grant DialogSort access under *System Settings → Privacy & Security → Accessibility*
and restart the app. The app is ad-hoc signed, so the permission has to be granted again after every
rebuild.

## Configuration

Rules are stored in UserDefaults; restart the app after changing them:

```sh
defaults write de.coderchen.DialogSort rules -dict Downloads "Hinzugefügt am" Desktop "Änderungsdatum"
defaults write de.coderchen.DialogSort defaultGroup "Art"
```

Folders are matched by their display name, values are the menu item titles of the dialog's
"Group by" menu in the system language.

## Releases

Pushing a tag `v1.2.3` creates a GitHub release (`.github/workflows/release.yml`). Its text comes from the commits since
the last release (`scripts/release-text.sh`): `feat` as "New", `fix` as "Fixed". No built app is attached.

## License

Copyright © 2026 Coderchen UG (haftungsbeschränkt)

DialogSort is licensed under the [GNU General Public License v3.0](LICENSE).
