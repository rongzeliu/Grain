# Releasing Grain

Follow every step, in order, for every release. If a step fails, stop and fix it: a bad update reaches people who already rely on Grain, and one that breaks updating can't be repaired from here.

## Never

- **Change the update address** (`https://grain.robinliu.dev/appcast.xml`), the update key (`SUPublicEDKey`) or the bundle ID (`robinliu.Grain`). Installed copies would stop updating or lose sight of their data.
- **Replace a published zip**, reuse a version or build number, or delete an old release. Put the fix in a new version.
- **Deploy the website before the GitHub release is up.** People would be offered a download that isn't there.
- **Skip the rehearsal**, even for a one-line change.

## 1. Prepare

1. Raise `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` in both configurations. The second number is the one Sparkle compares, and it must always go up.
2. If the saved data changed (`GrainState` in `GoalStore.swift`), raise its version and make sure every older save still opens. New fields need a default when missing. Test with a save from each earlier format, never with real data.
3. If the minimum macOS went up, keep the last version for older Macs in `appcast.xml` as a second `<item>`. `make_release.py` writes only the newest, and `check_release.py before` fails as a reminder. Check that item by hand.
4. Write what's new, in plain words, in `build/notes-<version>.md`. People read it in the update window. Leave out install steps.
5. Update the website and README wherever the release changes what they say, including the privacy text.

## 2. Build

```bash
python3 scripts/make_release.py build/notes-<version>.md
python3 scripts/check_release.py before
```

Every line must say `ok`. Also compile the Debug build and run `npm run build` in `site/`.

## 3. Rehearse a real update

```bash
python3 scripts/check_release.py rehearse
```

This installs a renamed copy of the version people have now, "Grain Update Test", with its own data. In it:

1. Add a goal and tick it, so there's something to lose. Note the coins and the jar.
2. Choose **Check for Updates…**. The version and notes are right.
3. Install and relaunch. It opens without a macOS warning, on the new version, with the goal, coins and jar unchanged.
4. Try what's new in this release, then quit and open it once more.

Press Ctrl-C, then move Grain Update Test from Applications to the Trash.

## 4. Publish

Get Robin's go-ahead first. Then, in this order:

1. Commit the app, without `site/`, and push `main`.
2. Publish the zip:
   ```bash
   gh release create v<version> build/v<version>/Grain.zip --target "$(git rev-parse HEAD)" \
     --title "Grain <version>" --notes-file build/v<version>/notes.md --latest
   ```
3. Commit `site/` and push `main`. Vercel deploys it, and installed copies see the update from then on.

If a push fails with HTTP 401 while the login is fine, use `git -c http.postBuffer=157286400 push`.

## 5. Confirm

```bash
python3 scripts/check_release.py after
```

Run it about a minute after the push, and again if the site is still switching over. The release isn't done until every line says `ok`. Then update an installed copy through **Check for Updates…**, and note that download as Robin's own:

```bash
python3 scripts/check_release.py mine
```

`after` and `mine` write our own downloads to `scripts/own_downloads.json`; commit it. To see how many were other people's, run `python3 scripts/check_release.py downloads`.

## If something goes wrong after publishing

- **Stop the spread first:** restore the previous `site/public/appcast.xml` and push. Nobody else is offered the bad version.
- **Then ship a fix with higher numbers**, through every step above. Sparkle never goes back to an older version, so people who already updated only recover through a newer one.

## Who updates can't reach

- Versions 1.2 and earlier have no updater. Those people have to install a newer version by hand, so keep that note in the release notes.
- People who chose not to check automatically get updates only when they choose **Check for Updates…**.
- Grain can't update while it runs from Downloads or the zip. It has to be in Applications.

The update key's private half is in Robin's Keychain (account `robinliu.Grain`), with a backup in their password manager. Without it, no installed copy can be updated. `grain.robinliu.dev` has to stay registered and hosted for the same reason.
