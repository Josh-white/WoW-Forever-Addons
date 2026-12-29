# Build per-add-on zips (fixed timestamps, so the same files give the same sha256) and releases.json
import hashlib, json, os, re, sys, zipfile
root = sys.argv[1]
ADDONS = ["RPChat", "FarmLedger", "Coinwise", "Quickbelt", "TrioTime"]
rel = {"about": "Released add-on versions. Only versions listed here are released; the zip's sha256 must match.", "addons": {}}
for a in ADDONS:
    src = os.path.join(root, a, a)
    toc = open(os.path.join(src, a + ".toc"), encoding="utf-8").read()
    ver = re.search(r"^## Version:\s*(\S+)", toc, re.M).group(1)
    zpath = os.path.join(root, a, a + ".zip")
    files = []
    for d, _, fs in os.walk(src):
        for f in fs:
            if f == "luac.out": continue
            files.append(os.path.join(d, f))
    files.sort()
    with zipfile.ZipFile(zpath, "w", zipfile.ZIP_DEFLATED) as z:
        dirs = set()
        for p in files:
            rp = os.path.relpath(p, os.path.join(root, a)).replace(os.sep, "/")
            parts = rp.split("/")[:-1]
            for i in range(1, len(parts) + 1):
                dn = "/".join(parts[:i]) + "/"
                if dn not in dirs:
                    dirs.add(dn); zi = zipfile.ZipInfo(dn, (2026, 1, 1, 0, 0, 0)); zi.external_attr = 0o40755 << 16; z.writestr(zi, b"")
            zi = zipfile.ZipInfo(rp, (2026, 1, 1, 0, 0, 0)); zi.external_attr = 0o644 << 16; zi.compress_type = zipfile.ZIP_DEFLATED
            z.writestr(zi, open(p, "rb").read())
    sha = hashlib.sha256(open(zpath, "rb").read()).hexdigest()
    rel["addons"][a] = {"version": ver, "zip": f"{a}/{a}.zip", "sha256": sha}
    print(a, ver, sha)
open(os.path.join(root, "releases.json"), "w").write(json.dumps(rel, indent=2) + "\n")
