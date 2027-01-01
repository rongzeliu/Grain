#!/usr/bin/env python3
"""Checks that people who already have Grain can get a release. See RELEASING.md for when to run each step.

    python3 scripts/check_release.py before     the new build against the one people have now
    python3 scripts/check_release.py rehearse   serves a real update to a renamed copy of the public version
    python3 scripts/check_release.py after      what is live, the way installed copies see it
    python3 scripts/check_release.py mine       notes one download of Robin's own (updating an installed copy)
    python3 scripts/check_release.py downloads  how many downloads were other people's

Any problem stops the script with exit code 1.
"""
import hashlib
import json
import plistlib
import re
import shutil
import subprocess
import sys
import tempfile
import time
import xml.etree.ElementTree as ET
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
FEED = "https://grain.robinliu.dev/appcast.xml"
SITE = "https://grain.robinliu.dev/"
LATEST = "https://github.com/rongzeliu/Grain/releases/latest/download/Grain.zip"
LOCAL_FEED = ROOT / "site/public/appcast.xml"
TOOLS = ROOT / "build/DerivedData/SourcePackages/artifacts/sparkle/Sparkle/bin"
KEY_ACCOUNT = "robinliu.Grain"
SPARKLE = "{http://www.andymatuschak.org/xml-namespaces/sparkle}"
RELEASES = "https://api.github.com/repos/rongzeliu/Grain/releases"
OWN_DOWNLOADS = ROOT / "scripts/own_downloads.json"
TEST_NAME, TEST_ID, TEST_PORT = "Grain Update Test", "robinliu.Grain.reltest", 4391

failures = []


def check(passed, text):
    print(("ok    " if passed else "FAIL  ") + text)
    if not passed:
        failures.append(text)


def run(*command):
    return subprocess.run([str(part) for part in command], capture_output=True, text=True)


def fetch(url):
    # curl trusts the same certificates as the Mac; some Python installs have none.
    done = subprocess.run(["curl", "-fsSL", "--retry", "2", "--max-time", "90", url], capture_output=True)
    if done.returncode:
        sys.exit(f"FAIL  couldn't download {url}\n{done.stderr.decode().strip()}")
    return done.stdout


def note_own_download(version):
    """GitHub counts our downloads with everyone's, so each of ours is written down and taken off again."""
    log = json.loads(OWN_DOWNLOADS.read_text())
    log["ours"][version] = log["ours"].get(version, 0) + 1
    OWN_DOWNLOADS.write_text(json.dumps(log, indent=2) + "\n")


def download(url, version):
    data = fetch(url)
    note_own_download(version)
    return data


def published(live):
    """The zip people have now. The copy kept from its release does when GitHub's checksum says it's the same file."""
    kept = ROOT / f"build/v{live['version']}/Grain.zip"
    release = json.loads(fetch(f"{RELEASES}/tags/v{live['version']}"))
    digest = next(each["digest"] for each in release["assets"] if each["name"] == "Grain.zip")
    if digest and kept.exists() and digest == "sha256:" + hashlib.sha256(kept.read_bytes()).hexdigest():
        return kept.read_bytes()
    return download(live["url"], live["version"])


def downloads():
    log = json.loads(OWN_DOWNLOADS.read_text())
    print(f"{'version':<9}{'GitHub':>7}{'ours':>6}{'unknown':>9}{'others':>8}")
    others = 0
    for release in json.loads(fetch(f"{RELEASES}?per_page=100")):
        version = release["tag_name"].removeprefix("v")
        total = sum(each["download_count"] for each in release["assets"] if each["name"] == "Grain.zip")
        ours, unknown = log["ours"].get(version, 0), log["before_tracking"].get(version, 0)
        # GitHub's count can lag behind our own log for a while.
        rest = max(0, total - ours - unknown)
        others += rest
        print(f"{version:<9}{total:>7}{ours:>6}{unknown:>9}{rest:>8}")
    print(f"\n{others} by others since tracking began on 2027-01-01. 'unknown' is from before, ours and others' mixed.")


def newest(xml):
    item = max(ET.fromstring(xml).iter("item"), key=lambda each: int(each.findtext(SPARKLE + "version")))
    file = item.find("enclosure")
    return {"number": int(item.findtext(SPARKLE + "version")), "version": item.findtext(SPARKLE + "shortVersionString"),
            "minimum": item.findtext(SPARKLE + "minimumSystemVersion"), "url": file.get("url"),
            "length": int(file.get("length")), "signature": file.get(SPARKLE + "edSignature")}


def unpack(archive, folder):
    subprocess.run(["ditto", "-xk", str(archive), str(folder)], check=True)
    return folder / "Grain.app"


def info(app):
    return plistlib.loads((app / "Contents/Info.plist").read_bytes())


def check_archive(archive, listed):
    check(archive.stat().st_size == listed["length"], "the list has the zip's exact size")
    verified = run(TOOLS / "sign_update", "--account", KEY_ACCOUNT, "--verify", archive, listed["signature"])
    check(verified.returncode == 0, "the zip matches the signature in the list")


def check_app(app, listed):
    details = info(app)
    check((details["CFBundleShortVersionString"], int(details["CFBundleVersion"])) == (listed["version"], listed["number"]),
          f"the app is {listed['version']} ({listed['number']}), as listed")
    check(details["LSMinimumSystemVersion"] == listed["minimum"], f"the list and the app both need macOS {listed['minimum']}")
    check(run("codesign", "--verify", "--deep", "--strict", app).returncode == 0, "the app's own signature is intact")
    check("runtime" not in run("codesign", "-dv", app).stderr, "the hardened runtime is off, so Sparkle can load")
    archs = run("lipo", "-archs", app / "Contents/MacOS/Grain").stdout.split()
    check({"arm64", "x86_64"} <= set(archs), "it runs on Apple silicon and Intel")


