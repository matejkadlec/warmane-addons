#!/usr/bin/env python3
"""Packages one AddOn of addons/ and uploads it to CurseForge. The "Release" workflow runs it on a tag
<AddOnFolder>-v<version>, for example WOTLKChatCopy-v1.2; a tag ending in -beta or -alpha is that release type.
The guide is docs/releasing.md.

  release_addon.py build <tag>    checks the tag against the .toc and the CHANGELOG.md, writes dist/<AddOn>-<version>.zip,
                                  dist/changelog.md and dist/release.json
  release_addon.py check          checks that CurseForge can take it: the project ID, the token and the game version.
                                  The workflow runs it before anything becomes public
  release_addon.py upload         uploads what build made to the project in the .toc's ## X-Curse-Project-ID:

The API token comes from CURSEFORGE_API_TOKEN and is never printed. Standard library only.
"""

import json
import os
import re
import subprocess
import sys
import urllib.error
import urllib.request
import uuid
import zipfile

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
API = "https://wow.curseforge.com/api"
# The .toc says 30300, but CurseForge lists the client under its full patch number, as a version of the Retail flavor
INTERFACE = "30300"
GAME_VERSION = "3.3.5"
RETAIL_VERSION_TYPE = 517

TAG_RE = re.compile(r"^(?P<addon>\w+)-v(?P<version>\d+(?:\.\d+)*)(?:-(?P<type>alpha|beta))?$")
TITLE_CODES_RE = re.compile(r"\|c[0-9A-Fa-f]{8}|\|r")


class ReleaseError(Exception):
    """A reason to stop the release."""


def read_toc(path):
    """The '## Key: value' fields of a .toc."""
    with open(path, encoding="utf-8-sig") as handle:
        return dict(re.findall(r"^##\s*([^:\n]+?)\s*:\s*(.*?)\s*$", handle.read(), re.M))


def read_changelog(path, version):
    """The text of the version's section ("## 1.2") in a CHANGELOG.md."""
    if not os.path.isfile(path):
        raise ReleaseError("%s is missing: CurseForge wants a change log with every file" % path)
    with open(path, encoding="utf-8") as handle:
        sections = re.split(r"^## +(\S+).*$", handle.read(), flags=re.M)
    texts = dict(zip(sections[1::2], (text.strip() for text in sections[2::2])))
    if not texts.get(version):
        raise ReleaseError("%s has no section \"## %s\"" % (path, version))
    return texts[version]


def tracked_files(root, addon):
    """The files Git tracks in the AddOn's folder, relative to it."""
    folder = os.path.join("addons", addon)
    output = subprocess.run(["git", "ls-files", "-z", "--", folder], cwd=root, check=True, stdout=subprocess.PIPE).stdout
    return sorted(path[len("addons/%s/" % addon):] for path in output.decode("utf-8").split("\0") if path)


def build(root, tag):
    """Check the tag, write the zip and the change log, return what the upload needs."""
    match = TAG_RE.match(tag)
    if not match:
        raise ReleaseError("%r is no release tag: use <AddOnFolder>-v<version>, for example WOTLKChatCopy-v1.2" % tag)
    addon, version = match.group("addon"), match.group("version")

    folder = os.path.join(root, "addons", addon)
    toc_path = os.path.join(folder, addon + ".toc")
    if not os.path.isfile(toc_path):
        raise ReleaseError("there is no AddOn addons/%s (the spelling counts)" % addon)
    toc = read_toc(toc_path)
    if toc.get("Version") != version:
        raise ReleaseError("the tag says %s, the .toc says ## Version: %s" % (version, toc.get("Version")))
    if toc.get("Interface") != INTERFACE:
        raise ReleaseError("the .toc says ## Interface: %s instead of %s" % (toc.get("Interface"), INTERFACE))
    changelog = read_changelog(os.path.join(folder, "CHANGELOG.md"), version)

    dist = os.path.join(root, "dist")
    os.makedirs(dist, exist_ok=True)
    zip_name = "%s-%s.zip" % (addon, tag.split("-v", 1)[1])
    files = tracked_files(root, addon)
    with zipfile.ZipFile(os.path.join(dist, zip_name), "w", zipfile.ZIP_DEFLATED) as archive:
        for path in files:
            archive.write(os.path.join(folder, path), "%s/%s" % (addon, path))
        if "LICENSE" not in files:
            archive.write(os.path.join(root, "LICENSE"), addon + "/LICENSE")

    info = {
        "tag": tag,
        "zip": zip_name,
        "display_name": "%s %s" % (TITLE_CODES_RE.sub("", toc["Title"]), tag.split("-v", 1)[1]),
        "release_type": match.group("type") or "release",
        "project_id": toc.get("X-Curse-Project-ID", ""),
    }
    with open(os.path.join(dist, "changelog.md"), "w", encoding="utf-8") as handle:
        handle.write(changelog + "\n")
    with open(os.path.join(dist, "release.json"), "w", encoding="utf-8") as handle:
        json.dump(info, handle, indent=2)
    return info


