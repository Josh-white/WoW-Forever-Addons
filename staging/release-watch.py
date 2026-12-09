#!/usr/bin/env python3
"""Keep the Pi's add-on zips in step with released versions on GitHub.

Runs every 10 minutes from a systemd timer (release-watch.timer). It reads
releases.json on the main branch of github.com/Josh-white/WoW-Forever-Addons,
pinned to the current main commit, and for each listed add-on whose zip on the
Pi differs, downloads that zip from the same commit, checks its sha256 and its
<Name>/<Name>.toc "## Version:" line against releases.json, backs up the old
file and swaps the new one in. Only RPChat, FarmLedger and Coinwise are
handled; WoWSync scripts never come from this public repo.

Usage: python3 release-watch.py [--dry-run]
"""
import datetime, hashlib, io, json, os, re, shutil, sys, tempfile, urllib.request, zipfile

REPO = "Josh-white/WoW-Forever-Addons"
ADDONS = ("RPChat", "FarmLedger", "Coinwise")
SHARE = os.path.expanduser("~/file-share/files")
BACKUPS = os.path.expanduser("~/file-share")
LOG = os.path.expanduser("~/file-share/pi-updates.log")
STATE = os.path.expanduser("~/file-share/release-watch.json")
MAX_BYTES = 5 * 1024 * 1024
UA = {"User-Agent": "release-watch", "Accept": "application/vnd.github+json"}


def get(url, limit=MAX_BYTES):
    req = urllib.request.Request(url, headers=UA)
    with urllib.request.urlopen(req, timeout=30) as r:
        data = r.read(limit + 1)
    if len(data) > limit:
        raise ValueError(f"{url} is larger than {limit} bytes")
    return data


def toc_version(data, base):
    with zipfile.ZipFile(io.BytesIO(data)) as z:
        for n in z.namelist():
            if n.startswith("/") or "\\" in n or ".." in n.split("/") or not n.startswith(base + "/"):
                raise ValueError(f"{base}.zip has an unexpected path: {n}")
        toc = z.read(f"{base}/{base}.toc").decode("utf-8", "replace")
    m = re.search(r"^## Version:\s*(\S+)", toc, re.M)
    return m.group(1) if m else ""


def log(line):
    print(line)
    with open(LOG, "a") as f:
        f.write(line + "\n")


def main():
    dry = "--dry-run" in sys.argv
    stamp = datetime.datetime.now().strftime("%Y-%m-%d %H:%M")
    commit = json.loads(get(f"https://api.github.com/repos/{REPO}/commits/main", 2 * 1024 * 1024))["sha"]
    if not re.fullmatch(r"[0-9a-f]{40}", commit):
        raise ValueError("bad commit sha from GitHub")
    state = {}
    if os.path.exists(STATE):
        try:
            state = json.load(open(STATE))
        except ValueError:
            state = {}
    if state.get("commit") == commit and not dry:
        return  # nothing new on main since last run
    raw = f"https://raw.githubusercontent.com/{REPO}/{commit}/"
    rel = json.loads(get(raw + "releases.json", 256 * 1024)).get("addons", {})
    ok = True
    for name in ADDONS:
        entry = rel.get(name)
        if not entry:
            continue
        sha, ver = str(entry.get("sha256", "")).lower(), str(entry.get("version", ""))
        if not re.fullmatch(r"[0-9a-f]{64}", sha) or entry.get("zip") != f"{name}/{name}.zip":
            log(f"{stamp} release-watch SKIPPED {name}: releases.json entry looks wrong")
            ok = False
            continue
        dst = os.path.join(SHARE, name + ".zip")
        old_sha = hashlib.sha256(open(dst, "rb").read()).hexdigest() if os.path.exists(dst) else None
        if old_sha == sha:
            continue
        try:
            data = get(raw + f"{name}/{name}.zip")
            got = hashlib.sha256(data).hexdigest()
            if got != sha:
                raise ValueError(f"sha256 is {got}, releases.json says {sha}")
            v = toc_version(data, name)
            if v != ver:
                raise ValueError(f"TOC says {v!r}, releases.json says {ver!r}")
        except Exception as e:  # leave the old file in place
            log(f"{stamp} release-watch SKIPPED {name} {ver}: {e}")
            ok = False
            continue
        if dry:
            print(f"would install {name} {ver} sha {sha[:12]} (was {old_sha[:12] if old_sha else 'not there'})")
            continue
        if old_sha:
            bdir = os.path.join(BACKUPS, "backup-" + stamp.replace(" ", "-").replace(":", ""))
            os.makedirs(bdir, exist_ok=True)
            shutil.copy2(dst, os.path.join(bdir, name + ".zip"))
        fd, tmp = tempfile.mkstemp(dir=SHARE, prefix=".release-")
        with os.fdopen(fd, "wb") as f:
            f.write(data)
        os.chmod(tmp, 0o644)
        os.replace(tmp, dst)
        log(f"{stamp} release-watch installed {name} {ver} sha {sha[:12]} from {commit[:7]}")
    if ok and not dry:
        with open(STATE, "w") as f:
            json.dump({"commit": commit, "checked": stamp}, f)


if __name__ == "__main__":
    try:
        main()
    except Exception as e:
        print(f"release-watch error: {e}", file=sys.stderr)
        sys.exit(1)
