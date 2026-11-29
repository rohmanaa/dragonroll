#!/usr/bin/env python3
"""Generate the preload manifest from paths and blob sizes in the Git index."""

import argparse
import json
import os
import subprocess
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
INC_DIRS = ("assets", "data", "gameplay", "hud", "promosi", "src")
EXT = {
    ".png", ".webp", ".jpg", ".jpeg", ".gif", ".svg", ".mp3", ".ogg",
    ".wav", ".js", ".css", ".woff", ".woff2", ".webm",
    ".glb", ".gltf", ".bin", ".ktx2",
}
SKIP_PARTS = {"old", "doc", "referensi", "node_modules"}
# Media yang disimpan service worker di cache PERMANEN (sw.js MEDIA). Hash = id blob git (12 hex) -> SW hanya
# mengunduh ulang file yang hash-nya berubah, bukan seluruh aset tiap SW naik versi.
MEDIA_EXT = {".png", ".webp", ".jpg", ".jpeg", ".gif", ".svg", ".mp3", ".ogg", ".wav", ".woff", ".woff2", ".glb", ".gltf", ".bin", ".ktx2"}


def git_output(*args, input_bytes=None):
    return subprocess.run(
        ["git", *args],
        cwd=ROOT,
        input=input_bytes,
        check=True,
        stdout=subprocess.PIPE,
    ).stdout


def index_files():
    selected = []
    for record in git_output("ls-files", "--stage", "-z").split(b"\0"):
        if not record:
            continue
        metadata, raw_path = record.split(b"\t", 1)
        _, object_id, stage = metadata.decode("ascii").split()
        if stage != "0":
            continue
        path = os.fsdecode(raw_path).replace(os.sep, "/")
        if path.startswith("public/"):
            path = path[len("public/"):]  # public/ dilayani di akar situs: kunci manifest = URL
        parts = path.split("/")
        if not any(path.startswith(directory + "/") for directory in INC_DIRS):
            continue
        if any(part in SKIP_PARTS for part in parts):
            continue
        if Path(path).suffix.lower() not in EXT:
            continue
        if ".old." in Path(path).name:
            continue  # backup aset lama (*.old.webp): jangan di-preload
        if path in ("assets/preload-manifest.json", "assets/media-hash.json"):
            continue
        selected.append((path, object_id))
    return selected


def blob_sizes(object_ids):
    unique_ids = sorted(set(object_ids))
    if not unique_ids:
        return {}
    output = git_output(
        "cat-file",
        "--batch-check=%(objectname) %(objectsize)",
        input_bytes=("\n".join(unique_ids) + "\n").encode("ascii"),
    )
    return {
        object_id: int(size)
        for object_id, size in (line.decode("ascii").split() for line in output.splitlines())
    }


def add_dist_bundle(dist_dir):
    """Fase 7 (a): tambahkan berkas hasil bundel Vite (dist/bundle/*, nama ber-hash) ke manifest pra-muat.
    Hanya menulis salinan di dist/assets/preload-manifest.json; manifest sumber di public/ tidak disentuh."""
    dist = (ROOT / dist_dir).resolve()
    bundle = dist / "bundle"
    manifest_path = dist / "assets" / "preload-manifest.json"
    if not bundle.is_dir() or not manifest_path.is_file():
        raise SystemExit("dist belum ada: jalankan vite build dulu (" + str(dist) + ")")
    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    added = 0
    for f in sorted(bundle.rglob("*")):
        if f.is_file() and f.suffix.lower() in EXT and ".old." not in f.name:
            manifest[f.relative_to(dist).as_posix()] = f.stat().st_size
            added += 1
    manifest_path.write_text(
        json.dumps(dict(sorted(manifest.items())), separators=(",", ":")),
        encoding="utf-8",
        newline="",
    )
    print("dist:", added, "berkas bundle/ ditambahkan ke", manifest_path.relative_to(ROOT).as_posix())


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--dist", metavar="DIR", help="tambahkan dist/bundle/* ke dist/assets/preload-manifest.json (langkah akhir build)")
    args = parser.parse_args()
    if args.dist:
        add_dist_bundle(args.dist)
        return
    files = index_files()
    sizes = blob_sizes(object_id for _, object_id in files)
    manifest = {path: sizes[object_id] for path, object_id in files}
    output_path = ROOT / "public" / "assets" / "preload-manifest.json"
    output_path.write_text(
        json.dumps(dict(sorted(manifest.items())), separators=(",", ":")),
        encoding="utf-8",
        newline="",
    )
    media = {
        path: object_id[:12]
        for path, object_id in files
        if Path(path).suffix.lower() in MEDIA_EXT
    }
    (ROOT / "public" / "assets" / "media-hash.json").write_text(
        json.dumps(dict(sorted(media.items())), separators=(",", ":")),
        encoding="utf-8",
        newline="",
    )
    print(len(manifest), "file,", round(sum(manifest.values()) / 1048576, 2), "MB;", len(media), "media-hash")


if __name__ == "__main__":
    main()
