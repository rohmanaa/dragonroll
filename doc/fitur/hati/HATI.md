# Hati / nyawa (tahap 1)

- Tiap pemain punya **5 hati** (default). **1 hati terpakai tiap match dimulai** (semua mode, termasuk "Mulai ulang"/"Main lagi" di gameplay). Terisi lagi otomatis **1 hati / 15 menit** sampai penuh.
- **Server yang menentukan** (`supabase/migrations/202611410001_hearts.sql`: `hearts_get`, `hearts_consume`). Isi ulang dihitung malas dari jam server (tanpa cron). Angka hanya di `_hearts_max()` & `_hearts_regen_secs()`.
- Stok boleh **> 5** (disiapkan untuk hadiah teman/chest); isi ulang otomatis hanya berjalan saat < 5.
- Klien: `src/services/hearts-service.js` (status + proyeksi hitung mundur), `src/services/hearts-gate.js` (modal "Hati habis" + `spend()`/`guard()`), dipakai `RoomFlow.launch`, tombol Ready/Start di room, Quick Start, dan gameplay. HUD lobi (`hud-profil.webp` sudah memuat 5 slot; hanya hati terisi digambar, aset `assets/images/ui/white-glyphs/paha-ayam.webp`, tanpa SVG): hati < 5 = hitung mundur, tepat 5 = READY, > 5 = +N (`data/lobby/js/lobby.js`); chip sisa hati + hitung mundur di room (kanan atas, `#hrt` di `src/views/room.js`).
- Kebijakan: hanya `hati-habis` yang memblokir. Gagal jaringan/belum login = lolos; tamu/lokal = tanpa batas.
- Tes: `tests/hearts-service.test.js`, `tests/room-flow-spa.test.js`, `supabase/tests/hearts_test.sql` (DB uji).

## Tahap 2 — kirim hati ke teman (migrasi `202611420001_hearts_friends.sql`)
- Halaman Pertemanan: tombol hati di tiap baris teman (`paha-ayam.webp`). Normal `+1`, emas `+2`, sudah dikirim hari ini `✓` (redup).
- 1 hati / hari / teman (hari = tanggal Asia/Jakarta), maksimal 25 teman berbeda per hari. Server: `hearts_friends()` (status), `hearts_send(friend)`.
- Penerima langsung +1 hati tanpa klaim; boleh > 5 (isi ulang otomatis tetap berhenti di 5; hadiah tidak hilang saat sedang isi ulang).
- Pengirim dapat fee Emerald lewat `_wallet_apply(reason 'heart_gift')`: 1; bila penerima tidak aktif >= 30 hari: 2 dan ikon teman itu emas.
- "Aktif terakhir" = `player_hearts.last_seen_at` (disentuh `hearts_get`/`hearts_friends`, maks. 1x/jam) -> `auth.users.last_sign_in_at` -> `created_at`.
- Angka (25, fee 1/2, 30 hari) hanya di fungsi `_hg_*` pada migrasi.
- Tes: `supabase/tests/hearts_friends_test.sql`, `tests/hearts-service.test.js`, `tests/friendship-module.test.js`.

## Tahap 3 — beli paha & paha dari chest (migrasi `202612050001_hearts_shop_chest.sql`)
- Beli: ketuk deret paha di lobi (atau status bar) -> modal "Paha Ayam" -> `BELI 1 PAHA · N Emerald`. Server `hearts_buy()`: harga naik tiap beli dalam sehari: 1, 3, 5, 7, 10, 15, lalu +5 tiap beli (kembali 1 besok); maks 10x/hari (tanggal Asia/Jakarta), hanya bila stok < 5, Emerald dipotong lewat `_wallet_apply('heart_buy')`.
- Chest: `_chest_roll` menambah `hearts` — Kayu 5%, Perak 15%, Emas 30% -> 1 paha; Diamond selalu 2. `chest_collect` & `chest_buy` memberi lewat `_hg_grant` (boleh > 5) dan mengembalikan `hearts`; layar hadiah chest menampilkan "+N Paha".
- Angka (harga bertingkat, batas 10/hari, peluang) hanya di `_hb_*` dan `_chest_roll` pada migrasi.
- Tes: `supabase/tests/hearts_shop_test.sql`, `tests/hearts-service.test.js`, `tests/chest-reveal.test.js`.

## Tahap 4 — paha gratis harian, bonus misi, minta paha (migrasi `202612060001_hearts_daily_ask.sql`)
- Paha gratis: 1 / hari (tanggal Asia/Jakarta), tombol `KLAIM PAHA GRATIS` di modal Paha Ayam (ketuk deret paha). Server `hearts_daily_claim()`; boleh > 5.
- Bonus misi harian (semua misi selesai): koin & Emerald tetap + 1 paha (`quest_claim_bonus`).
- Minta paha: tombol `Minta` di baris teman (Pertemanan), 1 / teman / hari. Hanya penanda: tombol kirim paha teman itu menyala (`requested_me`); tidak memberi apa pun. Server `hearts_request(friend)`, `hearts_friends()` memuat `asked_today` & `requested_me`.
- Angka di `_hd_*` pada migrasi. Tes: `supabase/tests/hearts_daily_test.sql`.

## Belum dikerjakan
- Gambar paha ayam asli (sementara memakai `paha-ayam.webp` = gambar ham; cukup timpa file).
