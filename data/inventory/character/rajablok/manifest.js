/* Manifest skin.rajablok — karakter duel PVP "Raja Blok" (Ksatria Mahkota Merah). Rig prosedural: src/renderers/duel-rigs.js (bukan palet CharacterData).
   Harga/kepemilikan tetap otoritas server (item_catalog); paritas dengan ItemCatalog dijaga tests/character-registry-parity.test.js. */
(function (g, m) {
  if (typeof module === 'object' && module.exports) module.exports = m;
  else ((g.UT = g.UT || {}).ItemManifests = g.UT.ItemManifests || []).push(m);
})(typeof window !== 'undefined' ? window : this, {
  id: 'skin.rajablok', canonicalId: 'character.rajablok', kind: 'skin', gameKey: 'rajablok',
  name: 'Raja Blok', group: 'Duel', rarity: 'epic', price: 700, gems: null, starter: false,
  desc: 'Ksatria bermahkota bermata merah dengan pedang menyala. Menebas lawan di arena duel.',
  visual: { renderer: 'duel-rig', baseModelKey: 'rajablok' },
  assets: { previewImage: 'data/inventory/character/rajablok/preview.webp', faceImage: 'data/inventory/character/rajablok/face.webp' }
});
