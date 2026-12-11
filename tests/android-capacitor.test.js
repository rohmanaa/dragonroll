/* Aplikasi Android (Capacitor): konfigurasi konsisten, bundel web benar, splash native, tanpa PWA di dalam aplikasi, tanpa rahasia ter-commit. */
const assert = require('assert');
const fs = require('fs');
const path = require('path');
const vm = require('vm');
const { execFileSync } = require('child_process');
const root = path.join(__dirname, '..');
const rd = f => fs.readFileSync(path.join(root, f), 'utf8');
let n = 0;
async function t(name, fn) { await fn(); n++; console.log('ok -', name); }

(async () => {
  const cap = JSON.parse(rd('capacitor.config.json'));
  const gradle = rd('android/app/build.gradle'), manifest = rd('android/app/src/main/AndroidManifest.xml');

  await t('appId sama di capacitor.config, applicationId, namespace dan paket MainActivity', () => {
    assert.strictEqual(cap.appId, 'com.dragonroll.game');
    assert.ok(new RegExp('applicationId "' + cap.appId.replace(/\./g, '\\.') + '"').test(gradle));
    assert.ok(new RegExp('namespace = "' + cap.appId.replace(/\./g, '\\.') + '"').test(gradle));
    const act = rd('android/app/src/main/java/' + cap.appId.replace(/\./g, '/') + '/MainActivity.java');
    assert.ok(act.startsWith('package ' + cap.appId + ';'));
  });
  await t('web dibundel lokal (webDir www), splash native tidak menutup sendiri, tanpa server.url', () => {
    assert.strictEqual(cap.webDir, 'www'); assert.ok(!cap.server || !cap.server.url, 'tidak memuat dari internet');
    assert.strictEqual(cap.plugins.SplashScreen.launchAutoHide, false);
    assert.strictEqual(cap.android.allowMixedContent, false);
  });
  await t('manifest: landscape, tanpa backup otomatis, INTERNET, tidak ada cleartext', () => {
    assert.ok(/screenOrientation="sensorLandscape"/.test(manifest) && /allowBackup="false"/.test(manifest));
    assert.ok(/permission\.INTERNET/.test(manifest) && !/usesCleartextTraffic="true"/.test(manifest));
  });
  await t('build.gradle: tanda tangan & versi dari env/keystore.properties, tidak ada kata sandi tertulis', () => {
    assert.ok(/ANDROID_KEYSTORE_PATH/.test(gradle) && /VERSION_CODE/.test(gradle) && /keystore\.properties/.test(gradle));
    assert.ok(!/storePassword\s+['"][^'"]+['"]/.test(gradle) && !/keyPassword\s+['"][^'"]+['"]/.test(gradle));
  });
  await t('splash Android 12+ memakai warna + ikon sendiri; aset ikon/splash ada', () => {
    const st = rd('android/app/src/main/res/values/styles.xml');
    assert.ok(/windowSplashScreenBackground/.test(st) && /windowSplashScreenAnimatedIcon">@drawable\/splash_icon/.test(st));
    for (const f of ['android/app/src/main/res/drawable-nodpi/splash_icon.png', 'android/app/src/main/res/mipmap-xxxhdpi/ic_launcher.png',
      'android/app/src/main/res/drawable-land-xxhdpi/splash.png', 'store/play-icon-512.png', 'store/play-feature-graphic-1024x500.png'])
      assert.ok(fs.existsSync(path.join(root, f)), f);
    for (const c of ['colorPrimary', 'colorPrimaryDark', 'colorAccent']) assert.ok(new RegExp('name="' + c + '"').test(rd('android/app/src/main/res/values/colors.xml')), c + ' harus terdefinisi (dipakai styles.xml)');
  });
  await t('bundel www: berisi game + native.js + CSS root; tanpa PWA, referensi, tes, alat, supabase; rujukan HTML lengkap', async () => {
    const { listFiles, missingRefs, includes } = await import(path.join(root, 'tools/build-www.mjs'));
    const files = listFiles(root), set = new Set(files);
    for (const f of ['index.html', 'play.html', 'pages/splash.html', 'pages/lobby.html', 'src/core/native.js', 'src/boot/play-boot.js', 'karakter-kayu.css', 'promosi/placeholder.webp'])
      assert.ok(set.has(f), 'harus ada: ' + f);
    for (const f of ['sw.js', 'manifest.webmanifest', 'package.json', 'vercel.json', 'main.js', 'assets/media-hash.json', 'tests/skeleton.test.js', 'tools/build-www.mjs', 'supabase/migrations/202611410001_hearts.sql', 'referensi/x.png', 'README.md'])
      assert.ok(!includes(f), 'tidak boleh ikut: ' + f);
    assert.deepStrictEqual(missingRefs(files, root), [], 'rujukan HTML ke berkas yang tidak ikut bundel');
  });
  await t('UT.Native: browser = no-op; native = splash ditutup sekali lewat plugin SplashScreen, pengaman otomatis', async () => {
    const { create } = require('../src/core/native.js');
    const web = create({}); assert.strictEqual(web.isNative, false); assert.strictEqual(web.hideSplash(), false);
    let hides = 0, args = null;
    const win = { Capacitor: { isNativePlatform: () => true, getPlatform: () => 'android', Plugins: { SplashScreen: { hide: a => { hides++; args = a; } } } } };
    const nat = create(win); assert.strictEqual(nat.isNative, true); assert.strictEqual(nat.platform, 'android');
    assert.strictEqual(nat.hideSplash(), true); assert.strictEqual(nat.hideSplash(), false); assert.strictEqual(hides, 1); assert.ok(args.fadeOutDuration > 0);
    // iframe tanpa objek Capacitor sendiri memakai milik induk
    const child = create({ parent: win }); assert.strictEqual(child.isNative, true);
    // plugin hilang/galat tidak melempar
    const bad = create({ Capacitor: { isNativePlatform: () => true, Plugins: {} } }); assert.doesNotThrow(() => bad.hideSplash());
    nat.hideSplash(); // timer pengaman dibersihkan (tes tidak menggantung)
    bad.hideSplash();
  });
  await t('pwa.js: tidak mendaftarkan service worker di aplikasi native, tetap mendaftar di web', () => {
    const run = (cap) => { let reg = 0; const win = { Capacitor: cap, parent: null };
      const ctx = { window: win, navigator: { serviceWorker: { register: () => { reg++; return { catch() {} }; } }, storage: { persist() {} } }, location: { protocol: 'https:', hostname: 'localhost' } };
      vm.runInNewContext(rd('src/boot/pwa.js'), ctx); return reg; };
    assert.strictEqual(run({ isNativePlatform: () => true }), 0);
    assert.strictEqual(run(undefined), 1);
  });
  await t('splash.js & play.js: mode cepat di native, splash native ditutup saat login/Lobby siap', () => {
    const sp = rd('src/views/splash.js'), pl = rd('src/views/play.js');
    assert.ok(/const quick=\(.*\)\|\|native;/.test(sp) && /function openLogin\(prefill\)\{try\{window\.UT&&UT\.Native&&UT\.Native\.hideSplash\(\)/.test(sp));
    assert.ok((pl.match(/UT\.Native && UT\.Native\.hideSplash\(\)/g) || []).length === 2);
    for (const b of ['src/boot/play-boot.js', 'src/boot/splash-boot.js']) assert.ok(/core\/native\.js/.test(rd(b)), b + ' memuat native.js');
  });
  await t('workflow CI: Node 24 + JDK 21, bundleRelease, rahasia dari secrets, artifact AAB', () => {
    const wf = fs.existsSync(path.join(root, '.github/workflows/android-aab.yml')) ? rd('.github/workflows/android-aab.yml') : rd('docs/android-aab.workflow.yml');   // salinannya di docs/ sampai disalin ke .github/workflows/
    assert.ok(/node-version: 24/.test(wf) && /java-version: 21/.test(wf) && /bundleRelease/.test(wf) && /secrets\.ANDROID_KEYSTORE_B64/.test(wf) && /\*\.aab/.test(wf));
    assert.ok(!/storePassword|keyPassword:\s*[A-Za-z0-9]{6}/.test(wf.replace(/secrets\.[A-Z_]+/g, '')));
  });
  await t('tidak ada keystore/rahasia ter-commit', () => {
    const tracked = execFileSync('git', ['ls-files', '-co', '--exclude-standard'], { cwd: root }).toString().split('\n');
    assert.deepStrictEqual(tracked.filter(f => /\.(jks|keystore|p12)$/i.test(f) || /(^|\/)keystore\.properties$/.test(f)), []);
  });
  console.log(n + ' tes lulus');
})().catch(e => { console.error(e); process.exit(1); });
