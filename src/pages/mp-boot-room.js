/* mp-boot-room.js — dipindah dari <script type="module"> inline di room.html (Vite dev: modul inline menjadi ?html-proxy dan gagal di shell SPA).
   Dilewati spa-host (SKIP_JS), sama seperti sebelumnya: hanya jalan saat halaman dimuat sebagai dokumen. */
import '../../assets/js/multiplayer/room-service.js';
import '../../assets/js/multiplayer/presence.js';
window.dispatchEvent(new Event('ut:multiplayer-ready'));
