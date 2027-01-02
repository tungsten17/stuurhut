// De prijzenkast: punten, medailles, de maandbeker en waardebonnen. Telt voor alle spellen.
import crypto from 'node:crypto'
import { MEDAILLES, GROEPEN } from './medailles.mjs'
import * as uitdaging from './uitdagingen.mjs'
export const WAARDE = { yahtzee: 5, zee: 4, schets: 4, dertig: 5, kent: 3, woord: 2, galg: 1, film: 3, muziek: 4, golf: 4, keer: 6, bke: 1, pesten: 3, wieben: 3, moord: 6, code: 5, kamer: 6, bom: 5, vier: 2, mens: 5, rummi: 5, letters: 6, memory: 3, bluf: 4, snel: 4, kaart: 3, hoger: 3 }
export const PER_BON = 25
export const BONNEN = ['Ontbijt op bed', 'Een voetmassage van tien minuten', 'Jij kiest vanavond de film, zonder gezucht', 'Een avond niet afwassen', 'Een kop thee of koffie, geserveerd met buiging', 'De ander maakt de kattenbak schoon', 'Jij kiest wat we eten', 'Een uur ongestoord haken of gamen', 'De ander haalt iets lekkers', 'Een rugmassage van tien minuten', 'De ander zet het vuilnis buiten', 'Het beste plekje op de bank, een hele avond', 'Uitslapen zonder wekker en zonder kat', 'De ander laat je één keer gelijk krijgen', 'Zelfgemaakte pannenkoeken', 'De ander doet de boodschappen', 'Een wandeling waarheen jij wilt', 'Een avond zonder telefoons', 'Jij bepaalt de muziek in de auto', 'De ander stofzuigt de woonkamer', 'Een ijsje naar keuze', 'Het laatste koekje, zonder discussie', 'De ander zet een week lang koffie of thee', 'Jij hoeft vandaag niet naar de winkel', 'Een hoofdmassage van tien minuten', 'De ander verschoont het bed', 'Jij bent vandaag de baas over de afstandsbediening', 'Een handgeschreven briefje van de ander', 'De ander legt je was op stapels', 'Een warm bad dat voor je klaarstaat', 'Jij mag een hele avond de dekens', 'De ander warmt je kant van het bed op', 'Vijf oprechte complimenten achter elkaar', 'De ander maakt je lunch voor morgen', 'Een uur geen vragen', 'De ander doet een dansje op een nummer dat jij kiest', 'Jij kiest het volgende uitje', 'Een potje van jouw lievelingsspel, zonder gemopper', 'De ander spreekt je een avond aan met Majesteit', 'De ander ruimt de vaatwasser in en uit', 'Een smoothie of milkshake, geserveerd met rietje', 'De ander leest je een hoofdstuk voor', 'Jij mag voorin en kiest de route', 'De ander maakt een mooie foto van jou met de kat', 'Popcorn bij de film, door de ander gemaakt', 'Een zoen op een moment naar keuze', 'Jij mag een kamer in huis anders neerzetten', 'De ander belt dat ene vervelende telefoontje', 'De ander zingt het refrein van jouw lievelingsnummer', 'Een verrassing van hooguit vijf euro', 'De ander draagt alle tassen', 'De ander staat op als de kat om eten roept']
/// De grote prijzen, bij elke honderd punten.
export const GROOT = ['Een dag waarop jij alles mag bepalen', 'Uit eten, en de ander betaalt', 'Een driegangendiner, gekookt door de ander', 'Een hele zaterdag geen huishouden', 'Een dagje uit naar een plek die jij kiest', 'Een filmavond met alles erop en eraan: dekens, snoep, telefoons weg', 'Een cadeau van hooguit vijfentwintig euro', 'Een uur massage, in delen op te nemen', 'Een weekend lang ontbijt op bed', 'De ander plant een geheime date', 'Een week lang geen afwas', 'Jij kiest het volgende weekendje weg']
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
/// Om de vijfentwintig punten mag je een waardebon kiezen uit drie. Bij elke honderd is het een grote.
export const niveaus = [[0, 'Toeschouwer'], [10, 'Pion'], [25, 'Dobbelaar'], [50, 'Speelvogel'], [100, 'Kaartridder'], [175, 'Tafelbaas'], [275, 'Spelmeester'], [400, 'Grootmeester'], [600, 'Orakel van de bank'], [850, 'Keizer van de keukentafel'], [1200, 'Levende legende'], [2000, 'Hier wordt een straat naar vernoemd']]
function geef(p, w, n, maand, op, id) {
  const was = p.punten[w], bonnen = [], m = p.maanden[maand] ||= { m: 0, a: 0 }; p.punten[w] += n; m[w] += n
  for (let i = Math.floor(was / PER_BON) + 1; i <= Math.floor(p.punten[w] / PER_BON); i++) {
    const groot = i * PER_BON % 100 === 0, l = groot ? GROOT : [...BONNEN, ...p.eigen], oud = p.bonnen.slice(0, 12).flatMap(b => [b.tekst, ...(b.keuze || [])]), vers = l.filter(t => !oud.includes(t)), uit = vers.length >= 3 ? vers : [...l], keuze = []
    while (keuze.length < 3) keuze.push(uit.splice(crypto.randomInt(uit.length), 1)[0])
    const b = { id: id(), w, tekst: '', keuze, groot, op, gebruikt: 0, gedaan: 0 }; p.bonnen.unshift(b); bonnen.push(b); if (groot) p.groot = { ...p.groot, [w]: (p.groot?.[w] || 0) + 1 }
  }
  return bonnen
}
export function win(stand, spel, uit, x, { maand, uur, dag, op = Date.now(), id = () => crypto.randomBytes(6).toString('hex') }) {
  const p = kast(stand, op); bekers(p, maand, op)
  const s = p.per[spel] ||= { m: 0, a: 0, gelijk: 0 }, erbij = { m: 0, a: 0 }; if (!['m', 'a', 'gelijk', 'samen', 'verloren'].includes(uit)) return null
  // Samen tegen het spel: allebei de volle punten, of allebei eentje voor de moeite. De reeks van wie er wint, blijft staan.
  s[uit] = (s[uit] || 0) + 1; if (uit === 'samen' || uit === 'verloren') { erbij.m = erbij.a = uit === 'samen' ? WAARDE[spel] || 1 : 1; p.samenreeks = uit === 'samen' ? (p.samenreeks || 0) + 1 : 0 } else if (uit === 'gelijk') { erbij.m = erbij.a = 1; p.reeks = { w: null, n: 0 } } else { erbij[uit] = WAARDE[spel] || 1; p.reeks = p.reeks.w === uit ? { w: uit, n: p.reeks.n + 1 } : { w: uit, n: 1 } }
  const bonnen = ['m', 'a'].flatMap(w => erbij[w] ? geef(p, w, erbij[w], maand, op, id) : []), gehaald = []
  if (dag) {
    // Van de laatste twee weken blijft bewaard wat er gespeeld is. Daar worden de uitdagingen uit geteld.
    const grens = new Date(Date.parse(dag + 'T12:00:00Z') - 14 * 864e5).toISOString().slice(0, 10); p.potjes = [...(p.potjes || []).filter(y => y.dag > grens), { ...structuredClone(x), spel, uit, uur, dag }]; p.dagen = [...new Set([...(p.dagen || []), dag])].slice(-500)
    const g = p.gehaald ||= { m: {}, a: {} }, t = p.uitgedaagd ||= { m: 0, a: 0, dag: { m: 0, a: 0 }, week: { m: 0, a: 0 } }, lijst = uitdaging.stand(p, dag)
    for (const w of ['m', 'a']) { for (const u of lijst) if (u.ver[w] >= u.n && !g[w][u.sleutel]) { g[w][u.sleutel] = op; t[w]++; bonnen.push(...geef(p, w, u.punten, maand, op, id)); gehaald.push({ w, e: u.e, t: u.t, punten: u.punten }); const deel = lijst.filter(y => y.soort === u.soort); if (deel.every(y => g[w][y.sleutel])) t[u.soort][w]++ } for (const k of Object.keys(g[w])) if (g[w][k] < op - 21 * 864e5) delete g[w][k] }
  }
  p.bonnen = p.bonnen.filter((b, i) => i < 100 || !b.gedaan)
  const medailles = uitreiken(p, { spel, uit, uur, dag, ...x }, op)
  p.nr++; p.laatst = { nr: p.nr, spel, uit, erbij, medailles, gehaald, bonnen: bonnen.map(b => ({ w: b.w, groot: b.groot })), reeks: ['samen', 'verloren'].includes(uit) ? 0 : p.reeks.n, op }
  p.log.unshift({ spel, uit, erbij, dag, op }); p.log = p.log.slice(0, 60); return p.laatst
}
/// De winnaar kiest er een uit drie.
export function kies(p, id, w, i) { const b = p.bonnen.find(b => b.id === id); if (!b || b.w !== w || b.tekst || !b.keuze?.[i]) return false; b.tekst = b.keuze[i]; delete b.keuze }
const rang = n => { const i = niveaus.findLastIndex(([v]) => n >= v), volgende = niveaus[i + 1]; return { naam: niveaus[i][1], nr: i + 1, van: niveaus[i][0], tot: volgende?.[0] ?? null, hierna: volgende?.[1] ?? null } }
export const voor = (p, maand, dag) => ({ uitdagingen: dag ? uitdaging.stand(p, dag).map(u => ({ ...u, klaar: { m: !!p.gehaald?.m[u.sleutel], a: !!p.gehaald?.a[u.sleutel] } })) : [], uitgedaagd: { m: p.uitgedaagd?.m || 0, a: p.uitgedaagd?.a || 0 }, rang: { m: rang(p.punten.m), a: rang(p.punten.a) }, punten: p.punten, per: p.per, maand: p.maanden[maand] || { m: 0, a: 0 }, bekers: Object.entries(p.maanden).filter(([m, s]) => m < maand && s.beker).map(([m, s]) => ({ m, w: s.beker, punten: [s.m, s.a] })).slice(-12), medailles: p.medailles, soorten: GROEPEN.flatMap(([groep, l]) => l.map(([id, e, n, u, , geheim]) => geheim && !p.medailles.m[id] && !p.medailles.a[id] ? { id, groep, e: '❔', n: 'Geheim', u: 'Merk je vanzelf', geheim } : { id, groep, e, n, u })), bonnen: p.bonnen.slice(0, 30), eigen: p.eigen, reeks: p.reeks, laatst: p.laatst, log: p.log.slice(0, 12), waarde: WAARDE, perbon: PER_BON })
