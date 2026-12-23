"""Check a tag before allocating runners. A published release is immutable here."""
import json
import os
from pathlib import Path
from urllib.error import HTTPError
from urllib.request import Request, urlopen
from version import version


def should_build():
    if os.environ.get("PUBLISH") != "true":
        return True
    tag = f"v{version}"
    url = f"{os.environ['GITHUB_API_URL']}/repos/{os.environ['GITHUB_REPOSITORY']}/releases/tags/{tag}"
    req = Request(url, headers={"Authorization": "Bearer " + os.environ["GH_TOKEN"]})
    try:
        with urlopen(req, timeout=25) as response:
            release = json.load(response)
    except HTTPError as err:
        if err.code == 404:
            return True
        raise
    if release['draft']:
        raise SystemExit(f"Draft for {tag} already exists. Check the draft before retrying.")
    names = {a["name"] for a in release["assets"] if a["state"] == "uploaded" and a["size"] > 0}
    required = {f"RustScreenshot-{version}-{suffix}" for suffix in
                ("macOS-arm64.dmg", "Windows-x64-Setup.exe", "Linux-amd64.deb")}
    missing = (required | {"SHA256SUMS.txt"}) - names
    if missing:
        raise SystemExit(f"Existing release {tag} is missing {sorted(missing)}. No assets overwritten.")
    print(f"{tag} already has all three installers and checksums. Skipping duplicate builds.")
    return False


if __name__ == "__main__":
    value = str(should_build()).lower()
    with Path(os.environ["GITHUB_OUTPUT"]).open("a") as out:
        print("build=" + value, file=out)
