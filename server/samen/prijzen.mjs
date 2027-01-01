// De prijzenkast: punten, medailles, de maandbeker en waardebonnen. Telt voor alle spellen.
import crypto from 'node:crypto'
export const WAARDE = { yahtzee: 5, zee: 4, schets: 4, dertig: 5, kent: 3, woord: 2, galg: 1, film: 3, muziek: 4, golf: 4, keer: 6, bke: 1, gezicht: 3, wieben: 3, moord: 6 }
export const PER_BON = 25
export const BONNEN = ['Ontbijt op bed', 'Een voetmassage van tien minuten', 'Jij kiest vanavond de film, zonder gezucht', 'Een avond niet afwassen', 'Een kop thee of koffie, geserveerd met buiging', 'De ander maakt de kattenbak schoon', 'Jij kiest wat we eten', 'Een uur ongestoord haken of gamen', 'De ander haalt iets lekkers', 'Een rugmassage van tien minuten', 'De ander zet het vuilnis buiten', 'Het beste plekje op de bank, een hele avond', 'Uitslapen zonder wekker en zonder kat', 'De ander laat je één keer gelijk krijgen', 'Zelfgemaakte pannenkoeken', 'De ander doet de boodschappen', 'Een wandeling waarheen jij wilt', 'Een avond zonder telefoons', 'Jij bepaalt de muziek in de auto', 'De ander stofzuigt de woonkamer']
const aantal = (p, w) => Object.values(p.per).reduce((n, s) => n + (s[w] || 0), 0)
/// id, plaatje, naam, uitleg en wanneer je hem krijgt. x gaat over het spel dat net klaar is.
export const MEDAILLES = [
  ['eerste', '🥉', 'Eerste bloed', 'Win een spel', (p, w) => aantal(p, w) >= 1], ['tien', '🥈', 'Op dreef', 'Win tien spellen', (p, w) => aantal(p, w) >= 10], ['vijfentwintig', '🥇', 'Kampioen', 'Win 25 spellen', (p, w) => aantal(p, w) >= 25], ['vijftig', '🏅', 'Onverslaanbaar', 'Win vijftig spellen', (p, w) => aantal(p, w) >= 50], ['honderd', '👑', 'Legende', 'Win honderd spellen', (p, w) => aantal(p, w) >= 100],
  ['reeks3', '🔥', 'Hattrick', 'Win drie keer achter elkaar', (p, w) => p.reeks.w === w && p.reeks.n >= 3], ['reeks5', '☄️', 'Niet te stoppen', 'Win vijf keer achter elkaar', (p, w) => p.reeks.w === w && p.reeks.n >= 5],
  ['alles', '🎪', 'Alleskunner', 'Win acht verschillende spellen', (p, w) => Object.values(p.per).filter(s => s[w]).length >= 8], ['vak', '🧠', 'Specialist', 'Win tien keer hetzelfde spel', (p, w) => Object.values(p.per).some(s => s[w] >= 10)],
  ['punten100', '💯', 'Driecijferig', 'Haal honderd punten', (p, w) => p.punten[w] >= 100], ['punten500', '💎', 'Schatrijk', 'Haal vijfhonderd punten', (p, w) => p.punten[w] >= 500], ['beker', '🏆', 'Bekerwinnaar', 'Win de maandbeker', () => false],
  ['yahtzee', '🎲', 'Yahtzee!', 'Gooi vijf dezelfde', (p, w, x) => x.spel === 'yahtzee' && x.yahtzee?.[w]], ['yahtzee300', '🎰', 'Gouden hand', 'Haal 300 punten bij Yahtzee', (p, w, x) => x.spel === 'yahtzee' && x.score?.[w] >= 300],
  ['scherp', '🎯', 'Scherpschutter', 'Win Zeeslag in hooguit 45 schoten', (p, w, x) => x.spel === 'zee' && x.uit === w && x.schoten?.[w] <= 45], ['droog', '⚓', 'Droge voeten', 'Win Zeeslag met drie boten of meer over', (p, w, x) => x.spel === 'zee' && x.uit === w && x.over?.[w] >= 3],
  ['taal', '📖', 'Woordenboek', 'Raad een woord in hooguit twee keer', (p, w, x) => x.spel === 'woord' && x.keer?.[w] <= 2], ['roos', '📡', 'Zelfde golflengte', 'Twee keer in de roos bij één potje Golflengte', (p, w, x) => x.spel === 'golf' && x.roos?.[w] >= 2],
  ['kleur', '🖍️', 'Binnen de lijntjes', 'Maak een hele kleur vol bij Kruis en kleur', (p, w, x) => x.spel === 'keer' && x.kleuren?.[w] >= 1], ['gezicht', '🧐', 'Mensenkennis', 'Win Wie is het? met hooguit vijf vragen', (p, w, x) => x.spel === 'gezicht' && x.uit === w && x.vragen?.[w] <= 5],
  ['kent', '💞', 'Zielsverwant', 'Raad vier van de vijf goed bij Wie kent wie', (p, w, x) => x.spel === 'kent' && x.score?.[w] >= 4], ['quiz', '🎧', 'Wandelende jukebox', 'Win vijf muziekquizzen', (p, w) => p.per.muziek?.[w] >= 5], ['film', '🍿', 'Filmkenner', 'Win vijf filmquizzen', (p, w) => p.per.film?.[w] >= 5], ['dief', '🕵️', 'Speurneus', 'Win een Moordspel', (p, w) => p.per.moord?.[w] >= 1],
  ['nacht', '🦉', 'Nachtuil', 'Win een spel na half twaalf', (p, w, x) => x.uit === w && (x.uur >= 23.5 || x.uur < 5)], ['vroeg', '🐓', 'Vroege vogel', 'Win een spel voor negenen', (p, w, x) => x.uit === w && x.uur >= 5 && x.uur < 9],
]
const nieuw = () => ({ punten: { m: 0, a: 0 }, per: {}, maanden: {}, medailles: { m: {}, a: {} }, bonnen: [], eigen: [], reeks: { w: null, n: 0 }, log: [], laatst: null, nr: 0 })
/// De eerste keer tellen de potjes van vóór de prijzenkast mee. Daar horen geen bonnen bij.
export function kast(stand, op = Date.now()) {
  if (stand.prijzen) return stand.prijzen
  const p = nieuw(), oud = { yahtzee: stand.yahtzeestand, zee: stand.zeestand, schets: stand.schetsstand, dertig: stand.dertigstand, kent: stand.kentstand, woord: stand.woordstand, galg: stand.galgstand, film: stand.filmquizstand, muziek: stand.muziekquizstand }
  for (const [spel, s] of Object.entries(oud)) if (s && (s.m || s.a || s.gelijk)) { p.per[spel] = { m: s.m || 0, a: s.a || 0, gelijk: s.gelijk || 0 }; for (const w of ['m', 'a']) p.punten[w] += (s[w] || 0) * WAARDE[spel] + (s.gelijk || 0) }
  for (const w of ['m', 'a']) for (const [id, , , , test] of MEDAILLES) if (test(p, w, {})) p.medailles[w][id] = op
  return stand.prijzen = p
}
/// Sluit maanden af die voorbij zijn: wie de meeste punten had, krijgt de beker.
export function bekers(p, maand, op = Date.now()) { for (const [m, s] of Object.entries(p.maanden)) if (m < maand && s.beker === undefined) { s.beker = s.m === s.a ? 'gelijk' : s.m > s.a ? 'm' : 'a'; if (s.beker !== 'gelijk') p.medailles[s.beker].beker ||= op } }
export function win(stand, spel, uit, x, { maand, uur, op = Date.now(), id = () => crypto.randomBytes(6).toString('hex') }) {
  const p = kast(stand, op); bekers(p, maand, op)
  const s = p.per[spel] ||= { m: 0, a: 0, gelijk: 0 }, erbij = { m: 0, a: 0 }; if (!['m', 'a', 'gelijk'].includes(uit)) return null
  s[uit]++; if (uit === 'gelijk') { erbij.m = erbij.a = 1; p.reeks = { w: null, n: 0 } } else { erbij[uit] = WAARDE[spel] || 1; p.reeks = p.reeks.w === uit ? { w: uit, n: p.reeks.n + 1 } : { w: uit, n: 1 } }
  const nu = p.maanden[maand] ||= { m: 0, a: 0 }, bonnen = []
  for (const w of ['m', 'a']) {
    const was = Math.floor(p.punten[w] / PER_BON); p.punten[w] += erbij[w]; nu[w] += erbij[w]
    for (let i = was; i < Math.floor(p.punten[w] / PER_BON); i++) { const l = [...BONNEN, ...p.eigen], oud = p.bonnen.slice(0, 8).map(b => b.tekst), k = l.filter(t => !oud.includes(t)), t = (k.length ? k : l)[crypto.randomInt((k.length || l.length))]; const b = { id: id(), w, tekst: t, op, gebruikt: 0, gedaan: 0 }; p.bonnen.unshift(b); bonnen.push(b) }
  }
  p.bonnen = p.bonnen.filter((b, i) => i < 100 || !b.gedaan)
  const info = { spel, uit, uur, ...x }, medailles = []; for (const w of ['m', 'a']) for (const [m, , , , test] of MEDAILLES) if (!p.medailles[w][m] && test(p, w, info)) { p.medailles[w][m] = op; medailles.push({ w, id: m }) }
  p.nr++; p.laatst = { nr: p.nr, spel, uit, erbij, medailles, bonnen: bonnen.map(b => ({ w: b.w, tekst: b.tekst })), reeks: p.reeks.n, op }
  p.log.unshift({ spel, uit, erbij, op }); p.log = p.log.slice(0, 60); return p.laatst
}
export const voor = (p, maand) => ({ punten: p.punten, per: p.per, maand: p.maanden[maand] || { m: 0, a: 0 }, bekers: Object.entries(p.maanden).filter(([m, s]) => m < maand && s.beker).map(([m, s]) => ({ m, w: s.beker, punten: [s.m, s.a] })).slice(-12), medailles: p.medailles, soorten: MEDAILLES.map(([id, e, n, u]) => ({ id, e, n, u })), bonnen: p.bonnen.slice(0, 30), eigen: p.eigen, reeks: p.reeks, laatst: p.laatst, log: p.log.slice(0, 12), waarde: WAARDE, perbon: PER_BON })