def before(folder):
    new = newest(LOCAL_FEED.read_text())
    live = newest(fetch(FEED))
    archive = ROOT / f"build/v{new['version']}/Grain.zip"
    print(f"{live['version']} ({live['number']}) -> {new['version']} ({new['number']})")
    check(new["number"] > live["number"], "the build number went up, so installed copies see it as newer")
    check(new["url"] == f"https://github.com/rongzeliu/Grain/releases/download/v{new['version']}/Grain.zip",
          "the list points at this version's own download")
    check_archive(archive, new)
    (folder / "old.zip").write_bytes(published(live))
    app, old = unpack(archive, folder / "new"), info(unpack(folder / "old.zip", folder / "old"))
    check_app(app, new)
    fresh = info(app)
    check(fresh["CFBundleIdentifier"] == old["CFBundleIdentifier"], "same bundle ID, so goals and jars stay")
    check(fresh["SUPublicEDKey"] == old["SUPublicEDKey"], "same update key as the version people have")
    check(run(TOOLS / "generate_keys", "--account", KEY_ACCOUNT, "-p").stdout.strip() == old["SUPublicEDKey"],
          "the Keychain holds the key that version trusts")
    check(fresh["SUFeedURL"] == old["SUFeedURL"] == FEED, "same update address as the version people have")
    check(fresh["LSMinimumSystemVersion"] == old["LSMinimumSystemVersion"], "nobody's macOS became too old")
    tag = run("git", "ls-remote", "--tags", "origin", f"v{new['version']}")
    check(tag.returncode == 0 and not tag.stdout, "this version was never published before")


def after(folder):
    xml = fetch(f"{FEED}?check={time.time()}")
    check(xml == LOCAL_FEED.read_bytes(), "the live list is the one in the project")
    live = newest(xml)
    archive = folder / "Grain.zip"
    archive.write_bytes(download(live["url"], live["version"]))
    check_archive(archive, live)
    check_app(unpack(archive, folder / "app"), live)
    sha = hashlib.sha256(archive.read_bytes()).hexdigest()
    check(hashlib.sha256(download(LATEST, live["version"])).hexdigest() == sha, "the website's Download button gives the same file")
    page = fetch(SITE).decode()
    scripts = "".join(fetch(SITE + path).decode() for path in re.findall(r'src="/(assets/[^"]+\.js)"', page))
    check(sha in scripts, "the website shows this file's checksum")
    release = json.loads(fetch(f"{RELEASES}/latest"))
    check(release["tag_name"] == f"v{live['version']}" and sha in release["body"], "GitHub's latest release is this one, with its checksum")


def renamed(app, target, scratch):
    """A copy with its own ID and data, which looks for updates on this Mac. Your Grain is never touched."""
    if target.exists():
        shutil.rmtree(target)
    subprocess.run(["ditto", str(app), str(target)], check=True)
    path = target / "Contents/Info.plist"
    details = info(target)
    details.update(CFBundleIdentifier=TEST_ID, CFBundleName=TEST_NAME, SUFeedURL=f"http://127.0.0.1:{TEST_PORT}/appcast.xml",
                   NSAppTransportSecurity={"NSAllowsArbitraryLoads": True})
    path.write_bytes(plistlib.dumps(details))
    entitlements = scratch / "entitlements.plist"
    entitlements.write_text((ROOT / "Grain.entitlements").read_text().replace("$(PRODUCT_BUNDLE_IDENTIFIER)", TEST_ID))
    subprocess.run(["codesign", "-f", "-s", "-", "--entitlements", str(entitlements), str(target)], check=True, capture_output=True)


def rehearse(folder):
    (folder / "new").mkdir()
    new, live = newest(LOCAL_FEED.read_text()), newest(fetch(FEED))
    (folder / "old.zip").write_bytes(published(live))
    installed = Path(f"/Applications/{TEST_NAME}.app")
    renamed(unpack(folder / "old.zip", folder / "old"), installed, folder)
    copy = folder / "new" / f"{TEST_NAME}.app"
    renamed(unpack(ROOT / f"build/v{new['version']}/Grain.zip", folder / "unpacked"), copy, folder)
    served = folder / "served"
    served.mkdir()
    subprocess.run(["ditto", "-c", "-k", "--norsrc", "--keepParent", str(copy), str(served / "Test.zip")], check=True)
    signature = run(TOOLS / "sign_update", "--account", KEY_ACCOUNT, served / "Test.zip").stdout.strip()
    enclosure = f'<enclosure url="http://127.0.0.1:{TEST_PORT}/Test.zip" {signature} type="application/octet-stream" />'
    (served / "appcast.xml").write_text(re.sub(r"<enclosure .*?/>", lambda _: enclosure, LOCAL_FEED.read_text()))
    print(f"{installed} is {live['version']} and will be offered {new['version']}. Open it, then follow RELEASING.md. Ctrl-C to stop.", flush=True)
    server = ThreadingHTTPServer(("127.0.0.1", TEST_PORT), partial(SimpleHTTPRequestHandler, directory=str(served)))
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    if sys.argv[1:] == ["downloads"]:
        sys.exit(downloads())
    if sys.argv[1:] == ["mine"]:
        sys.exit(note_own_download(newest(fetch(FEED))["version"]))
    steps = {"before": before, "rehearse": rehearse, "after": after}
    if len(sys.argv) != 2 or sys.argv[1] not in steps:
        sys.exit(__doc__)
    with tempfile.TemporaryDirectory() as scratch:
        steps[sys.argv[1]](Path(scratch))
    if failures:
        sys.exit(f"\n{len(failures)} problem(s). Don't go on until they're fixed.")
    if sys.argv[1] != "rehearse":
        print("\nAll good.")
