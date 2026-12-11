# Dragon Roll untuk Android (AAB → Google Play)

Aplikasi Android dibuat dengan **Capacitor**: seluruh game web dibundel **di dalam** aplikasi (tidak memuat dari internet),
jadi aset tidak perlu diunduh dan tidak memakai PWA/service worker. Splash-nya splash **native Android** (logo di atas latar gelap).

- `appId` / package: **`com.dragonroll.game`**. Ini **permanen** setelah aplikasi pertama diunggah ke Play. Ubah SEBELUM unggahan pertama
  di `capacitor.config.json`, `android/app/build.gradle` (applicationId + namespace) dan folder `android/app/src/main/java/...` bila perlu.
- Layar dikunci **landscape**, mode layar penuh (bilah sistem muncul dengan geser dari tepi), layar tetap menyala, audio tanpa menunggu sentuhan.
- Di dalam aplikasi: tidak ada service worker, tidak ada modal "Unduh Data", tidak ada bar loading aset. Pembaruan lewat **update di Play Store**
  (naikkan `versionCode`; CI melakukannya otomatis dari nomor run).

## 1. Buat kunci tanda tangan (sekali saja, simpan baik-baik!)

```bash
keytool -genkeypair -v -keystore dragonroll-upload.jks -alias dragonroll -keyalg RSA -keysize 2048 -validity 10000
base64 -w0 dragonroll-upload.jks > keystore.b64      # macOS: base64 -i dragonroll-upload.jks
```

Simpan `dragonroll-upload.jks` + password di tempat aman (password manager). Jangan di-commit (`*.jks` sudah di `.gitignore`).
Aktifkan **Play App Signing** di Play Console: kunci ini hanya "kunci unggah"; kunci utama dipegang Google, jadi bila kunci unggah hilang bisa direset.

## 2. Pasang rahasia di GitHub

Repo → Settings → Secrets and variables → Actions → New repository secret:

| Secret | Isi |
|---|---|
| `ANDROID_KEYSTORE_B64` | isi `keystore.b64` |
| `ANDROID_KEYSTORE_PASSWORD` | password keystore |
| `ANDROID_KEY_ALIAS` | `dragonroll` (alias di atas) |
| `ANDROID_KEY_PASSWORD` | password kunci |

## 3. Bangun AAB

Pertama, aktifkan workflow-nya (sekali): salin `docs/android-aab.workflow.yml` ke `.github/workflows/android-aab.yml`
(lewat tombol *Add file* di GitHub, atau `git mv` lalu push dengan token yang punya izin *Workflows*).

GitHub → Actions → **Android AAB (Play Store)** → Run workflow (isi `version_name`, mis. `1.0.0`).
Hasil: artifact `dragon-roll-aab` berisi `app-release.aab`. Setiap run menaikkan `versionCode` otomatis.

Lokal (butuh Node 24, JDK 21, Android SDK):

```bash
npm ci --ignore-scripts
npm run android:apk      # APK debug untuk uji di HP: android/app/build/outputs/apk/debug/
# AAB bertanda tangan: salin android/keystore.properties.example -> keystore.properties lalu
npm run android:aab      # android/app/build/outputs/bundle/release/app-release.aab
```

## 4. Play Console (sekali, manual)

1. Buat aplikasi → unggah `.aab` ke **Internal testing** dulu, uji di HP sungguhan.
2. Isi: **Kebijakan Privasi (URL publik, wajib)** — `tos.html` saat ini masih draf, ganti dengan teks resmi dan host di URL publik;
   **Data safety** (akun/username, data permainan dikirim ke server Supabase); **Content rating**; **Target audience**; kategori Game.
3. Aset toko ada di `store/`: ikon 512×512 dan feature graphic 1024×500. Screenshot ambil dari HP (landscape).
4. Akun developer baru (perorangan) wajib uji tertutup (closed test) dengan pengujinya sebelum rilis produksi — cek syarat terbaru di Play Console.

## Mengubah ikon / splash

Ganti gambar di `resources/` (`icon-only.png`, `icon-foreground.png`, `icon-background.png`, `splash.png`, `splash-dark.png`), lalu `npm run android:assets`.
Ikon splash Android 12+ ada di `android/app/src/main/res/drawable-nodpi/splash_icon.png` (logo di zona aman lingkaran tengah).

## Catatan teknis

- `npm run www` menyusun `www/` dari berkas git (tanpa `referensi/`, `tests/`, `tools/`, `supabase/`, `sw.js`, `manifest.webmanifest`).
- `src/core/native.js` (`UT.Native.isNative`) mendeteksi aplikasi native; splash native ditutup saat form login / Lobby tampil (pengaman 12 dtk).
- Server (Supabase) tetap diakses lewat internet; aplikasi berjalan dari `https://localhost` (skema Capacitor) — pastikan CORS Supabase mengizinkannya (bawaan: ya).
- Hasil build AAB belum pernah dijalankan di perangkat oleh pembuat panduan ini; uji di Internal testing sebelum produksi.
