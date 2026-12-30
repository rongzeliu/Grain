#!/usr/bin/env python3
"""Builds a signed Grain release and lists it for Sparkle. Publishes nothing.

    python3 scripts/make_release.py notes.md

First bump MARKETING_VERSION and CURRENT_PROJECT_VERSION (Sparkle compares the second one) in both configurations.
notes.md holds only what's new; the install steps are added here. This writes:

    build/v<version>/Grain.app, Grain.zip, notes.md (for GitHub)
    site/public/appcast.xml, and the version, size and checksum in site/src/config.ts

Then, in this order, because the list points at the GitHub download:
    1. commit and push main's app changes, without the site's
    2. gh release create v<version> build/v<version>/Grain.zip --title "Grain <version>" --notes-file build/v<version>/notes.md
    3. commit and push the site changes
"""
import hashlib
import plistlib
import re
import subprocess
import sys
from datetime import datetime, timezone
from pathlib import Path
from xml.sax.saxutils import escape

ROOT = Path(__file__).resolve().parent.parent
DERIVED = ROOT / "build/DerivedData"
APPCAST = ROOT / "site/public/appcast.xml"
CONFIG = ROOT / "site/src/config.ts"
KEY_ACCOUNT = "robinliu.Grain"
BUNDLE_ID = "robinliu.Grain"

INSTALL = """
### Update from an earlier version
In 1.2.1 or later, choose **Grain > Check for Updates…**. Versions 1.2 and earlier can't update themselves: quit Grain, replace the old app in **Applications** with this one, then repeat step 2 below. Your goals and jars stay either way.

### Install
Requires macOS 15 or later (Apple silicon or Intel).

1. Download `Grain.zip`, unzip it, and drag `Grain.app` into **Applications**.
2. In Terminal, run:
   ```bash
   xattr -cr /Applications/Grain.app
   ```
   Or open Grain once, then click **Open Anyway** in **System Settings > Privacy & Security**.

SHA-256 of `Grain.zip`: `{sha}`
"""


def run(*command, **options):
    return subprocess.run([str(part) for part in command], check=True, text=True, **options)


def output(*command):
    return run(*command, capture_output=True).stdout.strip()


def build(folder):
    log = folder / "build.log"
    with log.open("w") as sink:
        done = subprocess.run(
            ["xcodebuild", "-project", "Grain.xcodeproj", "-scheme", "Grain", "-configuration", "Release",
             "-destination", "generic/platform=macOS", "-derivedDataPath", str(DERIVED),
             "ARCHS=arm64 x86_64", "ONLY_ACTIVE_ARCH=NO", "CODE_SIGN_IDENTITY=-", "CODE_SIGN_STYLE=Manual",
             "DEVELOPMENT_TEAM=", "CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO", "build"],
            cwd=ROOT, stdout=sink, stderr=subprocess.STDOUT)
    if done.returncode:
        sys.exit(f"The build failed. See {log}")
    app = folder / "Grain.app"
    run("rm", "-rf", app)
    run("ditto", DERIVED / "Build/Products/Release/Grain.app", app)
    return app


def sign(app, folder):
    """Signed again without the hardened runtime: with no Apple team, it would stop Grain from loading Sparkle."""
    entitlements = folder / "entitlements.plist"
    entitlements.write_text((ROOT / "Grain.entitlements").read_text().replace("$(PRODUCT_BUNDLE_IDENTIFIER)", BUNDLE_ID))
    run("codesign", "-f", "-s", "-", "--entitlements", entitlements, app)
    run("codesign", "--verify", "--deep", "--strict", app)
    archs = set(output("lipo", "-archs", app / "Contents/MacOS/Grain").split())
    if archs != {"arm64", "x86_64"}:
        sys.exit(f"Expected a universal app, got {archs}")


def item(version, number, notes, minimum, signature):
    date = datetime.now(timezone.utc).strftime("%a, %d %b %Y %H:%M:%S +0000")
    return f"""    <item>
      <title>Grain {version}</title>
      <pubDate>{date}</pubDate>
      <sparkle:version>{number}</sparkle:version>
      <sparkle:shortVersionString>{version}</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>{minimum}</sparkle:minimumSystemVersion>
      <description sparkle:format="markdown">{escape(notes)}</description>
      <enclosure url="https://github.com/rongzeliu/Grain/releases/download/v{version}/Grain.zip" {signature} type="application/octet-stream" />
    </item>
"""


def appcast(entry):
    """Only the newest version is listed: Sparkle always offers the latest one."""
    return f"""<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>Grain</title>
    <link>https://grain.robinliu.dev/</link>
{entry}  </channel>
</rss>
"""


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    notes = Path(sys.argv[1]).read_text().strip() + "\n"

    project = (ROOT / "Grain.xcodeproj/project.pbxproj").read_text()
    versions = set(re.findall(r"MARKETING_VERSION = ([^;]+);", project))
    numbers = set(re.findall(r"CURRENT_PROJECT_VERSION = ([^;]+);", project))
    if len(versions) != 1 or len(numbers) != 1:
        sys.exit(f"Debug and Release disagree on the version: {versions}, {numbers}")
    version, number = versions.pop(), numbers.pop()
    if APPCAST.exists():
        listed = re.search(r"<sparkle:version>(\d+)<.*?<sparkle:shortVersionString>([^<]+)<", APPCAST.read_text(), re.S)
        if int(number) < int(listed[1]) or (number == listed[1]) != (version == listed[2]):
            sys.exit(f"{version} ({number}) must be newer than the listed {listed[2]} ({listed[1]}). Raise both numbers.")

    folder = ROOT / f"build/v{version}"
    folder.mkdir(parents=True, exist_ok=True)
    app = build(folder)
    sign(app, folder)

    archive = folder / "Grain.zip"
    archive.unlink(missing_ok=True)
    run("ditto", "-c", "-k", "--norsrc", "--keepParent", app, archive)
    info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
    tools = DERIVED / "SourcePackages/artifacts/sparkle/Sparkle/bin"
    if output(tools / "generate_keys", "--account", KEY_ACCOUNT, "-p") != info["SUPublicEDKey"]:
        sys.exit("The Keychain's signing key doesn't match SUPublicEDKey, so installed copies would refuse this update.")
    signature = output(tools / "sign_update", "--account", KEY_ACCOUNT, archive)

    sha = hashlib.sha256(archive.read_bytes()).hexdigest()
    size = round(archive.stat().st_size / 1e6)
    (folder / "notes.md").write_text(notes + INSTALL.format(sha=sha))
    APPCAST.write_text(appcast(item(version, number, notes, info["LSMinimumSystemVersion"], signature)))
    config = CONFIG.read_text()
    for name, value in (("VERSION", version), ("DOWNLOAD_SIZE", rf"{size}\u00a0MB"), ("DOWNLOAD_SHA256", sha)):
        config, count = re.subn(rf'(export const {name} = ")[^"]*"', lambda match: f'{match[1]}{value}"', config)
        if count != 1:
            sys.exit(f"Couldn't find {name} in {CONFIG}")
    CONFIG.write_text(config)
    print(f"Grain {version} ({number}), {size} MB, {sha}\n{folder}")


if __name__ == "__main__":
    main()
