# Upload newly released add-ons to CurseForge. Run by .github/workflows/curseforge.yml.
# tools/curseforge.json holds each add-on's CurseForge project ID (null = not on CurseForge yet).
# ADDON uploads that one add-on; otherwise everything whose version changed since the commit BEFORE.
import hashlib, json, os, re, subprocess, sys, urllib.error, urllib.request, uuid

API = "https://wow.curseforge.com/api"
FOREVER = 88568  # CurseForge's gameVersionTypeID for WoW Forever
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def read(path, mode="r"):
    with open(os.path.join(ROOT, path), mode, **({} if "b" in mode else {"encoding": "utf-8"})) as f:
        return f.read()


def call(path, token, body=None, ctype=None):
    headers = {"X-Api-Token": token, "User-Agent": "wow-forever-addons-release"}
    if ctype:
        headers["Content-Type"] = ctype
    try:
        with urllib.request.urlopen(urllib.request.Request(API + path, body, headers), timeout=60) as r:
            return json.load(r)
    except urllib.error.HTTPError as e:
        sys.exit(f"CurseForge answered {e.code}: {e.read().decode(errors='replace')[:500]}")


def changed(releases, before):
    old = subprocess.run(["git", "-C", ROOT, "show", f"{before}:releases.json"], capture_output=True, text=True)
    if old.returncode:
        sys.exit("Can't read the previous releases.json. Run the workflow by hand for the add-on you want.")
    old = json.loads(old.stdout)["addons"]
    return [a for a, r in releases.items() if old.get(a, {}).get("version") != r["version"]]


def changelog(addon, version):
    path = f"{addon}/CHANGELOG.md"
    text = read(path) if os.path.exists(os.path.join(ROOT, path)) else ""
    m = re.search(rf"^## {re.escape(version)}[ \t]*\n(.*?)(?=^## |\Z)", text, re.M | re.S)
    if not m or not m.group(1).strip():
        sys.exit(f"{path} has no notes under '## {version}'. CurseForge wants a changelog for every version.")
    return m.group(1).strip()


def game_versions(addon, token):
    toc = read(f"{addon}/{addon}/{addon}.toc")
    wanted = []
    for n in re.search(r"^## Interface:\s*(.+)$", toc, re.M).group(1).split(","):
        n = int(n)
        wanted.append(f"{n // 10000}.{n // 100 % 100}.{n % 100}")
    ids = [v["id"] for v in call("/game/wow/versions", token)
           if v["gameVersionTypeID"] == FOREVER and v["name"] in wanted]
    if len(ids) != len(wanted):
        sys.exit(f"CurseForge doesn't list every one of these Forever versions: {', '.join(wanted)}")
    return ids


def prepare(addon, release, token):
    data = read(release["zip"], "rb")
    if hashlib.sha256(data).hexdigest() != release["sha256"]:
        sys.exit(f"{release['zip']} doesn't match releases.json. Run tools/build-zips.py.")
    meta = {
        "displayName": f"{addon} {release['version']}",
        "changelog": changelog(addon, release["version"]),
        "changelogType": "markdown",
        "gameVersions": game_versions(addon, token),
        "releaseType": "release",
    }
    return meta, data


def upload(addon, release, project, token, meta, data):
    b = uuid.uuid4().hex
    body = (f'--{b}\r\nContent-Disposition: form-data; name="metadata"\r\n\r\n{json.dumps(meta)}\r\n'
            f'--{b}\r\nContent-Disposition: form-data; name="file"; filename="{addon}-{release["version"]}.zip"\r\n'
            f"Content-Type: application/zip\r\n\r\n").encode() + data + f"\r\n--{b}--\r\n".encode()
    r = call(f"/projects/{int(project)}/upload-file", token, body, f"multipart/form-data; boundary={b}")
    print(f"{addon} {release['version']} uploaded, file ID {r['id']}")


def main():
    releases = json.loads(read("releases.json"))["addons"]
    projects = json.loads(read("tools/curseforge.json"))
    one = os.environ.get("ADDON")
    if one and not (one in releases and projects.get(one)):
        sys.exit(f"{one} has no project ID in tools/curseforge.json.")
    todo = [one] if one else [a for a in changed(releases, os.environ.get("BEFORE")) if projects.get(a)]
    if not todo:
        print("Nothing to upload: no add-on with a CurseForge project ID has a new version.")
        return
    token = os.environ.get("CF_API_KEY")
    if not token:
        sys.exit("The repository secret CF_API_KEY is missing.")
    # Check everything first, so a mistake in one add-on doesn't leave the release half uploaded.
    ready = [(a, *prepare(a, releases[a], token)) for a in todo]
    for a, meta, data in ready:
        upload(a, releases[a], projects[a], token, meta, data)


if __name__ == "__main__":
    main()
