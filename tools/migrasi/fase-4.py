#!/usr/bin/env python3
"""Fase 4 migrasi Vite: folder per halaman, JS + CSS khusus halaman -> src/pages/<halaman>/ (lihat PAGES).
Memindah dan menulis ulang rujukan saja; logika tidak diubah.
Literal relatif dihitung ulang dari lokasi baru; literal URL (plain dan regex-escaped) diganti."""
import os, re, subprocess, posixpath
ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..'))
os.chdir(ROOT)

def run(*a): subprocess.run(a, check=True)
def url_of(p): return p[len('public/'):] if p.startswith('public/') else p

tracked = subprocess.check_output(['git', 'ls-files'], text=True).splitlines()
old_urls = {url_of(p): p for p in tracked}                 # URL lama -> jalur berkas lama

# halaman -> berkas (URL lama relatif ke src/); folder baru = src/pages/<halaman>/
PAGES = {
    'floatingsample': ['pages/floatingsample.js', 'styles/pages/floatingsample.css'],
    'friendship': ['pages/friendship-page.js', 'styles/friendship.css'],
    'hadiah-misi': ['pages/hadiah-misi.js', 'styles/mission.css'],
    'inventory': ['pages/inventory.js', 'pages/inventory-ore.js', 'styles/pages/inventory.css'],
    'leaderboard': ['pages/leaderboard.js', 'styles/leaderboard.css'],
    'lobby': ['styles/pages/lobby.css', 'styles/pages/lobby-2.css', 'styles/pages/lobby-legacy.css'],
    'mail': ['pages/mail.js', 'styles/mail.css'],
    'mode': ['pages/mode.js', 'pages/mp-boot-mode.js', 'styles/mode.css'],
    'play': ['pages/play.js', 'pages/gameplay-loading.js', 'styles/pages/gameplay-loading.css'],
    'profile': ['pages/profile.js', 'pages/account.js', 'styles/pages/profile.css', 'styles/pages/profile-legacy.css', 'styles/account-hub.css'],
    'room': ['pages/room.js', 'pages/mp-boot-room.js', 'styles/pages/room.css', 'styles/pages/room-legacy.css'],
    'settings': ['pages/settings.js', 'styles/settings.css'],
    'shop': ['pages/shop-page.js', 'styles/shop.css'],
    'splash': ['pages/splash.js', 'styles/splash.css', 'styles/night-fog.css'],
    'tos': ['styles/pages/tos.css'],
}
DIRS = []
MOVE = {}                                                    # URL lama -> URL baru
for page, files in PAGES.items():
    for f in files:
        u = 'src/' + f
        if u in old_urls: MOVE[u] = 'src/pages/%s/%s' % (page, posixpath.basename(f))
        elif 'src/pages/%s/%s' % (page, posixpath.basename(f)) not in old_urls: raise SystemExit('tidak ditemukan: ' + u)
if not MOVE: print('tidak ada yang perlu dipindah (sudah selesai).'); raise SystemExit
REV = {v: k for k, v in MOVE.items()}
def new_url(u): return MOVE.get(u, u)
def old_url(u): return REV.get(u, u)

# ---- 1. git mv
for u, n in MOVE.items():
    os.makedirs(os.path.dirname(n), exist_ok=True)
    run('git', 'mv', old_urls[u], n)

SKIP_DIRS = ('node_modules/', '.git/', 'release/', 'docs/', 'audit/', 'referensi/', 'tools/migrasi/', 'tools/restructure', 'tools/rename', 'tools/extract-inline')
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

# ---- 2b. url()/@import relatif di CSS (dihitung dari lokasi lama dan baru)
CSSREL = re.compile(r"""(url\(\s*|@import\s+)(['"]?)(\.{1,2}/[^)'"\s]+)\2""")
n_css = 0
for f in code_files(('.css',)):
    u_new = url_of(f); u_old = old_url(u_new)
    d_new, d_old = posixpath.dirname(u_new), posixpath.dirname(u_old)
    s = rd(f)
    def fixc(m):
        lit = m.group(3); q = lit.split('?')[0].split('#')[0]; tail = lit[len(q):]
        t_old = posixpath.normpath(posixpath.join(d_old, q))
        if t_old not in old_urls: return m.group(0)
        t_new = new_url(t_old)
        if u_new == u_old and t_new == t_old: return m.group(0)
        rel = posixpath.relpath(t_new, d_new)
        if not rel.startswith('.'): rel = './' + rel
        return m.group(1) + m.group(2) + rel + tail + m.group(2)
    t = CSSREL.sub(fixc, s)
    if t != s: wr(f, t); n_css += 1
print('berkas CSS dengan url()/@import relatif ditulis ulang:', n_css)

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
# ---- 4. jalur terpisah path.join(ROOT, 'assets', 'js', 'folder', 'berkas.js')
SPLIT = re.compile(r"""(['"])assets\1,\s*\1js\1((?:,\s*\1[A-Za-z0-9_.\-]+\1)+)""")
n_split = 0
for f in code_files(('.js', '.mjs')):
    s = rd(f)
    def fix(m):
        q = m.group(1); parts = re.findall(r"""['"]([^'"]+)['"]""", m.group(2))
        u = 'assets/js/' + '/'.join(parts)
        n = MOVE.get(u) or dict(DIRS).get(u)
        return ', '.join(q + x + q for x in n.split('/')) if n else m.group(0)
    t = SPLIT.sub(fix, s)
    if t != s: wr(f, t); n_split += 1
print('berkas dengan jalur terpisah diganti:', n_split)
print('berkas dipindah:', len(MOVE))