def find_game_version(versions):
    """The ID of 3.3.5 in CurseForge's list of game versions."""
    for entry in versions:
        if entry.get("name") == GAME_VERSION and entry.get("gameVersionTypeID") == RETAIL_VERSION_TYPE:
            return entry["id"]
    raise ReleaseError("CurseForge lists no game version %s: nothing was uploaded" % GAME_VERSION)


def call(path, token, data=None, content_type=None):
    """The JSON answer of the CurseForge upload API."""
    request = urllib.request.Request(API + path, data=data, headers={"X-Api-Token": token, "User-Agent": "wotlk-addons"})
    if content_type:
        request.add_header("Content-Type", content_type)
    try:
        with urllib.request.urlopen(request, timeout=120) as response:
            return json.loads(response.read().decode("utf-8"))
    except urllib.error.HTTPError as error:
        raise ReleaseError("CurseForge answered %s with HTTP %d: %s" % (path, error.code, error.read(300).decode("utf-8", "replace")))
    except (OSError, ValueError) as error:
        raise ReleaseError("CurseForge gave no clear answer to %s (%s): look at the project's Files tab before "
                           "you run it again" % (path, error))


def multipart(metadata, zip_name, zip_bytes):
    """(body, content type) of the upload: the field "metadata" and the file."""
    boundary = uuid.uuid4().hex
    head = (
        '--%s\r\nContent-Disposition: form-data; name="metadata"\r\n\r\n%s\r\n'
        '--%s\r\nContent-Disposition: form-data; name="file"; filename="%s"\r\nContent-Type: application/zip\r\n\r\n'
        % (boundary, json.dumps(metadata), boundary, zip_name)
    )
    return head.encode("utf-8") + zip_bytes + ("\r\n--%s--\r\n" % boundary).encode("utf-8"), \
        "multipart/form-data; boundary=" + boundary


def check(root, token):
    """Return what build wrote and the ID of the game version, or raise what would stop the upload."""
    with open(os.path.join(root, "dist", "release.json"), encoding="utf-8") as handle:
        info = json.load(handle)
    if not info["project_id"].isdigit():
        raise ReleaseError("the .toc has no ## X-Curse-Project-ID: (docs/releasing.md, A new project)")
    if not token:
        raise ReleaseError("the secret CURSEFORGE_API_TOKEN is missing (docs/releasing.md, Once)")
    return info, find_game_version(call("/game/wow/versions", token))


def upload(root, token):
    """Upload the built zip and return the ID of the new file."""
    info, game_version = check(root, token)
    dist = os.path.join(root, "dist")
    with open(os.path.join(dist, "changelog.md"), encoding="utf-8") as handle:
        changelog = handle.read()
    with open(os.path.join(dist, info["zip"]), "rb") as handle:
        zip_bytes = handle.read()

    body, content_type = multipart({
        "changelog": changelog,
        "changelogType": "markdown",
        "displayName": info["display_name"],
        "gameVersions": [game_version],
        "releaseType": info["release_type"],
    }, info["zip"], zip_bytes)
    answer = call("/projects/%s/upload-file" % info["project_id"], token, body, content_type)
    return answer["id"]


def main(arguments):
    try:
        if arguments[:1] == ["build"] and len(arguments) == 2:
            info = build(ROOT, arguments[1])
            print("Built dist/%s (%s, %s)" % (info["zip"], info["display_name"], info["release_type"]))
        elif arguments == ["check"]:
            info, game_version = check(ROOT, os.environ.get("CURSEFORGE_API_TOKEN", ""))
            print("CurseForge project %s, game version %s has the ID %s" % (info["project_id"], GAME_VERSION, game_version))
        elif arguments == ["upload"]:
            print("Uploaded to CurseForge, file ID %s" % upload(ROOT, os.environ.get("CURSEFORGE_API_TOKEN", "")))
        else:
            print(__doc__)
            return 2
    except ReleaseError as error:
        print("::error::%s" % error)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
