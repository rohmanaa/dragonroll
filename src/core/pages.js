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
