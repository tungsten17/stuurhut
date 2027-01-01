// Golflengte: de een ziet waar het doel ligt en geeft één hint, de ander draait de wijzer. Begrippen zelf bedacht.
import crypto from 'node:crypto'
export const RONDES = 8
export const paren = `Koud|Warm;Goedkoop|Duur;Saai|Spannend;Zacht|Hard;Lelijk|Mooi;Klein|Groot;Langzaam|Snel;Ongezond|Gezond;Makkelijk|Moeilijk;Stil|Luid;Vies|Schoon;Overschat|Onderschat;Onhandig|Handig;Nutteloos|Onmisbaar;Kinderachtig|Volwassen;Ouderwets|Modern;Slecht idee|Goed idee;Zielig|Grappig;Ongevaarlijk|Levensgevaarlijk;Zoet|Hartig;Onbekend|Wereldberoemd;Iets voor {a}|Iets voor {m};Kattenkwaad|Misdaad;Ontbijt|Avondeten;Zomers|Winters;Rommelig|Netjes;Nep|Echt;Tijdverspilling|Goed bestede tijd;Ruikt lekker|Stinkt;Licht|Zwaar;Fluisteren|Schreeuwen;Romantisch|Totaal niet romantisch;Eng|Gezellig;Voor thuis|Voor op straat;Kort|Lang;Slappe film|Topfilm;Slecht cadeau|Perfect cadeau;Iets voor maandag|Iets voor zaterdag;Kalm|Hyper;Droog|Nat;Rond|Hoekig;Dom|Slim;Normaal|Raar;Zeldzaam|Overal te vinden;Geen talent nodig|Veel talent nodig;Arm|Rijk;Stom dier|Lief dier;Slecht voor de natuur|Goed voor de natuur;Doe je alleen|Doe je samen;Vervelend klusje|Leuk klusje;Ongemakkelijk|Comfortabel;Te laat|Te vroeg;Geheim|Vertel je iedereen;Kleine ergernis|Reden voor ruzie;Snack|Maaltijd;Hond|Kat;Slechte gewoonte|Goede gewoonte;Wankel|Stevig;Dun|Dik;Flauw|Pittig;Van vroeger|Van de toekomst;Nooit doen|Elke dag doen;Lastig schoon te houden|Blijft vanzelf schoon;Afrader|Aanrader;Donker|Licht;Stoffig|Glimmend;Goed voor je humeur|Slecht voor je humeur;Kan elk kind|Kan bijna niemand;Lekker warm|Lekker koud;Voor beginners|Voor kenners;Past in je broekzak|Past niet in huis;Vergeet je zo|Vergeet je nooit;Slaapverwekkend|Klaarwakker;Ongelofelijk flauw|Echt grappig;Kost een minuut|Kost een jaar;Eerste date|Dertig jaar getrouwd`.split(';').map(p => p.split('|'))
const ander = w => w === 'm' ? 'a' : 'm'
const kies = oud => { const l = paren.map((_, i) => i).filter(i => !oud.includes(i)), k = l.length ? l : paren.map((_, i) => i), i = k[crypto.randomInt(k.length)]; oud.unshift(i); oud.length = Math.min(oud.length, 50); return i }
function ronde(s, gever, oud) { Object.assign(s, { nr: s.nr + 1, ronde: s.ronde + 1, gever, fase: 'hint', paar: kies(oud), doel: 4 + crypto.randomInt(93), wijzer: 50, hint: '', erbij: null, gewisseld: false }) }
export function begin(w, oud, nr = 0) { const s = { nr, ronde: 0, punten: { m: 0, a: 0 }, roos: { m: 0, a: 0 }, uit: null }; ronde(s, w, oud); return s }
export const waard = (doel, v) => { const d = Math.abs(doel - v); return d <= 4 ? 4 : d <= 10 ? 3 : d <= 16 ? 2 : 0 }
export function zet(s, b, w, oud, tekst) {
  if (!s || s.uit || b.nr !== s.nr) return
  if (b.wat === 'ander') { if (s.fase !== 'hint' || w !== s.gever || s.gewisseld) return false; s.paar = kies(oud); s.doel = 4 + crypto.randomInt(93); s.gewisseld = true; return }
  if (b.wat === 'hint') { if (s.fase !== 'hint' || w !== s.gever) return false; const t = tekst(b.tekst, 60); if (!t) return 'Geef een hint.'; if (/\d/.test(t)) return 'Geen getallen, dat is te makkelijk.'; s.hint = t; s.fase = 'draai'; return }
  const v = Math.round(Number(b.v)), goed = v >= 0 && v <= 100
  if (b.wat === 'draai') { if (s.fase !== 'draai' || w === s.gever || !goed) return false; s.wijzer = v; return }
  if (b.wat === 'klaar') {
    if (s.fase !== 'draai' || w === s.gever || !goed) return false
    s.wijzer = v; const p = waard(s.doel, v); if (p === 4) s.roos[w]++
    // Een goede hint is ook iets waard.
    s.erbij = { [w]: p, [s.gever]: p === 4 ? 2 : p ? 1 : 0 }; for (const x of ['m', 'a']) s.punten[x] += s.erbij[x]; s.fase = 'uitslag'; return
  }
  if (b.wat === 'volgende') { if (s.fase !== 'uitslag') return; if (s.ronde >= RONDES) { s.fase = 'einde'; s.uit = s.punten.m === s.punten.a ? 'gelijk' : s.punten.m > s.punten.a ? 'm' : 'a' } else ronde(s, ander(s.gever), oud); return }
  return false
}
export function voor(s, w) { if (!s) return null; const open = w === s.gever || ['uitslag', 'einde'].includes(s.fase); return { ...s, paar: paren[s.paar], rondes: RONDES, doel: open ? s.doel : null } }
