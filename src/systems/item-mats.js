/* Dragon Roll — src/systems/item-mats.js
   Harga BAHAN (batang/permata dari Tambang) untuk item toko tier bagus, dipakai Shop untuk tampilan + cek awal.
   SERVER otoritas (supabase/migrations/202611530001_item_mats.sql, kolom item_catalog.price_mats); salinan ini dijaga
   tests/item-mats-parity.test.js. Kunci bahan = goods tas Tambang: copper|iron|gold|lapis|amethyst|diamond. */
(function (g, m) {
  if (typeof module === 'object' && module.exports) module.exports = m;
  else (g.UT = g.UT || {}).ItemMats = m;
})(typeof window !== 'undefined' ? window : this, (function () {
  var MAP = {
    'dice.lapis': { lapis: 8 },
    'dice.emas': { gold: 8 },
    'dice.amethyst': { amethyst: 10 },
    'dice.diamond': { diamond: 10 },
    'aura.amethyst': { amethyst: 6 }
  };
  var NAME = { copper: 'Batang Copper', iron: 'Batang Iron', gold: 'Batang Emas', lapis: 'Lapis Lazuli', amethyst: 'Amethyst', diamond: 'Diamond' };
  var ICON = { copper: 'ingot-copper', iron: 'ingot-iron', gold: 'ingot-gold', lapis: 'gem-lapis', amethyst: 'gem-amethyst', diamond: 'gem-diamond' };
  var bag = null;   /* goods tas Tambang; null = belum/tak diketahui (server tetap memutuskan) */
  function esc(t) { return String(t).replace(/[&<>"]/g, function (c) { return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]; }); }
  return {
    MAP: MAP, NAME: NAME, ICON: ICON,
    /* muat tas Tambang dari server (butuh UT.TambangService + mode server); selalu resolve */
    load: function () {
      var w = typeof window !== 'undefined' ? window : null, TS = w && w.UT && w.UT.TambangService && w.UT.TambangService.get && w.UT.TambangService.get();
      if (!TS) return Promise.resolve(bag);
      return TS.get().then(function (r) { if (r && r.ok !== false) bag = (r.bag && r.bag.goods) || {}; return bag; }, function () { return bag; });
    },
    set: function (goods) { bag = goods; },
    /* null bila item tanpa bahan; selain itu {need, lack(bool), html} — html = chip ikon + "punya/butuh" (HTML aman) */
    info: function (id) {
      var need = MAP[id]; if (!need) return null;
      var w = typeof window !== 'undefined' ? window : null, I = w && w.UT && w.UT.ItemIcon;
      var miss = bag ? this.missing(id, bag) : {}, lack = Object.keys(miss).length > 0;
      var html = '<span class="ut-mats">' + Object.keys(need).map(function (k) {
        var have = bag ? (+bag[k] || 0) : null, ok = have == null || have >= need[k];
        return '<span class="mt' + (ok ? '' : ' no') + '">' + (I ? I.html(ICON[k]) : '') + '<b>' + (have == null ? '×' + need[k] : have + '/' + need[k]) + '</b> ' + esc(NAME[k]) + '</span>';
      }).join('') + '</span>';
      return { need: need, lack: lack, html: html };
    },
    of: function (id) { return MAP[id] || null; },
    /* kurang: {kunci: selisih} bila bahan di goods tidak cukup; {} bila cukup */
    missing: function (id, goods) {
      var need = MAP[id], out = {}; if (!need) return out; goods = goods || {};
      Object.keys(need).forEach(function (k) { var h = +goods[k] || 0; if (h < need[k]) out[k] = need[k] - h; });
      return out;
    }
  };
})());
