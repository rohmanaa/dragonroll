#!/usr/bin/env python3
"""Perbaiki referensi mati hasil pemindahan folder: untuk CSS url()/HTML src,href yang sasarannya tidak ada,
coba sasaran pengganti yang MEMANG ada (src/assets -> assets, src/tambang/{images,fonts} -> tambang-world/...,
src/data/inventory -> data/inventory, src/images -> assets/images) lalu hitung ulang path relatifnya.
Pemakaian: python3 tools/fix-dead-links.py [--apply]"""
import os, re, sys, posixpath, subprocess
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CANDS = [("src/assets/", "assets/"), ("src/tambang/images/", "tambang-world/images/"), ("src/tambang/fonts/", "tambang-world/fonts/"),
         ("src/data/inventory/", "data/inventory/"), ("src/images/", "assets/images/"), ("src/gameplay/assets/", "gameplay/assets/")]
URL_RE = re.compile(r"""url\(\s*(['"]?)([^'")\s]+)\1\s*\)""", re.I)
HTML_RE = re.compile(r"""(\b(?:src|href|poster)\s*=\s*)(['"])([^'"]*)\2""", re.I)
def tracked():
    return [p for p in subprocess.run(["git", "ls-files"], cwd=ROOT, capture_output=True, text=True).stdout.split("\n") if p]
def exists(p): return os.path.exists(os.path.join(ROOT, p))
def repair(value, rel):
    if not value or value.startswith(("http:", "https:", "data:", "#", "/", "blob:", "//")) or "${" in value: return value
    core = re.split(r"[?#]", value)[0]; tail = value[len(core):]
    target = posixpath.normpath(posixpath.join(posixpath.dirname(rel), core))
    if exists(target): return value
    for old, new in CANDS:
        if target.startswith(old):
            nt = new + target[len(old):]
            if exists(nt):
                r = posixpath.relpath(nt, posixpath.dirname(rel) or ".")
                if value.startswith("./") and not r.startswith("../"): r = "./" + r
                return r + tail
    return value
apply = "--apply" in sys.argv; total = 0
for rel in tracked():
    if rel.startswith(("tools/", "tests/", "supabase/", "docs/", "doc/", "referensi/")) or not rel.endswith((".css", ".html")): continue
    text = open(os.path.join(ROOT, rel), encoding="utf-8").read(); n = [0]
    def fu(m):
        v = repair(m.group(2), rel); n[0] += v != m.group(2); return "url(%s%s%s)" % (m.group(1), v, m.group(1))
    def fh(m):
        v = repair(m.group(3), rel); n[0] += v != m.group(3); return "%s%s%s%s" % (m.group(1), m.group(2), v, m.group(2))
    new = URL_RE.sub(fu, text)
    if rel.endswith(".html"): new = HTML_RE.sub(fh, new)
    if n[0]:
        total += n[0]; print("%3d  %s" % (n[0], rel))
        if apply: open(os.path.join(ROOT, rel), "w", encoding="utf-8", newline="").write(new)
print("total perbaikan:", total, "(diterapkan)" if apply else "(simulasi)")
