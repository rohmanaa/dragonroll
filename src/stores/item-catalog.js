/* Katalog item Ular Tangga Blok — sumber metadata publik dan fallback kategori legacy.
   Kategori yang belum memakai Registry tetap mempertahankan builder legacy sebagai fallback.
   `gameKey` = kunci yang dipakai lobby.html / gameplay.html.
   Kepemilikan pemain TIDAK disimpan di sini (lihat player-data.js). */
(function (g) {
  'use strict';

  var RARITY = {
    common:    { key: 'common',    label: 'Umum',       rank: 1, stars: '★' },
    uncommon:  { key: 'uncommon',  label: 'Tak Biasa',  rank: 1.5, stars: '★' },
    rare:      { key: 'rare',      label: 'Langka',     rank: 2, stars: '★★' },
    epic:      { key: 'epic',      label: 'Epik',       rank: 3, stars: '★★★' },
    legendary: { key: 'legendary', label: 'Legendaris', rank: 4, stars: '★★★★' },
    mythic:    { key: 'mythic',    label: 'Mitos',      rank: 5, stars: '★★★★★' },
    divine:    { key: 'divine',    label: 'Ilahi',      rank: 6, stars: '★★★★★★' }
  };

  var CATEGORIES = [
    { key: 'skin',     label: 'Karakter' },
    { key: 'aksesori', label: 'Aksesori' },
    { key: 'efek',     label: 'Efek' },
    { key: 'emote',    label: 'Emote' },
    { key: 'lainnya',  label: 'Lainnya' }
  ];

  var SKIN_GROUPS = ['Default', 'Adventure', 'Fantasy', 'Rare', 'Epic', 'Legendary', 'Duel'];

  /* kind: skin -> bidak karakter | dice -> skin dadu | theme -> tema papan | powerup -> power-up gameplay
     slot powerup = null: consumable (quantity), BUKAN equipment — tidak masuk defaultEquipped. */
  var KIND_META = {
    skin:    { category: 'skin',     noun: 'Karakter',   slot: 'skin' },
    dice:    { category: 'aksesori', noun: 'Skin dadu',  slot: 'dice' },
    theme:   { category: 'lainnya',  noun: 'Maps', slot: 'theme' },
    powerup: { category: 'efek',     noun: 'Power-Up',   slot: null },
    frame:   { category: 'aksesori', noun: 'Frame',      slot: 'frame' },
    gear:    { category: 'aksesori', noun: 'Gear',       slot: null },  /* slot per item: 'g.<bagian>' (lihat GEAR_SLOTS) */
    aura:    { category: 'efek',     noun: 'Aura',       slot: 'aura' },  /* opsional (boleh kosong), satu aura aktif; efek visual: src/renderers/aura-fx.js */
    pet:     { category: 'lainnya',  noun: 'Pet',        slot: 'pet' }    /* opsional (boleh kosong), satu pet aktif; punya skill (data skill: supabase/pet_catalog.sql) */
  };
  /* Frame profil: gambar WebP transparan (mode ringkas 42x42 sel; lubang avatar = 61.9% lebar gambar) di data/frame/.
     Di halaman, <img> frame diganti canvas beranimasi oleh data/inventory/frame/_shared/js/frame-fx.js (WebP = fallback/statis).
     Ikon tab Shop/Inventory = FRAME_TAB_ICON. */
  var FRAME_DIR = 'data/frame/';
  var FRAME_TAB_ICON = 'data/inventory/frame/_shared/img/icon-frame.webp';
  function frame(gameKey, name, rarity, price, desc, file, extra) {
    return Object.assign({ id: 'frame.' + gameKey, kind: 'frame', gameKey: gameKey, name: 'Frame ' + name,
      rarity: rarity, price: price, desc: desc, starter: price === 0, image: FRAME_DIR + file }, extra || {});
  }

  /* Skin legacy (palet bawaan di item-art.js / gameplay.html): texture = null, renderer = 'palette'.
     Tidak ada PNG palsu untuk skin ini. */
  function skin(gameKey, name, group, rarity, price, desc, extra) {
    return Object.assign({ id: 'skin.' + gameKey, kind: 'skin', gameKey: gameKey, name: name, group: group,
      rarity: rarity, price: price, desc: desc, starter: price === 0,
      texture: null, renderer: 'palette' }, extra || {});
  }
  /* Skin PNG sudah dihapus: semua skin memakai model voxel UT.CharacterData (data/inventory/character/_shared/js/character-data.js). */
  /* Path texture harus relatif, berakhiran .png, tanpa skema/URL, drive Windows, '..' atau spasi. */
  function validTexturePath(p) {
    return typeof p === 'string' && /^[A-Za-z0-9_\-]+(\/[A-Za-z0-9_\-]+)*\.png$/.test(p);
  }
  function dice(gameKey, name, rarity, price, desc, art, extra) {
    return Object.assign({ id: 'dice.' + gameKey, kind: 'dice', gameKey: gameKey, name: 'Dadu ' + name,
      rarity: rarity, price: price, desc: desc, starter: price === 0, art: art }, extra || {});
  }
  /* Map = bagian dari game, BUKAN item dagangan/koleksi: tanpa harga, tidak dijual di Shop, tidak perlu dimiliki
     (RoomFlow.maps() menampilkan semua map). `starter` dipertahankan hanya untuk map bawaan agar slot 'theme' PlayerData tetap valid. */
  function theme(gameKey, name, rarity, price, desc, art, extra) {
    return Object.assign({ id: 'theme.' + gameKey, kind: 'theme', gameKey: gameKey, name: 'Map ' + name,
      rarity: rarity, price: null, desc: desc, starter: price === 0, free: true, art: art }, extra || {});
  }
  /* Builder Power ini hanya jalur fallback legacy (metadata utama Stage 6 ada di data/inventory/power).
     ID publik tetap sama dengan key gameplay tanpa prefiks. Power adalah consumable ber-quantity; pembelian/pemakaian
     tetap lewat RPC buy_powerup/use_powerup, bukan transaksi ItemCatalog biasa. */
  /* Path ikon ini hanya untuk jalur fallback legacy; metadata utama menunjuk ikon lewat manifest Power. */
  var POWER_ICON = {
    sword: 'data/power/3d/sword.png', feather: 'data/power/3d/feather.png', tnt: 'data/power/3d/tnt.png',
    totem: 'data/power/3d/totem.png', potion_odd: 'data/power/3d/potion_odd.png', potion_even: 'data/power/3d/potion_even.png', grass: 'data/power/3d/grass.png'
  };
  /* Batch 2-3: fallback path ikon Power tambahan; visual.modelKey pada manifest menunjuk model 3D. */
  ['diamond_sword', 'netherite_sword', 'wooden_shield', 'golden_apple', 'fire_charge', 'ice_crystal', 'blaze_core', 'trident', 'dragon_crystal', 'nether_star']
    .forEach(function (k) { POWER_ICON[k] = 'data/power/3d/' + k + '.png'; });
  /* Stage 4.1.20: ID Power lama -> identity sekarang. Dipakai HANYA untuk membaca data lama (save/localStorage pemain
     yang menyimpan Totem sebagai 'apple'); ID lama tidak dipakai lagi sebagai identity visual maupun di gameplay. */
  var LEGACY_POWER_ID = { apple: 'totem', potion: 'potion_odd' }; /* 'potion' (Ramuan 4-6) diganti Ramuan Ganjil/Genap: stok lama dibaca sebagai Ramuan Ganjil */
  var MAP_NAMES = { minecraft: 'World', nether: 'Nether' }; /* key map (src/gameplay/js/maps/*.js) -> nama tampil */
  function normalizePowerId(id) { return Object.prototype.hasOwnProperty.call(LEGACY_POWER_ID, id) ? LEGACY_POWER_ID[id] : id; }
  function powerup(gameKey, name, rarity, desc, extra) {
    return Object.assign({ id: gameKey, kind: 'powerup', gameKey: gameKey, name: name,
      rarity: rarity, price: null, desc: desc, starter: false, stackable: true, icon: POWER_ICON[gameKey] || null }, extra || {});
  }

  var ITEMS = [
    /* ---- Frame profil (Aksesori) ---- */
    frame('default', 'Kayu', 'common', 0,   'Frame kayu oak sederhana berhias daun hijau di sudutnya. Terpasang sejak awal.', 'frame-default.webp'),
    frame('stone',   'Batu',    'common', 150, 'Frame batu kokoh dengan debu batu yang sesekali beterbangan.', 'stone.webp'),
    frame('copper',  'Tembaga', 'rare',   350, 'Frame tembaga berkarat hijau dengan kilau tembaga yang lewat sesekali.', 'copper.webp'),
    frame('iron',    'Besi',    'rare',   500, 'Frame besi tempa ala ksatria dengan kilatan metalik.', 'iron.webp'),
    frame('gold',    'Emas', 'epic',   800, 'Frame emas kerajaan dengan permata biru dan kilau emas yang bergerak di pinggirannya.', 'frame-gold.webp', { featured: true }),
    frame('diamond', 'Berlian', 'epic', 1200, 'Frame kristal berlian dengan kilauan dan partikel kecil yang berhamburan.', 'diamond.webp'),
    frame('amethyst','Kecubung', 'epic', 1500, 'Frame kristal kecubung ungu yang berpendar dengan partikel arkana.', 'amethyst.webp'),
    frame('nether',  'Nether', 'epic', 2000, 'Frame batu nether dengan bara api dan asap tipis yang naik.', 'nether.webp'),
    frame('ender',   'Ender', 'legendary', 2500, 'Frame obsidian dimensi Ender; partikel ungu muncul dan menghilang di tepinya.', 'ender.webp'),
    frame('storm',   'Badai', 'legendary', 3000, 'Frame baja badai dengan petir yang menyambar di tepinya.', 'storm.webp'),
    frame('dragon',  'Naga', 'legendary', 4000, 'Frame sisik naga bertanduk dengan bara merah dan kilatan crimson.', 'dragon.webp'),
    frame('phoenix', 'Phoenix', 'legendary', 5500, 'Frame api phoenix bersayap; lidah api hidup dan bulu membara naik ke atas.', 'phoenix.webp'),
    frame('celestial','Surgawi', 'legendary', 7500, 'Frame surgawi bersayap dengan halo berputar, sinar emas, dan bintang berkilau.', 'celestial.webp'),
    frame('cosmic',  'Kosmik', 'legendary', 8000, 'Frame kosmik dengan bintang yang mengorbit dan nebula warna-warni yang bergerak.', 'cosmic.webp'),
    /* Frame hadiah Login 30 hari, diberikan di Hari 25 tiap putaran (BUKAN dijual; price/gems null = tidak muncul di Toko, tidak ada spoiler). Urutan = urutan pemberian di server:
       Hari 25 putaran ke-1 = Naga Api, ke-2 = Batu Tua, dst. (tabel _daily_frame_order di migrasi 202611390001; tests/daily-reward-30.test.js menjaganya sama).
       Gambar bergaya ilustrasi (bukan piksel) + efek aura dari frame-fx.js (tabel ART). */
    frame('nagaapi', 'Naga Api', 'legendary', null, 'Frame naga bertanduk bersisik gelap dengan api yang menyala di kakinya. Hadiah login 30 hari, tidak dijual.', 'nagaapi.webp', { source: 'event', group: 'Login' }),
    frame('batutua', 'Batu Tua', 'rare', null, 'Frame batu kuno yang retak dan berkarat di sudut-sudutnya. Hadiah login 30 hari, tidak dijual.', 'batutua.webp', { source: 'event', group: 'Login' }),
    frame('perunggu', 'Perunggu', 'rare', null, 'Frame perunggu berukir dengan hiasan klasik di atas dan bawahnya. Hadiah login 30 hari, tidak dijual.', 'perunggu.webp', { source: 'event', group: 'Login' }),
    frame('tembagaukir', 'Tembaga Ukir', 'rare', null, 'Frame tembaga jingga dengan ukiran spiral di sekeliling tepinya. Hadiah login 30 hari, tidak dijual.', 'tembagaukir.webp', { source: 'event', group: 'Login' }),
    frame('peraksayap', 'Perak Sayap', 'epic', null, 'Frame perak mengilap dengan lencana sayap kecil di puncaknya. Hadiah login 30 hari, tidak dijual.', 'peraksayap.webp', { source: 'event', group: 'Login' }),
    frame('emasrubi', 'Emas Rubi', 'epic', null, 'Frame emas murni bertatah rubi merah di puncak dan keempat sudutnya. Hadiah login 30 hari, tidak dijual.', 'emasrubi.webp', { source: 'event', group: 'Login' }),
    frame('kristalsafir', 'Kristal Safir', 'epic', null, 'Frame biru safir dengan kristal bercahaya di setiap sudutnya. Hadiah login 30 hari, tidak dijual.', 'kristalsafir.webp', { source: 'event', group: 'Login' }),
    frame('zamrudrambat', 'Zamrud Rambat', 'epic', null, 'Frame hijau dengan sulur dan daun yang merambat, permata zamrud di puncak. Hadiah login 30 hari, tidak dijual.', 'zamrudrambat.webp', { source: 'event', group: 'Login' }),
    frame('rubikerajaan', 'Rubi Kerajaan', 'epic', null, 'Frame merah berbingkai emas dengan hiasan sayap dan rubi kerajaan. Hadiah login 30 hari, tidak dijual.', 'rubikerajaan.webp', { source: 'event', group: 'Login' }),
    frame('batusenja', 'Batu Senja', 'epic', null, 'Frame batu ungu gelap seperti langit senja. Hadiah login 30 hari, tidak dijual.', 'batusenja.webp', { source: 'event', group: 'Login' }),
    frame('bintangsafir', 'Bintang Safir', 'legendary', null, 'Frame emas berukir dengan bintang safir bersayap di puncaknya. Hadiah login 30 hari, tidak dijual.', 'bintangsafir.webp', { source: 'event', group: 'Login' }),
    frame('hutanzamrud', 'Hutan Zamrud', 'legendary', null, 'Frame hutan penuh sulur rimbun dan permata zamrud. Hadiah login 30 hari, tidak dijual.', 'hutanzamrud.webp', { source: 'event', group: 'Login' }),
    frame('mahkotarubi', 'Mahkota Rubi', 'legendary', null, 'Frame mahkota emas merah dengan rubi besar yang berkilau. Hadiah login 30 hari, tidak dijual.', 'mahkotarubi.webp', { source: 'event', group: 'Login' }),
    frame('bayanganender', 'Bayangan Ungu', 'legendary', null, 'Frame batu ungu berduri yang memancarkan cahaya sihir. Hadiah login 30 hari, tidak dijual.', 'bayanganender.webp', { source: 'event', group: 'Login' }),
    frame('sayapsurgawi', 'Sayap Surgawi', 'legendary', null, 'Frame emas bersayap putih dengan bintang suci dan halo yang berputar. Hadiah login 30 hari, tidak dijual.', 'sayapsurgawi.webp', { source: 'event', group: 'Login' }),

    /* ---- Skin karakter ---- */
    skin('steve',    'Steve',    'Default',   'common', 0,   'Petualang blok klasik. Siap melangkah ke petak mana pun.'),
    skin('alex',     'Alex',     'Default',   'common', 0,   'Penjelajah lincah berambut oranye dengan jiwa petualang.'),
    skin('creeper',  'Creeper',  'Adventure', 'common', 0,   'Hijau, diam-diam, dan penuh kejutan di setiap giliran.'),
    skin('zombie',   'Zombie',   'Adventure', 'common', 0,   'Berjalan lambat tapi pantang menyerah sampai petak 100.'),
    skin('skeleton', 'Skeleton', 'Rare',      'rare',   300, 'Tulang-belulang pemanah dari gua gelap. Dingin dan tajam.'),
    skin('ender',    'Enderman', 'Epic',      'epic',   700, 'Makhluk tinggi dari dimensi lain dengan mata ungu menyala.', { featured: true }),
    /* Karakter duel PVP (rig prosedural src/renderers/duel-rigs.js, bukan palet CharacterData). Dipakai di Duel bila dipasang sebagai skin;
       di papan/lobby sementara tampil sebagai model dasar. previewImage/faceImage = gambar kartu (data/inventory/character/<key>/). */
    skin('shuri',    'Shuri',    'Duel',      'epic',   700, 'Pemanah lincah berbusur hijau. Di arena duel, panahnya menghujani lawan dari jauh.',
         { renderer: 'duel-rig', previewImage: 'data/inventory/character/shuri/preview.webp', faceImage: 'data/inventory/character/shuri/face.webp' }),
    skin('rajablok', 'Raja Blok', 'Duel',      'epic',   700, 'Ksatria bermahkota bermata merah dengan pedang menyala. Menebas lawan di arena duel.',
         { renderer: 'duel-rig', previewImage: 'data/inventory/character/rajablok/preview.webp', faceImage: 'data/inventory/character/rajablok/face.webp' }),

    /* ---- Skin dadu (Aksesori) ---- */
    /* legacyIds = metadata migrasi Tahap 3 (ID lama yang dipetakan eksplisit ke ID canonical ini).
       ID legacy yang tidak tercantum di sini adalah UNMAPPED (lihat DATA_MIGRATION.md). */
    dice('klasik',   'Klasik',   'common',    0,   'Dadu putih sederhana yang tidak pernah ketinggalan zaman.',
         { bg: '#ffffff', pip: '#1b2a3b', edge: '#1b2a3b' }, { legacyIds: ['standard'] }),
    dice('rumput',   'Rumput',   'common',    100, 'Dadu hijau segar bergaya blok rumput.',
         { bg: '#5fae3e', pip: '#1f4a12', edge: '#2c5a1c' }),
    dice('tnt',      'TNT',      'rare',      200, 'Dadu merah meledak-ledak. Semoga angkanya ikut meledak!',
         { bg: '#d63a2a', pip: '#ffffff', edge: '#4a0d07' }),
    /* Koleksi 20 dadu Dragon Roll (dragon-roll-dice). Data visual dari DiceCatalog.js: art.bg/accent/pip = warna material & titik,
       tier = Effect Tier 1-7 (rarity visual; TIDAK memengaruhi peluang angka dadu), collection/materialName = metadata katalog.
       rarity UI tetap 4 tingkat: tier 1-2 -> common, 3 -> rare, 4 -> epic, 5-7 -> legendary. Harga & kepemilikan dibaca SERVER (item_catalog). */
    dice('wood', 'Wood', 'common', 100, 'Dadu kayu oak hangat dengan serat alami. Serpihan kayu berhamburan saat mendarat.',
         { bg: '#8b5a2b', accent: '#5e3a18', pip: '#2b1a0c', edge: '#3f2913' }, { tier: 1, collection: 'basic', materialName: 'Oak Wood' }),
    dice('stone', 'Stone', 'common', 100, 'Dadu batu padat dan kokoh. Mendarat dengan kepulan debu batu.',
         { bg: '#7d7d80', accent: '#55555a', pip: '#26262a', edge: '#38383a' }, { tier: 1, collection: 'basic', materialName: 'Stone' }),
    dice('copper', 'Copper', 'common', 150, 'Dadu tembaga berkilau jingga yang memercikkan listrik kecil.',
         { bg: '#c4733a', accent: '#e8a36a', pip: '#3a1a08', edge: '#58341a' }, { tier: 2, collection: 'basic', materialName: 'Copper' }),
    dice('iron', 'Iron', 'common', 200, 'Dadu besi tempa yang berdenting dan memercikkan bunga api.',
         { bg: '#b4b8be', accent: '#e4e7eb', pip: '#23262c', edge: '#515356' }, { tier: 2, collection: 'basic', materialName: 'Iron' }),
    dice('emas', 'Emas', 'legendary', 900, 'Dadu emas berkilau untuk pemain yang percaya diri.',
         { bg: '#eab72a', accent: '#fff0a0', pip: '#5a3d00', edge: '#695213' }, { featured: true, legacyIds: ['emas'], tier: 3, collection: 'basic', materialName: 'Gold Block' }),
    dice('diamond', 'Diamond', 'epic', 450, 'Dadu kristal berlian yang pecah menjadi serpihan berkilau saat mendarat.',
         { bg: '#3fdcd8', accent: '#c4f8ff', pip: '#08414d', edge: '#1c6361' }, { tier: 4, collection: 'mineral', materialName: 'Diamond' }),
    dice('emerald', 'Emerald', 'epic', 450, 'Dadu zamrud hijau yang memancarkan gelombang energi saat mendarat.',
         { bg: '#16a34a', accent: '#8dffb8', pip: '#03280f', edge: '#0a4921' }, { tier: 4, collection: 'mineral', materialName: 'Emerald' }),
    dice('lapis', 'Lapis', 'rare', 250, 'Dadu lapis lazuli biru pekat dengan bintik emas dan cincin cahaya.',
         { bg: '#1d3a9e', accent: '#0f2266', pip: '#e8d27a', edge: '#0d1a47' }, { tier: 3, collection: 'mineral', materialName: 'Lapis Lazuli' }),
    dice('amethyst', 'Amethyst', 'epic', 450, 'Dadu kecubung ungu yang beresonansi dengan serpihan kristal.',
         { bg: '#8a4fd8', accent: '#e0baff', pip: '#2a0f4a', edge: '#3e2461' }, { tier: 4, collection: 'mineral', materialName: 'Amethyst' }),
    dice('redstone', 'Redstone', 'epic', 500, 'Dadu redstone yang menyala; titiknya berpendar dan menyetrum saat mendarat.',
         { bg: '#6a0d0d', accent: '#ff2a2a', pip: '#ff3a3a', edge: '#300606' }, { tier: 4, collection: 'mineral', materialName: 'Redstone' }),
    dice('obsidian', 'Obsidian', 'epic', 500, 'Dadu obsidian gelap dengan urat ungu dan titik berpendar.',
         { bg: '#120c1e', accent: '#7a3cff', pip: '#b98cff', edge: '#08050e' }, { tier: 4, collection: 'elemental', materialName: 'Obsidian' }),
    dice('magma', 'Magma', 'legendary', 900, 'Dadu magma membara dengan percikan lava dan bara yang naik.',
         { bg: '#1a0d0a', accent: '#ff5a10', pip: '#ffb040', edge: '#0c0605' }, { tier: 5, collection: 'elemental', materialName: 'Magma Block' }),
    dice('frost', 'Frost', 'legendary', 900, 'Dadu es padat yang memancarkan kabut dingin dan ledakan es.',
         { bg: '#9fd8ff', accent: '#ffffff', pip: '#0c3a66', edge: '#486173' }, { tier: 5, collection: 'elemental', materialName: 'Packed Ice' }),
    dice('prismarine', 'Prismarine', 'legendary', 900, 'Dadu prismarine laut dengan gelembung dan cipratan air.',
         { bg: '#2ab8a8', accent: '#1f8a78', pip: '#05302c', edge: '#13534c' }, { tier: 5, collection: 'elemental', materialName: 'Prismarine' }),
    dice('quartz', 'Quartz', 'legendary', 900, 'Dadu kuarsa nether bening yang memantulkan kilau merah muda.',
         { bg: '#f4eeee', accent: '#f0a8c0', pip: '#5a2a3a', edge: '#6e6b6b' }, { tier: 5, collection: 'elemental', materialName: 'Nether Quartz' }),
    dice('void', 'Void', 'legendary', 1800, 'Dadu crying obsidian yang membuka portal pusaran saat mendarat.',
         { bg: '#0a0614', accent: '#9a3cff', pip: '#d8a8ff', edge: '#050309' }, { tier: 6, collection: 'mythical', materialName: 'Crying Obsidian' }),
    dice('netherite', 'Netherite', 'legendary', 1800, 'Dadu netherite super berat; pendaratannya mengguncang layar.',
         { bg: '#2e2a2c', accent: '#8a6a4a', pip: '#c8905a', edge: '#151314' }, { tier: 6, collection: 'mythical', materialName: 'Netherite' }),
    dice('sculk', 'Sculk', 'legendary', 1800, 'Dadu sculk biru menyala yang memancarkan gelombang sonik.',
         { bg: '#0a1f3a', accent: '#22d3ee', pip: '#7af0ff', edge: '#050e1a' }, { tier: 6, collection: 'mythical', materialName: 'Sculk' }),
    dice('ender', 'Ender', 'legendary', 1800, 'Dadu mutiara Ender yang berteleportasi dengan bintang ungu.',
         { bg: '#1c0a3a', accent: '#e020c8', pip: '#ff7af0', edge: '#0d051a' }, { tier: 6, collection: 'mythical', materialName: 'Ender Pearl' }),
    dice('dragon', 'Dragon', 'legendary', 3500, 'Dadu esensi naga tertinggi: sisik gelap, api, dan ledakan naga saat mendarat.',
         { bg: '#0c0508', accent: '#e01830', pip: '#ff5a40', edge: '#050204' }, { tier: 7, collection: 'mythical', materialName: 'Dragon Essence' }),
    dice('matrix', 'Matrix Epik', 'epic', 30000, 'Dadu Epik hijau neon: hujan kode Matrix, sirkuit menyala, dan ledakan data saat mendarat.',
         { bg: '#04140a', accent: '#22ff66', pip: '#b6ffcf', edge: '#020a05' }, { tier: 4, collection: 'mythical', materialName: 'Matrix Code' }),

    /* ---- Tema papan (Lainnya) ---- */
    theme('minecraft', 'World', 'common', 0,   'Padang rumput blok bergaya klasik.',
          { skyTop: '#6EC6FF', skyBot: '#E6F7FF', a: '#5FAE3E', b: '#8A5B33' }),
    theme('nether',    'Nether',    'epic',   600, 'Dunia api dan batu merah yang berbahaya.',
          { skyTop: '#2a0606', skyBot: '#8a2410', a: '#8A2B2B', b: '#3A0D0D' }, { featured: true }),

    /* ---- Power-Up (Tahap 3.1) ----
       Metadata & efek = hasil audit gameplay.html (PUN + usePU), TIDAK diarang:
       sword  -> serang musuh di petak yang sama, mundur 2 (tanpa p.bonus)      feather -> p.extra=true (giliran tambahan)
       tnt    -> pemain terdepan mundur 6 (teleport)    totem   -> p.shield=true (kebal 1 ular/mob; dulu ID 'apple', effect TIDAK berubah)
       potion_odd/potion_even -> p.odd/p.even=true (dadu berikutnya ganjil/genap)   grass -> tukar posisi dgn pemain terdepan
       Pemakaian & pengurangan quantity tetap di gameplay (p.pu); integrasi PlayerData menyusul. */
    /* TAKEDOWN sementara: off:true = tidak tampil di halaman Power/Room, tidak dipilih, tidak dipakai CPU/pemain. Data tetap utuh (lihat offNote). */
    powerup('sword',   'Iron Sword', 'common', 'Serang musuh di petak yang sama, ia mundur 2.', { price: 120, off: true, offNote: "DITURUNKAN SEMENTARA (takedown): cukup satu pedang (Diamond Sword); Iron Sword akan diganti item lain. JANGAN DIHAPUS: ID 'sword', baris server, stok pemain, model 3D, ikon, aturan (PUN/PUR) dan efek tetap ada." }),
    powerup('feather', 'Feather',    'common', 'Giliran tambahan sekali lempar.', { price: 80 }),
    powerup('tnt',     'TNT',        'common', 'Jebakan: pasang di petak 1–6 di depanmu. Musuh yang mendarat di sana (dan 1 petak sekitarnya) mundur 6 petak.', { price: 150 }),
    powerup('totem',   'Totem',      'common', 'Saat kena ular, mob jahat, atau serangan Power dari pemain lain, kamu bisa memilih memakai Totem untuk menahannya.', { price: 200 }),
    powerup('potion_odd',  'Ramuan Ganjil', 'common', 'Dadu berikutnya selalu ganjil: 1, 3, atau 5.', { price: 60 }),
    powerup('potion_even', 'Ramuan Genap',  'common', 'Dadu berikutnya selalu genap: 2, 4, atau 6.', { price: 60 }),
    powerup('grass',   'Ender Pearl','common', 'Tukar posisi dengan pemain terdepan.', { price: 100 }),
    /* maps: ['minecraft'|'nether'] = Power HANYA boleh dibawa/dipakai di map itu (tanpa 'maps' = semua map). Tidak boleh dipilih di Room dan ditolak di gameplay; stok pemain TIDAK berkurang. */
    /* Batch 2-3 (aturan: src/gameplay/js/config.js C.PUR). Rarity UI 4 tingkat: uncommon -> common, mythic -> legendary. */
    powerup('diamond_sword',   'Diamond Sword',   'rare',      'Musuh dalam jarak 2 petak mundur 3 petak.', { price: 250 }),
    powerup('netherite_sword', 'Netherite Sword', 'epic',      'Musuh dalam jarak 4 petak mundur 5 petak.', { price: 450, off: true, offNote: "DITURUNKAN SEMENTARA (takedown): cukup satu pedang (Diamond Sword); Netherite Sword akan diganti item lain. JANGAN DIHAPUS: ID, baris server, stok pemain, model 3D, ikon, aturan (PUN/PUR) dan efek tetap ada." }),
    powerup('wooden_shield',   'Wooden Shield',   'common',    'Menahan 1 serangan Power dari pemain lain secara otomatis.', { price: 90, maps: ['minecraft'] }),
    powerup('golden_apple',    'Golden Apple',    'rare',      'Dadu berikutnya mendapat bonus +3 petak.', { price: 200, maps: ['minecraft'] }),
    powerup('fire_charge',     'Fire Charge',     'common',    'Jebakan api: pasang di petak 1–6 di depanmu. Musuh yang mendarat di sana mundur 3 petak.', { price: 120, maps: ['nether'] }),
    powerup('ice_crystal',     'Ice Crystal',     'rare',      'Pemain terdepan membeku dan melewatkan giliran berikutnya.', { price: 250, maps: ['minecraft'] }),
    powerup('blaze_core',      'Blaze Core',      'epic',      'Jebakan ledakan: pasang di petak 1–6 di depanmu. Musuh yang mendarat di sana (dan 2 petak sekitarnya) mundur 2 petak.', { price: 400, maps: ['nether'] }),
    powerup('trident',         'Trident',         'legendary', 'Pemain terdepan mundur 4 petak dan kamu maju 2 petak.', { price: 600 }),
    powerup('dragon_crystal',  'Dragon Crystal',  'legendary', 'Meluncur ke Tangga terdekat di depanmu; bila tidak ada, maju 6 petak.', { price: 800 }),
    powerup('nether_star',     'Nether Star',     'legendary', 'Semua musuh mundur 3 petak dan kamu mendapat giliran tambahan.', { price: 1000 })
  ];


  /* ---- Gear karakter builder (Blocky Character System) ----
     Bagian tubuh/baju/aksesori yang bisa dikombinasikan bebas. ID = 'gear.<bagian>.<kunci>' (kunci = id di builder).
     slot item = 'g.<bagian>' (satu item per bagian) atau 'g.acc.<kunci>' (aksesori: boleh banyak, satu slot per aksesori).
     source: 'starter' (gratis, dimiliki sejak awal) | 'shop' (dibeli dengan koin; HARGA ASLI ADA DI SERVER: tabel item_catalog,
     disalin lewat tools/wallet/gen-item-seed.js) | 'quest' | 'event' (price null: tidak dijual; diberikan server).
     g = 'm' | 'f' | null (null = semua gender). Mata, rambut, warna kulit & pewarna adalah dasar penampilan, bukan item dagangan.
     Belum ada di builder (SENGAJA dilewati): trail, spawn_effect, idle_animation, bundle. (Aura = kind 'aura', lihat AURAS.) */
  var GEAR_SLOTS = [
    { key: 'eyes', label: 'Mata' }, { key: 'hair', label: 'Rambut' },
    { key: 'top', label: 'Baju' }, { key: 'legs', label: 'Celana' }, { key: 'boots', label: 'Sepatu' },
    { key: 'helm', label: 'Kepala' }, { key: 'chest', label: 'Zirah' }, { key: 'shoulder', label: 'Bahu' },
    { key: 'cape', label: 'Punggung' }, { key: 'weapon', label: 'Tangan' }, { key: 'acc', label: 'Aksesori' }
  ];
  var GEAR_RARITY_BY_PRICE = function (p) { return p <= 150 ? 'common' : p <= 400 ? 'rare' : p <= 800 ? 'epic' : 'legendary'; };
  function gear(part, key, name, price, g, extra) {
    var label = GEAR_SLOTS.filter(function (x) { return x.key === part; })[0].label;
    return Object.assign({ id: 'gear.' + part + '.' + key, kind: 'gear', gameKey: key, part: part, name: name,
      rarity: GEAR_RARITY_BY_PRICE(price), price: price, desc: name + ' untuk bagian ' + label + ' karakter.',
      starter: price === 0, source: price === 0 ? 'starter' : 'shop', g: g || null,
      slot: part === 'acc' ? 'g.acc.' + key : 'g.' + part }, extra || {});
  }
  var GEAR = [
    /* top */
    gear('top', 'tee', 'Kaus', 0),
    gear('top', 'blouse', 'Blus', 0, 'f'),
    gear('top', 'tunic', 'Tunik', 120),
    gear('top', 'overall', 'Overall', 150),
    gear('top', 'vest', 'Kemeja Tali', 150),
    gear('top', 'coat', 'Jas', 400, 'm'),
    gear('top', 'robe', 'Jubah Sihir', 350),
    gear('top', 'dress', 'Gaun', 300, 'f'),
    gear('top', 'sundress', 'Terusan', 200, 'f'),
    gear('top', 'cardigan', 'Kardigan', 200, 'f'),
    /* legs */
    gear('legs', 'pants', 'Celana', 0),
    gear('legs', 'skirt', 'Rok Mini', 0, 'f'),
    gear('legs', 'bare', 'Kaki Polos', 0),
    gear('legs', 'shorts', 'Pendek', 80),
    gear('legs', 'formal', 'Formal', 250, 'm'),
    gear('legs', 'tights', 'Stoking', 100, 'f'),
    gear('legs', 'lskirt', 'Rok Panjang', 150, 'f'),
    /* boots */
    gear('boots', 'shoes', 'Sepatu', 0),
    gear('boots', 'mary', 'Mary Jane', 0, 'f'),
    gear('boots', 'none', 'Telapak', 0),
    gear('boots', 'cloth', 'Sepatu Kain', 60),
    gear('boots', 'sandal', 'Sandal', 60),
    gear('boots', 'tall', 'Bot Tinggi', 120),
    gear('boots', 'flat', 'Sepatu Flat', 80, 'f'),
    gear('boots', 'knee', 'Bot Lutut', 150, 'f'),
    /* helm */
    gear('helm', 'knight', 'Helm Baja', 400),
    gear('helm', 'wizard', 'Topi Sihir', 300),
    gear('helm', 'straw', 'Topi Jerami', 120),
    gear('helm', 'crown', 'Mahkota', 900),
    gear('helm', 'ribbon', 'Pita Besar', 150, 'f'),
    gear('helm', 'tiara', 'Tiara', 600, 'f'),
    gear('helm', 'flowers', 'Mahkota Bunga', 250, 'f'),
    gear('helm', 'beret', 'Baret', 150, 'f'),
    /* chest */
    gear('chest', 'plate', 'Zirah Baja', 700),
    gear('chest', 'leather', 'Zirah Kulit', 350),
    gear('chest', 'valk', 'Zirah Valkyrie', 800, 'f'),
    gear('chest', 'bodice', 'Korset Kulit', 300, 'f'),
    /* shoulder */
    gear('shoulder', 'pad', 'Bahu Baja', 350),
    gear('shoulder', 'spiked', 'Bahu Duri', 450, 'm'),
    gear('shoulder', 'leather', 'Bahu Kulit', 200),
    gear('shoulder', 'ruffle', 'Bahu Renda', 250, 'f'),
    gear('shoulder', 'gem', 'Bahu Permata', 500, 'f'),
    /* cape */
    gear('cape', 'short', 'Jubah Pendek', 250),
    gear('cape', 'long', 'Jubah Panjang', 400),
    gear('cape', 'wings', 'Sayap Peri', 900, 'f'),
    /* weapon */
    gear('weapon', 'sword', 'Pedang', 300),
    gear('weapon', 'staff', 'Tongkat', 350),
    gear('weapon', 'axe', 'Kapak', 450, 'm'),
    gear('weapon', 'wand', 'Tongkat Peri', 300, 'f'),
    gear('weapon', 'rapier', 'Rapier', 450, 'f'),
    gear('weapon', 'parasol', 'Payung', 200, 'f'),
    /* acc */
    gear('acc', 'belt', 'Sabuk', 80),
    gear('acc', 'scarf', 'Syal', 100),
    gear('acc', 'gloves', 'Sarung Tangan', 100),
    gear('acc', 'glasses', 'Kacamata Bulat', 120),
    gear('acc', 'pack', 'Ransel', 150),
    gear('acc', 'goggles', 'Kacamata', 200),
    gear('acc', 'beard', 'Jenggot', 100, 'm'),
    gear('acc', 'mustache', 'Kumis', 80, 'm'),
    gear('acc', 'bow', 'Pita Rambut', 80, 'f'),
    gear('acc', 'earrings', 'Anting', 150, 'f'),
    gear('acc', 'necklace', 'Kalung', 200, 'f'),
    gear('acc', 'purse', 'Tas Selempang', 150, 'f')
  ];
  ITEMS = ITEMS.concat(GEAR);

  /* ---- Set PVP: Ksatria Mahkota, Ksatria Rival (referensi/pvp/Ksatria Mahkota PVP.html), Raja Blok & Shuri ----
     Tiap set = wajah (eyes) + rambut + baju + celana + sepatu + mahkota + zirah + bahu + jubah + pedang. TIDAK dijual (price null,
     source 'event'): dibuka server lewat kemenangan PVP (tabel pvp_unlocks, RPC claim_pvp_unlocks). `unlock.wins` hanya info UI;
     angka asli ada di server (supabase/migrations/202611350001_pvp_knight_gear.sql). Ubah keduanya bersamaan. */
  var PVP_SETS = [
    { key: 'mahkota', wins: 10, label: 'Ksatria Mahkota', items: [
      ['eyes', 'Mata Ksatria'], ['hair', 'Rambut Putih Ksatria'], ['top', 'Tunik Ksatria'], ['legs', 'Pelindung Kaki Ksatria'],
      ['boots', 'Bot Ksatria'], ['helm', 'Mahkota Emas'], ['chest', 'Zirah Ksatria'], ['shoulder', 'Bahu Ksatria'],
      ['cape', 'Jubah Ksatria Merah'], ['weapon', 'Pedang Emas']] },
    { key: 'rival', wins: 20, label: 'Ksatria Rival', items: [
      ['eyes', 'Mata Rival'], ['hair', 'Rambut Rival'], ['top', 'Tunik Rival'], ['legs', 'Pelindung Kaki Rival'],
      ['boots', 'Bot Rival'], ['helm', 'Mahkota Rival'], ['chest', 'Zirah Rival'], ['shoulder', 'Bahu Rival'],
      ['cape', 'Jubah Rival'], ['weapon', 'Pedang Rival']] },
    /* Karakter duel (rig prosedural src/renderers/duel-rigs.js). Angka wins di sini = info UI; server: supabase/migrations/202612030001_pvp_duel_gear.sql */
    { key: 'rajablok', wins: 40, label: 'Raja Blok', items: [
      ['eyes', 'Mata Raja Blok'], ['hair', 'Rambut Raja Blok'], ['top', 'Tunik Raja Blok'], ['legs', 'Pelindung Kaki Raja Blok'],
      ['boots', 'Bot Raja Blok'], ['helm', 'Mahkota Raja Blok'], ['chest', 'Zirah Raja Blok'], ['shoulder', 'Bahu Raja Blok'],
      ['cape', 'Jubah Raja Blok'], ['weapon', 'Pedang Cahaya']] },
    { key: 'shuri', wins: 30, label: 'Shuri', items: [
      ['eyes', 'Mata Shuri'], ['hair', 'Rambut Pirang Shuri'], ['top', 'Tunik Hutan Shuri'], ['legs', 'Celana Pemanah Shuri'],
      ['boots', 'Bot Pemanah Shuri'], ['helm', 'Ikat Kepala Shuri'], ['chest', 'Rompi & Syal Shuri'], ['shoulder', 'Bahu Pemanah Shuri'],
      ['cape', 'Quiver & Jubah Shuri'], ['weapon', 'Busur Hijau Shuri']] }
  ];
  var PVP_GEAR = [];
  PVP_SETS.forEach(function (set) {
    set.items.forEach(function (it) {
      PVP_GEAR.push(gear(it[0], set.key, it[1], null, null, {
        rarity: 'legendary', price: null, starter: false, source: 'event', group: 'PVP',
        desc: it[1] + ' — bagian set ' + set.label + '. Dibuka dengan memenangkan ' + set.wins + ' PVP Clash.',
        unlock: { type: 'pvp', wins: set.wins, set: set.key }
      }));
    });
  });
  ITEMS = ITEMS.concat(PVP_GEAR);

  /* ---- Aura karakter (kategori Efek) ----
     Efek visual di src/renderers/aura-fx.js (id aura = gameKey). Dibeli dengan koin lewat server (item_catalog), dipakai satu per
     karakter; slot 'aura' OPSIONAL (boleh kosong, lihat optionalSlots). Harga = usulan per rarity (T1 300 ... T7 10000);
     ubah di sini lalu: node tools/wallet/gen-item-seed.js --write dan terapkan ulang migrasi aura. colors = 3 warna untuk thumbnail. */
  function aura(gameKey, name, rarity, price, theme, colors) {
    return { id: 'aura.' + gameKey, kind: 'aura', gameKey: gameKey, name: name, rarity: rarity, price: price,
      desc: theme + '. Aura mengikuti karakter saat berjalan, melompat, dan mendarat.', starter: false, colors: colors };
  }
  var AURAS = [
    aura('nature', 'Nature Aura', 'common', 300, 'Nature / Forest', ['#4caf50', '#8bc34a', '#7a5230']),
    aura('stone', 'Stone Aura', 'common', 300, 'Stone / Mountain', ['#9a9ea6', '#ffffff', '#c0c4cc']),
    aura('flame', 'Flame Aura', 'uncommon', 600, 'Fire', ['#ff3a1a', '#ff7a18', '#ffd24a']),
    aura('frost', 'Frost Aura', 'uncommon', 600, 'Ice', ['#9fe4ff', '#ffffff', '#5ac8ff']),
    aura('electric', 'Electric Aura', 'rare', 1000, 'Lightning', ['#ffe94a', '#ffffff', '#5ac8ff']),
    aura('emerald', 'Emerald Aura', 'rare', 1000, 'Emerald', ['#1fd16a', '#c6ff5a', '#ffffff']),
    aura('ender', 'Ender Aura', 'epic', 1800, 'Enderman / End Dimension', ['#c24cff', '#ff40d8', '#14041f']),
    aura('nether', 'Nether Aura', 'epic', 1800, 'Nether', ['#ff3a1a', '#ff7a18', '#1a0505']),
    aura('amethyst', 'Amethyst Aura', 'epic', 1800, 'Amethyst Geode', ['#b266ff', '#d8b4ff', '#ff9ae6']),
    aura('ocean', 'Ocean Aura', 'epic', 1800, 'Ocean / Prismarine', ['#27d8e6', '#8ff6ff', '#1a6fb8']),
    aura('solar', 'Solar Aura', 'legendary', 3500, 'Sun / Solar Energy', ['#ffd24a', '#fff7c8', '#ffffff']),
    aura('shadow', 'Shadow Aura', 'legendary', 3500, 'Dark Dimension', ['#0a0510', '#5a1a8a', '#c0182c']),
    aura('sculk', 'Sculk Aura', 'legendary', 3500, 'Deep Dark / Sculk', ['#27e6ff', '#0a2a5a', '#1a5fbf']),
    aura('dragon', 'Dragon Aura', 'mythic', 6500, 'Ender Dragon', ['#ff2a3a', '#7a2aa8', '#0a0510']),
    aura('celestial', 'Celestial Aura', 'divine', 10000, 'Divine / Cosmic', ['#fff2b0', '#ffffff', '#7fe6ff'])
  ];
  ITEMS = ITEMS.concat(AURAS);

  /* ---- Pet (kategori Lainnya) ----
     7 pet, satu per tier (T1 Common ... T7 Divine). Dibeli lewat server (item_catalog + buy_item, koin untuk T1-T4, emerald untuk T5-T7),
     dipakai satu per pemain; slot 'pet' OPSIONAL (boleh kosong, lihat optionalSlots) dan tersimpan di player_appearance.equipped['pet']
     seperti aura. id pet = gameKey = id di supabase/pet_catalog.sql (tabel metadata + skill). Harga di TIER_PRICE di bawah (bukan di sini).
     colors = 3 warna palet untuk thumbnail; accent = warna aksen pet. */
  function pet(gameKey, name, rarity, tier, role, accent, colors, desc, image) {
    return { id: 'pet.' + gameKey, kind: 'pet', gameKey: gameKey, name: name, rarity: rarity, tier: tier, role: role,
      price: null, desc: desc, starter: false, accent: accent, colors: colors, image: image };
  }
  var PETS = [
    pet('forest_pup', 'Forest Pup', 'common', 1, 'Pengendus', '#6fd05a', ['#b8803f', '#f0dcb0', '#3fa04a'],
      'Anak anjing hutan dengan kalung papan kayu. Gerakannya sederhana: bernapas, mengibas ekor, berkedip.', 'data/inventory/pet/items/forest_pup/forest-pup.webp'),
    pet('copper_golem', 'Copper Golem', 'uncommon', 2, 'Pelindung', '#ff9a30', ['#c8703a', '#3fbf9f', '#ffb040'],
      'Golem tembaga dengan bercak karat hijau, panel pengukur di dada, dan roda gigi di punggung.', 'data/inventory/pet/items/copper_golem/copper-golem.webp'),
    pet('crystal_axolotl', 'Crystal Axolotl', 'rare', 3, 'Penyembuh', '#40e8f4', ['#8fe8f2', '#d8fbff', '#ff9ad8'],
      'Axolotl berwarna es dengan kristal tumbuh di punggung dan permata di dahi. Mengambang pelan di atas panggung.', 'data/inventory/pet/items/crystal_axolotl/crystal-axolotl.webp'),
    pet('arcane_owl', 'Arcane Owl', 'epic', 4, 'Peramal', '#b46af0', ['#6a4a7a', '#b46af0', '#ffd24a'],
      'Burung hantu bertengger di gugus amethyst. Dua cincin rune berputar berlawanan di belakang kepalanya.', 'data/inventory/pet/items/arcane_owl/arcane-owl.webp'),
    pet('storm_wolf', 'Storm Wolf', 'legendary', 5, 'Penyerang', '#7fd0ff', ['#5a6a8a', '#e8f4ff', '#7fd0ff'],
      'Serigala baja dengan surai duri petir. Awan badai di atasnya menyambar tanah dan surainya secara acak.', 'data/inventory/pet/items/storm_wolf/storm-wolf.webp'),
    pet('inferno_dragon', 'Inferno Dragon', 'mythic', 6, 'Pembakar Ular', '#ff4a3a', ['#1b0a10', '#a0182c', '#ff7a18'],
      'Naga obsidian dengan retakan lava di dada. Setiap beberapa detik rahangnya terbuka dan menyemburkan api.', 'data/inventory/pet/items/inferno_dragon/inferno-dragon.webp'),
    pet('celestial_kitsune', 'Celestial Kitsune', 'divine', 7, 'Pengubah Takdir', '#ffe08a', ['#fdfbf4', '#ffcf4a', '#6ae8ff'],
      'Rubah sembilan ekor melayang di atas lingkaran sihir. Ekornya besar, berbulu tebal, mengembang seperti kipas dan berujung bintang.', 'data/inventory/pet/items/celestial_kitsune/celestial-kitsune.webp')
  ];
  ITEMS = ITEMS.concat(PETS);

  /* ===== HARGA TIER (Fase 3 ekonomi) — satu-satunya tempat harga koleksi bertingkat (dadu, frame, aura, pet).
     Harga naik tiap tier (koin curam di T3-T4, emerald T5-T7 = target jangka panjang). Tier bawah = koin; tier atas = EMERALD saja (gems).
     Aturan: harga emerald tier pertama >= nilai koin tier koin terakhir / 50 (kurs seragam 50 koin per emerald),
     supaya tidak ada jalan pintas menukar koin -> emerald -> item. Ubah angka di sini, lalu:
       node tools/wallet/gen-item-seed.js --write   (dan terapkan ulang migrasi fase 3).
     Format: id -> [koin, emerald]; salah satunya null. */
  var TIER_PRICE = {
    /* Dadu: T1 500, T2 1.500, T3 9.000, T4 30.000 koin; T5 600, T6 1.500, T7 3.000 emerald */
    'dice.wood': [500, null], 'dice.stone': [500, null], 'dice.rumput': [500, null],
    'dice.copper': [1500, null], 'dice.iron': [1500, null], 'dice.tnt': [1500, null],
    'dice.lapis': [9000, null], 'dice.emas': [9000, null],
    'dice.diamond': [30000, null], 'dice.emerald': [30000, null], 'dice.amethyst': [30000, null], 'dice.redstone': [30000, null], 'dice.obsidian': [30000, null], 'dice.matrix': [30000, null],
    'dice.magma': [null, 600], 'dice.frost': [null, 600], 'dice.prismarine': [null, 600], 'dice.quartz': [null, 600],
    'dice.void': [null, 1500], 'dice.netherite': [null, 1500], 'dice.sculk': [null, 1500], 'dice.ender': [null, 1500],
    'dice.dragon': [null, 3000],
    /* Frame: 500 / 1.500 / 2.500 / 6.000 / 9.000 / 12.000 / 20.000 koin; lalu 450 / 600 / 800 / 1.100 / 1.500 / 2.000 emerald */
    'frame.stone': [500, null], 'frame.copper': [1500, null], 'frame.iron': [2500, null], 'frame.gold': [6000, null],
    'frame.diamond': [9000, null], 'frame.amethyst': [12000, null], 'frame.nether': [20000, null],
    'frame.ender': [null, 450], 'frame.storm': [null, 600], 'frame.dragon': [null, 800],
    'frame.phoenix': [null, 1100], 'frame.celestial': [null, 1500], 'frame.cosmic': [null, 2000],
    /* Aura: 600 / 2.000 / 5.000 / 15.000 koin; lalu 500 / 1.500 / 3.000 emerald */
    'aura.nature': [600, null], 'aura.stone': [600, null], 'aura.flame': [2000, null], 'aura.frost': [2000, null],
    'aura.electric': [5000, null], 'aura.emerald': [5000, null],
    'aura.ender': [15000, null], 'aura.nether': [15000, null], 'aura.amethyst': [15000, null], 'aura.ocean': [15000, null],
    'aura.solar': [null, 500], 'aura.shadow': [null, 500], 'aura.sculk': [null, 500],
    'aura.dragon': [null, 1500], 'aura.celestial': [null, 3000],
    /* Pet: 3.000 / 9.000 / 25.000 / 60.000 koin; lalu 1.500 / 3.000 / 6.000 emerald (sama dengan supabase/pet_catalog.sql; pet memberi skill, jadi lebih mahal dari kosmetik) */
    'pet.forest_pup': [3000, null], 'pet.copper_golem': [9000, null], 'pet.crystal_axolotl': [25000, null], 'pet.arcane_owl': [60000, null],
    'pet.storm_wolf': [null, 1500], 'pet.inferno_dragon': [null, 3000], 'pet.celestial_kitsune': [null, 6000]
  };
  ITEMS.forEach(function (it) {
    var t = TIER_PRICE[it.id];
    if (!t) { it.gems = null; return; }
    it.price = t[0]; it.gems = t[1];
  });

  /* Metadata Character/Frame/Aura/Pet/Dice/Power diadopsi dari Registry hanya jika semua manifest kategori cocok.
     Tanpa rantai Registry lengkap, builder legacy di atas tetap menjadi fallback; tes paritas menjaga hasil katalog sama. */
  function skinFromManifest(m) {
    var extra = { starter: !!m.starter, gems: m.gems == null ? null : m.gems };
    if (m.featured) extra.featured = true;
    if (m.visual && m.visual.renderer === 'duel-rig') { extra.renderer = 'duel-rig'; extra.previewImage = m.assets.previewImage; extra.faceImage = m.assets.faceImage; }
    return skin(m.gameKey, m.name, m.group, m.rarity, m.price, m.desc, extra);
  }
  function frameFromManifest(m) {
    var it = { id: m.id, kind: 'frame', gameKey: m.gameKey, name: m.name, rarity: m.rarity, price: m.price == null ? null : m.price,
      desc: m.desc, starter: !!m.starter, image: m.assets.image, gems: m.gems == null ? null : m.gems };
    if (m.featured) it.featured = true;
    if (m.source) it.source = m.source;   /* frame hadiah (mis. Setia: 'event') tidak dijual */
    if (m.group) it.group = m.group;
    return it;
  }
  function petFromManifest(m) {
    return { id: m.id, kind: 'pet', gameKey: m.gameKey, name: m.name, rarity: m.rarity, tier: m.tier, role: m.role, price: m.price == null ? null : m.price,
      desc: m.desc, starter: !!m.starter, accent: m.visual.accent, colors: m.visual.colors.slice(), image: m.assets.image, gems: m.gems == null ? null : m.gems };
  }
  function auraFromManifest(m) {
    return { id: m.id, kind: 'aura', gameKey: m.gameKey, name: m.name, rarity: m.rarity, price: m.price == null ? null : m.price,
      desc: m.desc, starter: !!m.starter, colors: m.visual.colors.slice(), gems: m.gems == null ? null : m.gems };
  }
  /* Stage 5: Dice. Bentuk item = persis hasil dice(...) + TIER_PRICE (art{bg,accent?,pip,edge}, tier/collection/materialName/featured/legacyIds hanya bila ada).
     Harga/gems dari manifest = nilai TIER_PRICE; server tetap otoritas transaksi, saldo, kepemilikan. Kepemilikan & equip tidak ada di manifest. */
  function diceFromManifest(m) {
    var it = { id: m.id, kind: 'dice', gameKey: m.gameKey, name: m.name, rarity: m.rarity, price: m.price == null ? null : m.price,
      desc: m.desc, starter: !!m.starter, art: Object.assign({}, m.visual), gems: m.gems == null ? null : m.gems };
    if (m.tier != null) it.tier = m.tier;
    if (m.collection) it.collection = m.collection;
    if (m.materialName) it.materialName = m.materialName;
    if (m.featured) it.featured = true;
    if (m.legacyIds) it.legacyIds = m.legacyIds.slice();
    return it;
  }
  /* Stage 6: Registry ID memakai prefix powerup., sedangkan ID gameplay lama tetap gameKey tanpa prefix. */
  function powerFromManifest(m) {
    var it = { id: m.gameKey, kind: 'powerup', gameKey: m.gameKey, name: m.name, rarity: m.rarity,
      price: m.price == null ? null : m.price, gems: m.gems == null ? null : m.gems, desc: m.desc,
      starter: !!m.starter, stackable: !!m.stackable, icon: m.assets.icon };
    if (m.off) it.off = true;
    if (m.offNote) it.offNote = m.offNote;
    if (m.maps) it.maps = m.maps.slice();
    return it;
  }
  /* Ganti item kategori `kind` di ITEMS (posisi sama) dengan item dari manifest Registry. Mengembalikan 'registry' bila berhasil, 'legacy' bila tidak. */
  function adoptFromRegistry(kind, build) {
    try {
      var UT = g.UT, IR = UT && UT.ItemRegistry, CC = UT && UT.ItemCategories && UT.ItemCategories[kind];
      if (!IR || !CC) return 'legacy';
      var reg = IR.shared();
      if (!reg.getCategory(kind)) CC.register(reg);          /* idempoten: tidak mendaftar dua kali */
      var cat = reg.getCategory(kind);
      if (!cat || cat.items.length !== CC.keys.length) return 'legacy';
      var fromReg = {}; cat.items.forEach(function (m) { var it = build(m); fromReg[it.id] = it; });
      var idx = [], ok = true;
      ITEMS.forEach(function (it, i) { if (it.kind === kind) { idx.push(i); if (!fromReg[it.id]) ok = false; } });
      if (!ok || idx.length !== cat.items.length) { if (g.console) g.console.error('[ItemCatalog] manifest ' + kind + ' tidak cocok dengan katalog; memakai jalur cadangan'); return 'legacy'; }
      idx.forEach(function (i) { ITEMS[i] = fromReg[ITEMS[i].id]; });
      return 'registry';
    } catch (e) { if (g.console) g.console.error('[ItemCatalog] ItemRegistry ' + kind + ' gagal; memakai jalur cadangan: ' + (e && e.message)); return 'legacy'; }
  }
  var SKIN_SOURCE = adoptFromRegistry('skin', skinFromManifest);   /* Stage 8.2: metadata karakter; ID/kind/slot tetap skin */
  var FRAME_SOURCE = adoptFromRegistry('frame', frameFromManifest);
  var AURA_SOURCE = adoptFromRegistry('aura', auraFromManifest);   /* Stage 7: 15 Aura dari manifest; bentuk katalog lama tetap */
  var PET_SOURCE = adoptFromRegistry('pet', petFromManifest);   /* Stage 4: 7 Pet dari manifest (data/inventory/pet/) */
  var DICE_SOURCE = adoptFromRegistry('dice', diceFromManifest);   /* Stage 5: 23 Dice dari manifest (data/inventory/dice/) */
  var POWER_SOURCE = adoptFromRegistry('powerup', powerFromManifest);   /* Stage 6: 17 Power dari manifest; ID publik tetap gameKey */

  var DEFAULT_EQUIPPED = Object.freeze({ skin: 'skin.steve', dice: 'dice.klasik', theme: 'theme.minecraft', frame: 'frame.default' });
  var BY_ID = {};
  ITEMS.forEach(function (it) {
    var meta = KIND_META[it.kind];
    it.category = meta.category;
    if (it.kind !== 'gear') it.slot = meta.slot;   /* gear: slot sudah per item ('g.<bagian>') */
    it.stackable = !!it.stackable;
    it.featured = !!it.featured;
    if (it.kind === 'skin') { /* validasi texture ringan: path buruk TIDAK membuat halaman crash, skin tampil dgn fallback */
      it.textureValid = it.renderer === 'png' && validTexturePath(it.texture);
      if (it.renderer === 'png' && !it.textureValid && g.console) g.console.error('[ItemCatalog] path texture skin tidak valid: ' + it.id);
    }
    if (it.art) Object.freeze(it.art);
    Object.freeze(it);
    if (BY_ID[it.id]) throw new Error('ID item ganda: ' + it.id);
    BY_ID[it.id] = it;
  });

  g.ItemCatalog = Object.freeze({
    version: 1,
    POWER_CARRY_MAX: 1,   /* maks. unit per jenis Power yang boleh DIBAWA ke satu pertandingan (aturan sekarang: 1) (stok tetap di Inventory; baru berkurang saat dipakai) */
    POWER_TYPES_MAX: 5,   /* maks. jenis Power per pertandingan */
    RARITY: RARITY,
    CATEGORIES: CATEGORIES,
    SKIN_GROUPS: SKIN_GROUPS,
    FRAME_TAB_ICON: FRAME_TAB_ICON,
    skinSource: function () { return SKIN_SOURCE; },   /* 'registry' | 'legacy' (diagnostik) */
    frameSource: function () { return FRAME_SOURCE; },   /* 'registry' | 'legacy' (diagnostik) */
    auraSource: function () { return AURA_SOURCE; },     /* idem, untuk Aura */
    petSource: function () { return PET_SOURCE; },       /* idem, untuk Pet */
    diceSource: function () { return DICE_SOURCE; },     /* idem, untuk Dice */
    powerSource: function () { return POWER_SOURCE; },   /* idem, untuk Power */
    KIND_META: KIND_META,
    GEAR_SLOTS: Object.freeze(GEAR_SLOTS),
    /* Semua slot equipment gear yang dikenal ('g.top', ..., 'g.acc.belt', ...) */
    /* Slot equipment yang boleh kosong: gear + 'aura' + 'pet' */
    optionalSlots: function () { return GEAR.map(function (i) { return i.slot; }).filter(function (v, i, a) { return a.indexOf(v) === i; }).concat(['aura', 'pet']); },
    gearSlots: function () { return GEAR.map(function (i) { return i.slot; }).filter(function (v, i, a) { return a.indexOf(v) === i; }); },
    /* Harga satu item: {coins, gems} (salah satu null) atau null bila tidak dijual */
    cost: function (it) { return it && it.gems > 0 ? { coins: null, gems: it.gems } : it && it.price > 0 ? { coins: it.price, gems: null } : null; },
    items: Object.freeze(ITEMS.slice()),
    byId: function (id) { return Object.prototype.hasOwnProperty.call(BY_ID, id) ? BY_ID[id] : null; },
    byGameKey: function (kind, gameKey) { return BY_ID[kind + '.' + gameKey] || null; },
    /* ID Power lama ('apple') -> identity sekarang ('totem'); ID lain dikembalikan apa adanya. Untuk membaca data lama saja. */
    normalizePowerId: normalizePowerId,
    /* Power per map: true bila Power boleh dibawa/dipakai di map itu (mapKey 'minecraft' = World, 'nether'). Tanpa maps = semua map; mapKey kosong = boleh. */
    powerOnMap: function (id, mapKey) { var it = BY_ID[id]; return !it || it.kind !== 'powerup' || !it.maps || !mapKey || it.maps.indexOf(mapKey) >= 0; },
    /* Label singkat untuk UI: 'Hanya di World' / 'Hanya di Nether' (kosong bila semua map). */
    powerMapNote: function (id) { var it = BY_ID[id]; return it && it.maps ? 'Hanya di ' + it.maps.map(function (m) { return MAP_NAMES[m] || m; }).join(', ') : ''; },
    mapName: function (mapKey) { return MAP_NAMES[mapKey] || mapKey; },
    /* Path texture PNG skin (relatif) atau null untuk skin legacy / path tidak valid */
    skinTexture: function (id) { var it = BY_ID[id]; return it && it.kind === 'skin' && it.textureValid ? it.texture : null; },
    /* Skin cadangan bila texture hilang/rusak (= skin default; selalu dimiliki sebagai starter) */
    fallbackSkinId: function () { return DEFAULT_EQUIPPED.skin; },
    starters: function () { return ITEMS.filter(function (i) { return i.starter; }); },
    categoryLabel: function (key) { var c = CATEGORIES.filter(function (x) { return x.key === key; })[0]; return c ? c.label : key; },
    /* Item default tiap slot saat data pemain dibuat */
    defaultEquipped: DEFAULT_EQUIPPED
  });
})(window);


