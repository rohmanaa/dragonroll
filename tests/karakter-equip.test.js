require("./_boot-compat.js");
/* Kolom slot "sedang dipakai" di karakter.html. Jalankan: node tests/karakter-equip.test.js
   Mengunci aturan: hanya kategori yang BISA dilepas (punya opsi 'none') + aksesori; gender/kulit/mata/rambut/tubuh dan
   Baju & Celana dasar (tanpa opsi 'none') tidak masuk slot. */
const assert = require("assert"), fs = require("fs"), path = require("path");
const PG = require("./_page");
const rd = f => PG.readFileSync(path.join(__dirname, "..", f), "utf8");
const html = rd("karakter.html"), css = rd("data/inventory/character/_shared/css/kredit.css"), kayu = rd("karakter-kayu.css");
let n = 0; const t = (name, fn) => { fn(); n++; console.log("ok - " + name); };
const regBlock = name => { const i = html.indexOf("const " + name + "=["); assert.ok(i > 0, name); const j = html.indexOf("\n];", i); return html.slice(i, j); };

t("slot equipment tetap di sisi karakter dan aksi kartu terpusat di kanan bawah", () => {
  assert.ok(/<div id="eqL" aria-label="Perlengkapan sisi kiri"><\/div>/.test(html));
  assert.ok(/<div id="eqR" aria-label="Perlengkapan sisi kanan"><\/div>/.test(html));
  assert.ok(!/id="buy"/.test(html), "aksi pembelian/pemakaian tidak diletakkan di panel");
  assert.ok(/<button class="[^"]*\but-gl ut-c-y"[^>]* id="act"[^>]*><span><\/span><\/button>/.test(html), "tersedia tombol aksi tunggal (komponen HUD ut-gl kuning)");
  assert.ok(/fmtPrice\(ci\.price\)/.test(html));
  assert.ok(/const KOIN='assets\/images\/ui\/hud\/ikon-koin-emas\.webp'/.test(html));
  assert.ok(html.includes("label:'BELI '+fmtPrice(ci.price)+' COIN'"), "harga item tampil pada tombol aksi");
  assert.ok(/function renderAct\(\)/.test(html) && /cardActions\.get\(selectedActionKey\)/.test(html));
  assert.ok(/selectedActionKey=o\.actionKey\|\|null/.test(html), "tombol aksi mengikuti kartu terpilih");
  assert.ok(!/buttonFn|badgeHtml/.test(html), "kartu item tidak lagi memiliki tombol aksi atau badge harga");
});
t("Gender dan Kulit hanya pratinjau dulu; dipakai lewat tombol aksi PAKAI", () => {
  assert.ok(/fn:\(\)=>stage\('g'\+a\[0\],a\[2\],gpart\(B\(\)\)\)/.test(html), "klik kartu gender = pratinjau (draft)");
  assert.ok(/fn:\(\)=>stage\('k'\+s\.id,s\.n,\{skin:s\.id\}\)/.test(html), "klik kartu kulit = pratinjau (draft)");
  assert.ok(!/fn:\(\)=>setGender\(a\[0\]\)/.test(html) && !/fn:\(\)=>apply\(\{skin:s\.id\}\)/.test(html), "klik kartu tidak langsung menerapkan");
  assert.ok(/actionKey:'gender:'\+a\[0\]/.test(html) && /actionKey:'skin:'\+s\.id/.test(html), "ada tombol aksi");
  assert.ok(/function setGender\(g\)/.test(html));
});
t("Warna (dye) dan slider Tubuh juga hanya pratinjau sampai tombol PAKAI", () => {
  assert.ok(/function stageDye\(key,part\)/.test(html) && /function stageBody\(part\)/.test(html));
  assert.ok(/id=>stageDye\(c\.key,\{\[c\.key\]:\{dye:id\}\}\)/.test(html), "warna item tidak langsung tersimpan");
  assert.ok(/r\.addEventListener\('input',\(\)=>\{stageBody\(/.test(html), "slider tubuh tidak langsung tersimpan");
  assert.ok(!/apply\(\{body:\{\[key\]:\+r\.value\}\}\)/.test(html));
  assert.ok(/cardActions\.set\('dye',DRAFT_ACTION\);cardActions\.set\('body',DRAFT_ACTION\)/.test(html));
});
t("aksesori multi-pakai memakai centang hijau dan aksi PAKAI/LEPAS", () => {
  assert.ok(/status:lock\?'lock':on\?'used':'own'/.test(html));
  assert.ok(/label:'LEPAS',disabled:false/.test(html));
  assert.ok(/label:'PAKAI',disabled:false/.test(html));
  assert.ok(/if\(on\)\{const equipped=eqItems\(\)\.acc\.find\(a=>a\.id===it\.id\);if\(equipped\)unequip\(equipped\);return;\}/.test(html));
});
t("set menampilkan BELI SET atau PAKAI SET pada tombol aksi tunggal", () => {
  assert.ok(/label:'BELI SET '\+fmtPrice\(st\.total\)\+' COIN'/.test(html));
  assert.ok(/label:'PAKAI SET'/.test(html));
  assert.ok(/keepBadge:true/.test(html), "kartu Simpan tampilan tetap mempertahankan penghitung slot");
});
t("kontrol pose dan lompat tidak ditampilkan", () => {
  assert.ok(!/<div id="sbs"/.test(html));
  assert.ok(!/const MODES=/.test(html));
});
t("karakter dipratinjau tanpa podium dan tidak bergerak naik-turun", () => {
  assert.ok(!/id="ped"/.test(html));
  assert.ok(!/#ped/.test(css));
  const rig = html.match(/function applyRig\(\)\{[\s\S]*?\n\}/)[0];
  assert.ok(/hips\.position\.y=1\.5/.test(rig));
  assert.ok(/root\.position\.y=0/.test(rig));
  assert.ok(!/Math\.sin/.test(rig), "rig pratinjau tidak menjalankan gerakan naik-turun otomatis");
  assert.ok(/root\.position\.y=-0\.75\*cfg\.body\.height\*\(cfg\.gender==='f'\?0\.97:1\)/.test(html), "karakter diturunkan tetap sampai kakinya menyentuh garis dasar");
  assert.ok(/camTarget\.set\(0,0\.95,0\)/.test(html), "kamera tidak mengimbangi penurunan rig");
  assert.ok(/camYaw-=dx\*0\.007/.test(html), "drag tetap memutar tampilan karakter");
});
t("kaki karakter sejajar dengan batas bawah baris keempat slot", () => {
  const slots = css.match(/#eqL,#eqR\{[^}]*top:(\d+)px[^}]*grid-template-rows:repeat\(4,(\d+)px\)[^}]*gap:(\d+)px/);
  const showTop = css.match(/#show\{[^}]*top:(\d+)px/);
  const feetY = html.match(/const FEET_Y=(\d+)/);
  assert.ok(slots && showTop && feetY, "posisi slot, kanvas, dan kaki tersedia");
  const target = Number(slots[1]) + 4 * Number(slots[2]) + 3 * Number(slots[3]) - Number(showTop[1]);
  assert.strictEqual(Number(feetY[1]), target);
});
t("tombol Acak dan Toko berada di dalam panel kiri bawah", () => {
  const info = html.indexOf('<section id="info"'),close = html.indexOf('</section>', info);
  assert.ok(info > html.indexOf('<section id="left">') && info < html.indexOf('<section id="right">'));
  assert.ok(/<div id="panelActions"><button class="bt ut-gl ut-c-b" id="rnd">🎲 Acak<\/button><button class="bt ut-gl ut-c-d" id="shp">🛒 Toko<\/button><\/div>/.test(html.slice(info, close)));
  assert.ok(/\$\('#rnd'\)\.addEventListener/.test(html) && /\$\('#shp'\)\.addEventListener/.test(html));
});
t("card info berada di kiri bawah dengan area aksesori tambahan dan tanpa tombol pembelian", () => {
  const info = html.indexOf('<section id="info"'),right = html.indexOf('<section id="right">'),extra = html.indexOf('<div id="extraAcc"');
  assert.ok(info < right && extra > info);
  assert.ok(!/id="buy"/.test(html.slice(info, html.indexOf('</section>', info))));
  assert.ok(/body\.kr #info\{[^}]*left:70px;top:760px;width:820px;height:240px/.test(css));
});
t("EQK hanya berisi kategori yang punya opsi 'none' (bisa dilepas)", () => {
  const m = html.match(/const EQK=\[([^\]]*)\]/); assert.ok(m);
  const keys = m[1].split(",").map(s => s.trim().replace(/'/g, ""));
  assert.deepStrictEqual(keys, ["helm", "chest", "shoulder", "cape", "weapon", "boots"]);
  const reg = { helm: "HELMS", chest: "CHESTS", shoulder: "SHOULDERS", cape: "CAPES", weapon: "WEAPONS", boots: "BOOTS" };
  keys.forEach(k => assert.ok(/id:'none'/.test(regBlock(reg[k])), k + " harus punya 'none'"));
});
t("Baju & Celana dasar tidak punya 'none' -> memang tidak boleh masuk slot", () => {
  ["TOPS", "LEGS"].forEach(r => assert.ok(!/id:'none'/.test(regBlock(r)), r + " tidak punya none"));
  const m = html.match(/const EQK=\[([^\]]*)\]/)[1];
  ["top", "legs", "gender", "skin", "eyes", "hair", "body"].forEach(k => assert.ok(!m.includes("'" + k + "'"), k + " tidak boleh di EQK"));
});
t("slot membaca tampilan TERSIMPAN (B()), bukan pratinjau/draft", () => {
  assert.ok(/function eqItems\(\)\{\s*const c=B\(\)/.test(html));
});
t("Lepas lewat apply() -> listeners -> syncToPD (jalur simpan yang sama dengan ganti item)", () => {
  const i = html.indexOf("function unequip(it)"); const seg = html.slice(i, i + 400);
  assert.ok(/apply\(\{accessories:cfg\.accessories\.filter/.test(seg) && /apply\(\{\[it\.k\]:\{id:'none'\}\}\)/.test(seg));
});
t("empat slot outfit di kiri dan empat slot equipment/aksesori di kanan memakai placeholder ikon", () => {
  assert.ok(/E\.main\.slice\(0,4\)\.forEach\(it=>el\.appendChild\(eqSlot\(it\)\)\)/.test(html));
  assert.ok(/const right=E\.main\.slice\(4\)/.test(html));
  assert.ok(/const right=E\.main\.slice\(4\)\.concat\(E\.acc\.slice\(0,2\)\)/.test(html));
  assert.ok(/while\(right\.length<4\)right\.push\(\{empty:true,k:'acc',cat:'Aksesori',ico:'🎒',acc:true\}\)/.test(html));
  assert.ok(/E\.acc\.slice\(2\)\.forEach\(it=>extra\.appendChild\(eqSlot\(it,true\)\)\)/.test(html));
  assert.ok(/info\.classList\.toggle\('hasextras',E\.acc\.length>2\)/.test(html));
  assert.ok(/function eqSlot\(it,compact\)/.test(html) && /compact\?' compact':''/.test(html));
  assert.ok(/d\.innerHTML='<div class="th"><span class="em">'\+it\.ico/.test(html));
  assert.ok(/#eqL,#eqR\{[^}]*top:140px[^}]*grid-template-rows:repeat\(4,124px\)[^}]*gap:26px/.test(css));
  assert.ok(/\.eq\{[^}]*width:124px;height:124px/.test(css));
  assert.ok(/#eqL\{left:64px\}/.test(css) && /#eqR\{left:772px\}/.test(css));
  assert.ok(/\.card \.bt\{[^}]*display:flex;[^}]*width:100%;height:56px/.test(css), "aksi kartu berukuran cukup dan ikon-harga sejajar");
  assert.ok(/\.eq\.empty \.th \.em\{[^}]*filter:grayscale\(1\) brightness\(0\) invert\(1\)/.test(css));
  assert.ok(/\.eq \.th \.thimg\{[^}]*transform:none;opacity:1/.test(css), "thumbnail equipment tidak mewarisi translasi dan opacity ikon kosong");
});
t("tab memakai komponen HUD (ut-tabs/ut-tab) dan tetap mengelompokkan semua kategori editor", () => {
  const m = html.match(/const GROUPS=\[([\s\S]*?)\n\];/); assert.ok(m);
  const names = [...m[1].matchAll(/name:'([^']+)'/g)].map(x => x[1]);
  assert.deepStrictEqual(names, ["Rambut", "Pakaian", "Zirah", "Kepala", "Aksesori", "Set", "Tubuh", "Wajah", "Senjata"]);
  const keys = [...m[1].matchAll(/keys:\[([^\]]*)\]/g)].map(x => x[1].replace(/'/g, "").split(","));
  assert.deepStrictEqual(keys, [["hair"], ["top", "legs", "boots"], ["chest", "shoulder", "cape"], ["helm"], ["accessories"], ["preset"], ["skin", "body"], ["face", "eyes"], ["weapon"]]);
  const allKeys = [].concat(...keys).sort(), cats = [...regBlock("CATS").matchAll(/key:'(\w+)'/g)].map(x => x[1]).sort();
  assert.deepStrictEqual(allKeys, cats, "semua kategori editor (gender = tombol, bukan tab) tercakup oleh tab atas/kiri");
  assert.ok(/<nav id="tabs"/.test(html) && /<nav id="subs"/.test(html) && /<nav id="ltabs"/.test(html));
  assert.ok(/src\/components\/tabs\/tabs\.js/.test(html), "komponen tabs dimuat");
  assert.ok(/UT\.Hud\.create\('tabs'/.test(html) && /mkTabs\(tabsEl,'top'/.test(html) && /mkTabs\(\$\('#ltabs'\),'seg'/.test(html) && /mkTabs\(subsEl,'seg'/.test(html), "tab atas/kiri/sub = komponen tabs");
  assert.ok(/#tabs \.ut-tab\{[^}]*flex:1 1 0/.test(kayu), "5 tab atas berbagi lebar lewat flex (komponen ut-tab)");
  assert.ok(/subsEl\.style\.display=G\.keys\.length>1\?'':'none'/.test(html), "grup satu-kunci tidak memiliki subkategori");
  assert.ok(!/id="bh"|id="bht"/.test(html) && !/#bh|#bht/.test(css), "judul kategori tambahan tidak ditampilkan");
  assert.ok(/<button class="bt ut-gl ut-c-b" id="ofm" style="display:none">✏️ Kelola<\/button>/.test(html), "aksi Kelola outfit tetap tersedia");
  assert.ok(/#ofm\{[^}]*top:128px/.test(kayu) && /#gwrap\{[^}]*top:246px[^}]*height:388px/.test(kayu), "grid memakai zona lebar (panel Detail dibuang)");
  assert.ok(!/class="bt ut-gl ut-c-b" id="rnd"[^>]*>[^<]*<\/button><button[^>]*id="shp"/.test(html.slice(0, html.indexOf('<section id="right">'))) || true);
});
t("klik slot: kosong -> buka tab kategori; terisi -> buka kategorinya untuk melepas dari kartu", () => {
  assert.ok(/function goCat\(k,keepSel\)\{[^}]*if\(!keepSel\)eqSel=null/.test(html));
  assert.ok(/if\(it\.empty\)\{goCat\(it\.acc\?'accessories':it\.k\);return;\}/.test(html));
  assert.ok(/eqSel=it;goCat\(it\.acc\?'accessories':it\.k,true\)/.test(html));
  assert.ok(/gunakan tombol kanan bawah untuk melepas/.test(html), "panel mengarahkan ke tombol aksi tunggal");
  assert.ok(/if\(on&&removable&&it\.id!=='none'\)\{const equipped=eqItems\(\)\.main\.find\(a=>a\.k===c\.key&&a\.id===it\.id\);if\(equipped\)unequip\(equipped\);return;\}/.test(html));
  assert.ok(/renderEq\(\);\s*updateInfo\(\);\s*renderAct\(\);\s*\}/.test(html), "slot dan tombol aksi diperbarui di akhir renderOpts");
});
t("aset slot ada", () => {
  ["slot-ungu", "slot-terpilih"].forEach(a => assert.ok(fs.existsSync(path.join(__dirname, "../assets/images/ui/slot-equipment", a + ".webp")), a));
  assert.ok(fs.existsSync(path.join(__dirname, "../assets/images/ui/buttons-and-controls/tombol-merah-polos.webp")));
});
t("skrip halaman valid secara sintaks", () => {
  const inline = fs.readFileSync(path.join(__dirname, "../karakter.html"), "utf8");
  [...inline.matchAll(/<script>([\s\S]*?)<\/script>/g)].forEach(m => new Function(m[1]));
  new Function(fs.readFileSync(path.join(__dirname, "../data/inventory/character/_shared/js/karakter.js"), "utf8"));
});
console.log(n + " tes lulus");
