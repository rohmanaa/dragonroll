/* native.js — jembatan tipis ke pembungkus native (Capacitor Android). Di browser/PWA/Electron semuanya no-op (isNative=false).
   - UT.Native.isNative : true bila berjalan di dalam aplikasi Android (APK/AAB). Dipakai untuk: tidak mendaftarkan service worker, tidak memuat
                          aset/pembaruan lewat web (aset sudah di dalam APK, pembaruan lewat Play Store), dan memakai splash native.
   - UT.Native.hideSplash() : tutup splash native (logo di atas latar gelap) — dipanggil saat tampilan pertama yang berguna siap (form login atau Lobby).
                              Idempotent; pengaman otomatis 12 dtk agar splash tidak pernah macet.
   Capacitor tidak dipakai lewat bundler: objek window.Capacitor disuntik bridge native; plugin diakses lewat Capacitor.Plugins.
   Skrip klasik/UMD; di Node (module.exports) untuk tes: create(G). */
(function (root, factory) {
  var api = factory(root);
  if (typeof module === 'object' && module.exports) module.exports = api;
  if (root) { root.UT = root.UT || {}; root.UT.Native = api.create(root); root.UT.Native.create = api.create; }
})(typeof window !== 'undefined' ? window : null, function () {
  'use strict';
  var FAILSAFE_MS = 12000;

  function create(G) {
    G = G || {};
    function pick(get) { try { return get(); } catch (e) { return null; } }
    /* halaman di dalam iframe (splash, tambang) kadang tak mendapat objek Capacitor sendiri: pakai milik pembungkus (satu origin) */
    var C = G.Capacitor || pick(function () { return G.parent && G.parent.Capacitor; }) || pick(function () { return G.top && G.top.Capacitor; });
    var isNative = !!pick(function () { return C && C.isNativePlatform && C.isNativePlatform(); });
    var platform = pick(function () { return C && C.getPlatform && C.getPlatform(); }) || 'web';
    var hidden = false, timer = 0, calls = 0;

    function plugin(name) { return pick(function () { return C.Plugins && C.Plugins[name]; }); }
    function hideSplash() {
      if (!isNative || hidden) return false;
      hidden = true; calls++; if (timer) { clearTimeout(timer); timer = 0; }
      var sp = plugin('SplashScreen');
      try { if (sp && sp.hide) sp.hide({ fadeOutDuration: 250 }); } catch (e) {}
      return true;
    }
    if (isNative) timer = setTimeout(hideSplash, FAILSAFE_MS);

    return { isNative: isNative, platform: platform, hideSplash: hideSplash, plugin: plugin, _calls: function () { return calls; }, FAILSAFE_MS: FAILSAFE_MS };
  }
  return { create: create };
});
