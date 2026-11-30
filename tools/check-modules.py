#!/usr/bin/env python3
"""Periksa graf ES module tiap halaman HTML tanpa browser/bundler: berkas yang diimpor harus ada dan
specifier telanjang (mis. 'three') harus tercakup importmap halaman itu. Dipakai karena Vite sudah dibuang.
Pemakaian: python3 tools/check-modules.py   (kode keluar 1 bila ada masalah)"""
import os, re, sys, json, posixpath, subprocess
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
IMP = re.compile(r"""(?:\bimport\s*(?:[\w*{}\s,$]+?\s*from\s*)?|\bexport\s*(?:\*|\{[^}]*\})\s*from\s*|\bimport\s*\(\s*)(['"])([^'"]+)\1""")
def pages():
    out = subprocess.run(["git", "ls-files", "*.html"], cwd=ROOT, capture_output=True, text=True).stdout.split("\n")
    return [p for p in out if p and not p.startswith(("tools/", "referensi/", "src/components/", "docs/", "old/"))]
def read(p):
    try: return open(os.path.join(ROOT, p), encoding="utf-8", errors="ignore").read()
    except Exception: return None
def main():
    problems = []; total = 0
    for page in pages():
        html = read(page)
        if html is None: continue
        mods = re.findall(r"""<script[^>]*type=["']module["'][^>]*\ssrc=["']([^"']+)["']""", html) + \
               re.findall(r"""<script[^>]*\ssrc=["']([^"']+)["'][^>]*type=["']module["']""", html)
        if not mods: continue
        bm = re.search(r"""<base[^>]*href=["']([^"']+)["']""", html)
        base_dir = (posixpath.normpath(posixpath.join(posixpath.dirname(page), bm.group(1))) if bm and bm.group(1) != "/" else ("" if bm else posixpath.dirname(page)))
        base_dir = "" if base_dir == "." else base_dir
        im = re.search(r"""<script[^>]*type=["']importmap["'][^>]*>(.*?)</script>""", html, re.S)
        imports = json.loads(im.group(1)).get("imports", {}) if im else {}
        def bare(spec, importer):
            for k, v in imports.items():
                if spec == k or (k.endswith("/") and spec.startswith(k)):
                    t = v + spec[len(k):] if k.endswith("/") else v
                    return posixpath.normpath(posixpath.join(base_dir, t))
            return None
        seen = set(); stack = [(posixpath.normpath(posixpath.join(base_dir, m.split("?")[0])), page) for m in mods]
        while stack:
            f, by = stack.pop()
            if f in seen: continue
            seen.add(f); total += 1
            src = read(f)
            if src is None: problems.append("%s: modul tidak ada: %s (diimpor oleh %s)" % (page, f, by)); continue
            if not f.endswith((".js", ".mjs")) or f.startswith("src/vendor/"): continue   # vendor: hanya cek keberadaan
            for _, spec in IMP.findall(src):
                if spec.startswith(("./", "../")):
                    stack.append((posixpath.normpath(posixpath.join(posixpath.dirname(f), spec.split("?")[0])), f))
                elif spec.startswith(("http:", "https:", "data:", "/")): continue
                else:
                    t = bare(spec, f)
                    if t is None: problems.append("%s: specifier telanjang '%s' tanpa importmap (di %s)" % (page, spec, f))
                    else: stack.append((t, f))
    for p in sorted(set(problems)): print(p)
    print("modul diperiksa: %d, masalah: %d" % (total, len(set(problems))))
    sys.exit(1 if problems else 0)
main()
