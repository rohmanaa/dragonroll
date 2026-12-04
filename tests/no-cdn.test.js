require("./_boot-compat.js");
/* Tidak boleh ada CDN eksternal untuk font/skrip: semua lokal (offline-ready). Jalankan: node tests/no-cdn.test.js */
const assert = require("assert"), fs = require("fs"), path = require("path");
const root = path.join(__dirname, ".."); let n = 0;
const t = (name, fn) => { fn(); n++; console.log("ok - " + name); };
const htmls = fs.readdirSync(root).filter(f => f.endsWith(".html")).concat(fs.readdirSync(path.join(root, 'pages')).filter(f => f.endsWith(".html")).map(f => 'pages/' + f));
t("halaman tidak memuat Google Fonts (fonts.googleapis/gstatic)", () => {
  htmls.forEach(f => assert.ok(!/fonts\.(googleapis|gstatic)\.com/.test(fs.readFileSync(path.join(root, f), "utf8")), f));
});
const walk = (d, out = []) => { fs.readdirSync(d, { withFileTypes: true }).forEach(e => {
  const f = path.join(d, e.name);
  if (e.isDirectory()) { if (!/^(vendor|components)$/.test(e.name)) walk(f, out); }
  else if (/\.(js|mjs|css)$/.test(e.name) && !/\.min\./.test(e.name)) out.push(f);
}); return out; };
t("kode runtime (.js/.css di src/) tidak memuat Google Fonts", () => {
  walk(path.join(root, "src")).forEach(f => {
    const txt = fs.readFileSync(f, "utf8");
    assert.ok(!/fonts\.(googleapis|gstatic)\.com/.test(txt), path.relative(root, f));
  });
});
t("semua halaman yang memakai font lokal memuat src/styles/fonts.css", () => {
  ["pages/splash.html", "play.html", "pages/lobby.html", "pages/karakter.html"].forEach(f => {
    const html = fs.readFileSync(path.join(root, f), "utf8");
    assert.ok(/src\/core\/page-shell\.js/.test(html) && /PageShell\.renderBase/.test(html), f);
  });
  assert.ok(/src\/styles\/fonts\.css/.test(fs.readFileSync(path.join(root, "src/core/page-shell.js"), "utf8")));
  assert.ok(/src\/styles\/fonts\.css/.test(fs.readFileSync(path.join(root, "pages/gameplay.html"), "utf8")), "gameplay.html");
});
t("fonts.css merujuk file woff2 yang ada", () => {
  const css = fs.readFileSync(path.join(root, "src/styles/fonts.css"), "utf8");
  const files = [...css.matchAll(/url\(\.\.\/\.\.\/assets\/fonts\/([^)]+)\)/g)].map(m => m[1]); assert.ok(files.length >= 8);
  files.forEach(f => assert.ok(fs.existsSync(path.join(root, "assets/fonts", f)), f));
});
t("client multiplayer memakai supabase-js lokal, bukan esm.sh", () => {
  const js = fs.readFileSync(path.join(root, "src/multiplayer/client.js"), "utf8");
  assert.ok(!/esm\.sh/.test(js) && /\.\.\/vendor\/supabase-js-[\d.]+\.mjs/.test(js));
  assert.ok(fs.existsSync(path.join(root, "src/vendor/supabase-js-2.119.0.mjs")));
});
t("kode game (src/**/*.js|css) tidak memuat Google Fonts", () => {
  const walk = d => fs.readdirSync(d, { withFileTypes: true }).flatMap(e => e.isDirectory() ? (e.name === "vendor" ? [] : walk(path.join(d, e.name))) : [path.join(d, e.name)]);
  walk(path.join(root, "src")).filter(f => /\.(js|css)$/.test(f) && !/\.min\.js$/.test(f)).forEach(f => assert.ok(!/fonts\.(googleapis|gstatic)\.com/.test(fs.readFileSync(f, "utf8")), path.relative(root, f)));
});
t("font duel (Inter, Pixelify Sans) tersedia lokal di fonts.css", () => {
  const css = fs.readFileSync(path.join(root, "src/styles/fonts.css"), "utf8");
  ["Inter", "Pixelify Sans"].forEach(f => assert.ok(css.includes("font-family:'" + f + "'"), f));
});
console.log(n + " tes lulus");


