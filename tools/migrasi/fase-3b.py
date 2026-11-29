#!/usr/bin/env python3
"""Fase 3b migrasi Vite: services, stores, shared keluar dari assets/js.
  assets/js/services/*                  -> src/services/*
  assets/js/{player-data,item-catalog,inventory-bridge}.js -> src/stores/
  assets/js/data/*                      -> src/shared/constants/*
Memindah dan menulis ulang rujukan saja; logika tidak diubah.
Dua jenis rujukan ditangani: (1) literal relatif ('./', '../') dihitung ulang dari lokasi
baru file pemuatnya; (2) literal berbasis URL ('assets/js/...') diganti, termasuk bentuk
regex-escaped (assets\\/js\\/x\\.js) yang dipakai tes."""
import os, re, subprocess, posixpath
ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..'))
os.chdir(ROOT)

def run(*a): subprocess.run(a, check=True)
def url_of(p): return p[len('public/'):] if p.startswith('public/') else p

tracked = subprocess.check_output(['git', 'ls-files'], text=True).splitlines()
old_urls = {url_of(p): p for p in tracked}                 # URL lama -> jalur berkas lama

MOVE = {}                                                    # URL lama -> URL baru
for p in tracked:
    u = url_of(p)
    if u.startswith('assets/js/services/'): MOVE[u] = 'src/services/' + u[len('assets/js/services/'):]
    elif u.startswith('assets/js/data/'): MOVE[u] = 'src/shared/constants/' + u[len('assets/js/data/'):]
    elif u in ('assets/js/player-data.js', 'assets/js/item-catalog.js', 'assets/js/inventory-bridge.js'):
        MOVE[u] = 'src/stores/' + posixpath.basename(u)
if not MOVE: print('tidak ada yang perlu dipindah (sudah selesai).'); raise SystemExit
DIRS = [('assets/js/services', 'src/services'), ('assets/js/data', 'src/shared/constants')]
REV = {v: k for k, v in MOVE.items()}
def new_url(u): return MOVE.get(u, u)
def old_url(u): return REV.get(u, u)

# ---- 1. git mv
for u, n in MOVE.items():
    os.makedirs(os.path.dirname(n), exist_ok=True)
    run('git', 'mv', old_urls[u], n)

SKIP_DIRS = ('node_modules/', '.git/', 'release/', 'docs/', 'audit/', 'referensi/', 'tools/')
now = subprocess.check_output(['git', 'ls-files'], text=True).splitlines()
def code_files(exts):
    return [f for f in now if not f.startswith(SKIP_DIRS) and f.endswith(exts)
            and not f.endswith(('preload-manifest.json', 'media-hash.json', 'package-lock.json'))
            and '/vendor/' not in f and f != 'mapping.json']
def rd(f): return open(f, encoding='utf-8', newline='').read()
def wr(f, s): open(f, 'w', encoding='utf-8', newline='').write(s)

# ---- 2. literal relatif di JS (dihitung dari lokasi lama dan baru file pemuat)
LIT = re.compile(r'''(['"`])(\.{1,2}/[^'"`\n\\]*)\1''')
n_rel = 0
for f in code_files(('.js', '.mjs')):
    u_new = url_of(f); u_old = old_url(u_new)
    d_new, d_old = posixpath.dirname(u_new), posixpath.dirname(u_old)
    moved_self = u_new != u_old
    s = rd(f)
    def fix(m):
        lit = m.group(2); q = lit.split('?')[0].split('#')[0]; tail = lit[len(q):]
        if not q or q.endswith('/'): return m.group(0)
        t_old = posixpath.normpath(posixpath.join(d_old, q))
        if t_old not in old_urls: return m.group(0)          # bukan berkas yang dikenal
        t_new = new_url(t_old)
        if not moved_self and t_new == t_old: return m.group(0)
        rel = posixpath.relpath(t_new, d_new)
        if not rel.startswith('.'): rel = './' + rel
        return m.group(1) + rel + tail + m.group(1)
    t = LIT.sub(fix, s)
    if t != s: wr(f, t); n_rel += 1
print('berkas JS dengan literal relatif ditulis ulang:', n_rel)

# ---- 3. literal berbasis URL (plain dan regex-escaped)
def variants(a, b):
    out = [(a, b)]
    ea, eb = a.replace('/', '\\/'), b.replace('/', '\\/')
    out.append((ea, eb)); out.append((ea.replace('.', '\\.'), eb.replace('.', '\\.')))
    return out
subs = []
for a, b in MOVE.items():
    for x, y in variants(a, b): subs.append((re.compile(re.escape(x) + r'(?![A-Za-z0-9_\-])'), y))
for a, b in DIRS:
    for x, y in variants(a, b): subs.append((re.compile(re.escape(x) + r'(?=/|\\/|[\'"\s)`])'), y))
n_abs = 0
for f in code_files(('.html', '.js', '.mjs', '.css', '.json', '.txt')):
    s = rd(f); t = s
    for rx, y in subs: t = rx.sub(lambda m, y=y: y, t)
    if t != s: wr(f, t); n_abs += 1
print('berkas dengan rujukan URL diganti:', n_abs)
print('berkas dipindah:', len(MOVE))
