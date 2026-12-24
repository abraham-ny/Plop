#!/usr/bin/env python3
"""Builds version.json (update manifest) from release artifacts.
usage: make_manifest.py <version> <repo> <artifact_dir> <changelog_file> <min_supported>"""
import hashlib, json, sys, os, datetime

version, repo, art_dir, changelog_file, min_ver = sys.argv[1:6]
tag = "v" + version
base = f"https://github.com/{repo}/releases/download/{tag}"
platforms = {"windows": "Plop-windows-x64.zip", "linux": "Plop-linux-x64.tar.gz", "android": "Plop-android.apk"}
downloads = {}
for key, fname in platforms.items():
    p = os.path.join(art_dir, fname)
    if os.path.exists(p):
        h = hashlib.sha256(open(p, "rb").read()).hexdigest()
        downloads[key] = {"url": f"{base}/{fname}", "sha256": h, "size_bytes": os.path.getsize(p)}
changelog = [l.strip("-• \n") for l in open(changelog_file, encoding="utf-8") if l.strip()]
manifest = {
    "latest_version": version, "minimum_supported_version": min_ver,
    "release_url": f"https://github.com/{repo}/releases/tag/{tag}",
    "published": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
    "changelog": changelog, "downloads": downloads,
}
json.dump(manifest, open(os.path.join(art_dir, "version.json"), "w"), indent=2)
print(json.dumps(manifest, indent=2))
