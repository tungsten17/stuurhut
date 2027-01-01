// De prijzenkast: punten, medailles, de maandbeker en waardebonnen. Telt voor alle spellen.
import crypto from 'node:crypto'
import { MEDAILLES, GROEPEN } from './medailles.mjs'
export const WAARDE = { yahtzee: 5, zee: 4, schets: 4, dertig: 5, kent: 3, woord: 2, galg: 1, film: 3, muziek: 4, golf: 4, keer: 6, bke: 1, gezicht: 3, wieben: 3, moord: 6 }
export const PER_BON = 25
export const BONNEN = ['Ontbijt op bed', 'Een voetmassage van tien minuten', 'Jij kiest vanavond de film, zonder gezucht', 'Een avond niet afwassen', 'Een kop thee of koffie, geserveerd met buiging', 'De ander maakt de kattenbak schoon', 'Jij kiest wat we eten', 'Een uur ongestoord haken of gamen', 'De ander haalt iets lekkers', 'Een rugmassage van tien minuten', 'De ander zet het vuilnis buiten', 'Het beste plekje op de bank, een hele avond', 'Uitslapen zonder wekker en zonder kat', 'De ander laat je één keer gelijk krijgen', 'Zelfgemaakte pannenkoeken', 'De ander doet de boodschappen', 'Een wandeling waarheen jij wilt', 'Een avond zonder telefoons', 'Jij bepaalt de muziek in de auto', 'De ander stofzuigt de woonkamer']
const nieuw = () => ({ punten: { m: 0, a: 0 }, per: {}, maanden: {}, medailles: { m: {}, a: {} }, bonnen: [], eigen: [], reeks: { w: null, n: 0 }, log: [], laatst: null, nr: 0 })
/// De eerste keer tellen de potjes van vóór de prijzenkast mee. Daar horen geen bonnen bij.
export function kast(stand, op = Date.now()) {
  if (stand.prijzen) return stand.prijzen
  const p = nieuw(), oud = { yahtzee: stand.yahtzeestand, zee: stand.zeestand, schets: stand.schetsstand, dertig: stand.dertigstand, kent: stand.kentstand, woord: stand.woordstand, galg: stand.galgstand, film: stand.filmquizstand, muziek: stand.muziekquizstand }
  for (const [spel, s] of Object.entries(oud)) if (s && (s.m || s.a || s.gelijk)) { p.per[spel] = { m: s.m || 0, a: s.a || 0, gelijk: s.gelijk || 0 }; for (const w of ['m', 'a']) p.punten[w] += (s[w] || 0) * WAARDE[spel] + (s.gelijk || 0) }
  uitreiken(p, {}, op)
  return stand.prijzen = p
}
/// Kijkt welke medailles erbij komen. info gaat over het spel dat net klaar is, of is leeg.
export function uitreiken(p, info, op = Date.now()) { const bij = []; for (const w of ['m', 'a']) for (const [m, , , , test] of MEDAILLES) if (!p.medailles[w][m] && test(p, w, info)) { p.medailles[w][m] = op; bij.push({ w, id: m }) } return bij }
/// Sluit maanden af die voorbij zijn: wie de meeste punten had, krijgt de beker.
export function bekers(p, maand, op = Date.now()) { for (const [m, s] of Object.entries(p.maanden)) if (m < maand && s.beker === undefined) { s.beker = s.m === s.a ? 'gelijk' : s.m > s.a ? 'm' : 'a'; if (s.beker !== 'gelijk') p.medailles[s.beker].beker ||= op } }
export function win(stand, spel, uit, x, { maand, uur, dag, op = Date.now(), id = () => crypto.randomBytes(6).toString('hex') }) {
  const p = kast(stand, op); bekers(p, maand, op)
  const s = p.per[spel] ||= { m: 0, a: 0, gelijk: 0 }, erbij = { m: 0, a: 0 }; if (!['m', 'a', 'gelijk'].includes(uit)) return null
  s[uit]++; if (uit === 'gelijk') { erbij.m = erbij.a = 1; p.reeks = { w: null, n: 0 } } else { erbij[uit] = WAARDE[spel] || 1; p.reeks = p.reeks.w === uit ? { w: uit, n: p.reeks.n + 1 } : { w: uit, n: 1 } }
  const nu = p.maanden[maand] ||= { m: 0, a: 0 }, bonnen = []
  for (const w of ['m', 'a']) {
    const was = Math.floor(p.punten[w] / PER_BON); p.punten[w] += erbij[w]; nu[w] += erbij[w]
    for (let i = was; i < Math.floor(p.punten[w] / PER_BON); i++) { const l = [...BONNEN, ...p.eigen], oud = p.bonnen.slice(0, 8).map(b => b.tekst), k = l.filter(t => !oud.includes(t)), t = (k.length ? k : l)[crypto.randomInt((k.length || l.length))]; const b = { id: id(), w, tekst: t, op, gebruikt: 0, gedaan: 0 }; p.bonnen.unshift(b); bonnen.push(b) }
  }
  p.bonnen = p.bonnen.filter((b, i) => i < 100 || !b.gedaan)
  const medailles = uitreiken(p, { spel, uit, uur, dag, ...x }, op)
  p.nr++; p.laatst = { nr: p.nr, spel, uit, erbij, medailles, bonnen: bonnen.map(b => ({ w: b.w, tekst: b.tekst })), reeks: p.reeks.n, op }
  p.log.unshift({ spel, uit, erbij, dag, op }); p.log = p.log.slice(0, 60); return p.laatst
}
export const voor = (p, maand) => ({ punten: p.punten, per: p.per, maand: p.maanden[maand] || { m: 0, a: 0 }, bekers: Object.entries(p.maanden).filter(([m, s]) => m < maand && s.beker).map(([m, s]) => ({ m, w: s.beker, punten: [s.m, s.a] })).slice(-12), medailles: p.medailles, soorten: GROEPEN.flatMap(([groep, l]) => l.map(([id, e, n, u, , geheim]) => geheim && !p.medailles.m[id] && !p.medailles.a[id] ? { id, groep, e: '❔', n: 'Geheim', u: 'Merk je vanzelf', geheim } : { id, groep, e, n, u })), bonnen: p.bonnen.slice(0, 30), eigen: p.eigen, reeks: p.reeks, laatst: p.laatst, log: p.log.slice(0, 12), waarde: WAARDE, perbon: PER_BON })
