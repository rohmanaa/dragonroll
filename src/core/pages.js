/* Log performa opsional (?perf=1 sekali -> tersimpan; ?perf=0 mematikan): memuat src/core/perf-log.js di halaman mana pun yang memuat berkas ini. */
(function () {
  try {
    if (typeof window === 'undefined' || !window.document || window.document.readyState !== 'loading') return;
    var q = window.location.search, ls = window.localStorage;
    if (/[?&]perf=0/.test(q)) ls.removeItem('ut:perf'); else if (/[?&]perf=1/.test(q)) ls.setItem('ut:perf', '1');
    if (ls.getItem('ut:perf') === '1' && !window.__utPerfLog) window.document.write('<script src="src/core/perf-log.js"><\/script>');
  } catch (e) { /* abaikan */ }
})();
/* Resolver URL halaman. ID halaman tetap 'lobby.html' (kunci VIEWS, ?go=, validasi regex); berkas fisiknya di pages/.
   UT.Pages.url('lobby.html?from=x') -> 'pages/lobby.html?from=x'. index.html & play.html tetap di root.
   Idempoten: string yang bukan ID halaman polos (sudah ber-folder, absolut, bukan .html) dikembalikan apa adanya. */
(function (root, factory) {
  var api = factory();
  if (typeof module === 'object' && module.exports) module.exports = api;
  if (root) { root.UT = root.UT || {}; root.UT.Pages = api; }
})(typeof window !== 'undefined' ? window : null, function () {
  'use strict';
  var DIR = 'pages/';
  var ROOT_PAGES = { 'index.html': 1, 'play.html': 1 };
  var RE = /^([A-Za-z0-9_-]+\.html)([?#][\s\S]*)?$/;
  function url(u) {
    var m = RE.exec(String(u == null ? '' : u));
    if (!m || ROOT_PAGES[m[1]]) return u;
    return DIR + m[1] + (m[2] || '');
  }
  function id(u) { var m = /([A-Za-z0-9_-]+\.html)(?:[?#]|$)/.exec(String(u || '')); return m ? m[1] : ''; }
  return { DIR: DIR, ROOT_PAGES: ROOT_PAGES, url: url, id: id };
});
