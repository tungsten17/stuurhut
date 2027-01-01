// Teken en raad. De een tekent een woord, de ander ziet het ontstaan en raadt.
import crypto from 'node:crypto'
import { plat } from './galgje.mjs'
export const RONDES = 6, TIJD = 90e3
export const woorden = ['kat', 'hond', 'olifant', 'giraffe', 'pinguïn', 'slak', 'vlinder', 'haai', 'octopus', 'egel', 'kikker', 'uil', 'konijn', 'schildpad', 'krokodil', 'spin', 'koe', 'varken', 'eend', 'dinosaurus', 'eenhoorn', 'draak',
  'huis', 'kasteel', 'molen', 'brug', 'vuurtoren', 'kerk', 'tent', 'iglo', 'piramide', 'eiffeltoren', 'fiets', 'auto', 'trein', 'boot', 'vliegtuig', 'helikopter', 'raket', 'bus', 'tractor', 'luchtballon', 'onderzeeër', 'drone', 'skateboard',
  'pizza', 'ijsje', 'banaan', 'aardbei', 'taart', 'hamburger', 'ei', 'kaas', 'stroopwafel', 'sushi', 'oliebol', 'ananas', 'paddenstoel', 'wortel', 'friet', 'donut', 'kerstkrans', 'popcorn', 'spaghetti',
  'paraplu', 'bril', 'hoed', 'sok', 'schoen', 'broek', 'horloge', 'kroon', 'sjaal', 'rugzak', 'sleutel', 'schaar', 'hamer', 'kaars', 'lamp', 'stoel', 'bed', 'bank', 'televisie', 'telefoon', 'gitaar', 'piano', 'trommel', 'tandenborstel', 'wc', 'bad', 'douche', 'stofzuiger', 'wasmachine', 'ballon', 'cadeau', 'ladder', 'vlieger', 'boek', 'wekker', 'krabpaal', 'bolletje wol', 'haaknaald',
  'zon', 'maan', 'regenboog', 'sneeuwpop', 'bliksem', 'vulkaan', 'eiland', 'palmboom', 'cactus', 'bloem', 'boom', 'berg', 'waterval', 'vuurwerk', 'strand', 'wolk', 'tornado',
  'spook', 'heks', 'piraat', 'robot', 'zeemeermin', 'ridder', 'clown', 'astronaut', 'vampier', 'detective', 'kok', 'brandweerman', 'baby', 'skelet', 'sneeuwman', 'kerstman', 'alien',
  'voetbal', 'zwemmen', 'vissen', 'kamperen', 'dansen', 'slapen', 'schaatsen', 'skiën', 'haken', 'verhuizen', 'douchen', 'bowlen', 'yoga', 'bruiloft', 'verjaardag']
const kaal = t => plat(t).replace(/^(een|de|het) /, '').replace(/[^a-z0-9]/g, '')
function afstand(a, b) { let r = Array.from({ length: b.length + 1 }, (_, i) => i); for (let i = 1; i <= a.length; i++) { const n = [i]; for (let j = 1; j <= b.length; j++) n[j] = Math.min(n[j - 1] + 1, r[j] + 1, r[j - 1] + (a[i - 1] === b[j - 1] ? 0 : 1)); r = n } return r[b.length] }
/// 2 is goed, 1 is bijna, 0 is fout.
export function oordeel(gok, woord) { const a = kaal(gok), b = kaal(woord); if (!a) return 0; if (a === b) return 2; return b.length > 3 && afstand(a, b) === 1 ? 1 : 0 }
export function pak(oud) { const l = woorden.filter(w => !oud.includes(w)), k = l.length ? l : woorden; return k[crypto.randomInt(k.length)] }
/// Lijnen komen van een telefoon, dus alleen getallen binnen het vel doorlaten.
export function punten(p) { if (!Array.isArray(p) || p.length % 2 || p.length > 400) return null; const u = p.map(x => Math.round(Number(x))); return u.every(x => x >= -20 && x <= 1020) ? u : null }
