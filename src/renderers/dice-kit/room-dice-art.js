import { getDice } from './dice-catalog.js';
import { diceThumbDataURL } from './dice-textures.js';

window.RoomDiceArt = {
  thumb(gameKey, px) {
    const die = getDice(gameKey);
    return die ? diceThumbDataURL(die, px) : '';
  },
};

window.dispatchEvent(new Event('room-dice-art-ready'));
