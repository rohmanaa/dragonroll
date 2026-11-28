#!/usr/bin/env python3
"""Fase 3a migrasi Vite: assets/css -> src/styles, assets/components -> src/components.
Hanya memindah dan menulis ulang rujukan; isi logika tidak diubah. Bisa dijalankan ulang
(idempoten: jika sumber sudah tidak ada, hanya menulis ulang rujukan yang tersisa)."""
import os, re, subprocess, sys, posixpath
ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..'))
os.chdir(ROOT)
MOVES = [('assets/css', 'src/styles'), ('assets/components', 'src/components')]
CODE_EXT = ('.html', '.js', '.css', '.mjs')
SKIP_DIRS = ('node_modules/', '.git/', 'release/', 'docs/', 'audit/', 'referensi/', 'tools/')

def run(*a): subprocess.run(a, check=True)

def url_of(path):            # jalur berkas -> URL situs (public/ dilayani di akar)
    return path[len('public/'):] if path.startswith('public/') else path

def new_url(u):
    for old, new in MOVES:
        if u == old or u.startswith(old + '/'): return new + u[len(old):]
    return u

def old_url(u):
    for old, new in MOVES:
        if u == new or u.startswith(new + '/'): return old + u[len(new):]
    return u

# 1. pindahkan
os.makedirs('src', exist_ok=True)
for old, new in MOVES:
    if os.path.isdir(old):
        run('git', 'mv', old, new)

# 2. tulis ulang url()/@import relatif di CSS yang dipindah (dalam ruang URL)
REF = re.compile(r'''(url\(\s*['"]?|@import\s+['"])(?!data:|https?:|//|/|#)([^)'"\s]+)''')
moved_css = [os.path.join(d, f) for _, new in MOVES for d, _, fs in os.walk(new) for f in fs if f.endswith('.css')]
n_css = 0
for p in moved_css:
    p = p.replace(os.sep, '/')
    base_new = posixpath.dirname(p)
    base_old = posixpath.dirname(old_url(p))
    s = open(p, encoding='utf-8').read()
    def fix(m):
        ref = m.group(2)
        q = ref.split('?')[0].split('#')[0]; tail = ref[len(q):]
        target_old = posixpath.normpath(posixpath.join(base_old, q))
        target_new = new_url(target_old)
        rel = posixpath.relpath(target_new, base_new)
        if not rel.startswith('.'): rel = rel
        return m.group(1) + rel + tail
    t = REF.sub(fix, s)
    if t != s:
        open(p, 'w', encoding='utf-8', newline='').write(t); n_css += 1
print('css url() ditulis ulang:', n_css)

# 3. tulis ulang rujukan literal di semua kode
files = subprocess.check_output(['git', 'ls-files'], text=True).splitlines()
pat = [(re.compile(re.escape(o) + r'(?=/|[\'"\s)\\`])'), n) for o, n in MOVES]
changed = 0
for f in files:
    if f.startswith(SKIP_DIRS) or not f.endswith(CODE_EXT + ('.json', '.txt')): continue
    if f.endswith(('preload-manifest.json', 'media-hash.json', 'package-lock.json')): continue
    try: s = open(f, encoding='utf-8').read()
    except Exception: continue
    t = s
    for rx, n in pat: t = rx.sub(n, t)
    if t != s:
        open(f, 'w', encoding='utf-8', newline='').write(t); changed += 1
print('berkas dengan rujukan diganti:', changed)

# 4. game-dialog.js memuat CSS lewat jalur relatif terhadap skripnya sendiri
gd = 'assets/js/systems/game-dialog.js'
s = open(gd, encoding='utf-8').read()
t = (s.replace("'../../components/", "'../../../src/components/")
      .replace("'../../css/components/game-dialog.css'", "'../../../src/styles/components/game-dialog.css'")
      .replace("rel.replace(/^(\\.\\.\\/)+/, 'assets/')", "rel.replace(/^(\\.\\.\\/)+/, '')"))
if t != s: open(gd, 'w', encoding='utf-8', newline='').write(t); print('game-dialog.js diperbarui')
