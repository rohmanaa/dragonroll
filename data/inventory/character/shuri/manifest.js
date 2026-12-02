/* Manifest skin.shuri — karakter duel PVP "Shuri" (Pemanah). Rig prosedural: src/renderers/duel-rigs.js (bukan palet CharacterData).
   Harga/kepemilikan tetap otoritas server (item_catalog); paritas dengan ItemCatalog dijaga tests/character-registry-parity.test.js. */
(function (g, m) {
  if (typeof module === 'object' && module.exports) module.exports = m;
  else ((g.UT = g.UT || {}).ItemManifests = g.UT.ItemManifests || []).push(m);
})(typeof window !== 'undefined' ? window : this, {
  id: 'skin.shuri', canonicalId: 'character.shuri', kind: 'skin', gameKey: 'shuri',
  name: 'Shuri', group: 'Duel', rarity: 'epic', price: 700, gems: null, starter: false,
  desc: 'Pemanah lincah berbusur hijau. Di arena duel, panahnya menghujani lawan dari jauh.',
  visual: { renderer: 'duel-rig', baseModelKey: 'shuri' },
  assets: { previewImage: 'data/inventory/character/shuri/preview.webp', faceImage: 'data/inventory/character/shuri/face.webp' }
});
