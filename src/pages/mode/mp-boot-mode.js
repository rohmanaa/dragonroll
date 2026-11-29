/* mp-boot-mode.js — dipindah dari <script type="module"> inline di mode.html (Vite dev: modul inline menjadi ?html-proxy dan gagal di shell SPA).
   Dilewati spa-host (SKIP_JS), sama seperti sebelumnya: hanya jalan saat halaman dimuat sebagai dokumen. */
import '../../multiplayer/room-service.js';
import '../../multiplayer/presence.js';
window.dispatchEvent(new Event('ut:multiplayer-ready'));
window.UT.Multiplayer.Presence.start({status:'lobby'});
