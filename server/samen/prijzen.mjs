// De prijzenkast: punten, medailles, de maandbeker en waardebonnen. Telt voor alle spellen.
import crypto from 'node:crypto'
import { MEDAILLES, GROEPEN } from './medailles.mjs'
import * as uitdaging from './uitdagingen.mjs'
export const WAARDE = { yahtzee: 5, zee: 4, schets: 4, dertig: 5, kent: 3, woord: 2, galg: 1, film: 3, muziek: 4, golf: 4, keer: 6, bke: 1, pesten: 3, wieben: 3, moord: 6, code: 5, kamer: 6, bom: 5, vier: 2, mens: 5, rummi: 5, letters: 6, memory: 3, bluf: 4, snel: 4, kaart: 3, hoger: 3 }
export const PER_BON = 25
export const BONNEN = ['Ontbijt op bed', 'Een voetmassage van tien minuten', 'Jij kiest vanavond de film, zonder gezucht', 'Een avond niet afwassen', 'Een kop thee of koffie, geserveerd met buiging', 'De ander maakt de kattenbak schoon', 'Jij kiest wat we eten', 'Een uur ongestoord haken of gamen', 'De ander haalt iets lekkers', 'Een rugmassage van tien minuten', 'De ander zet het vuilnis buiten', 'Het beste plekje op de bank, een hele avond', 'Uitslapen zonder wekker en zonder kat', 'De ander laat je één keer gelijk krijgen', 'Zelfgemaakte pannenkoeken', 'De ander doet de boodschappen', 'Een wandeling waarheen jij wilt', 'Een avond zonder telefoons', 'Jij bepaalt de muziek in de auto', 'De ander stofzuigt de woonkamer', 'Een ijsje naar keuze', 'Het laatste koekje, zonder discussie', 'De ander zet een week lang koffie of thee', 'Jij hoeft vandaag niet naar de winkel', 'Een hoofdmassage van tien minuten', 'De ander verschoont het bed', 'Jij bent vandaag de baas over de afstandsbediening', 'Een handgeschreven briefje van de ander', 'De ander legt je was op stapels', 'Een warm bad dat voor je klaarstaat', 'Jij mag een hele avond de dekens', 'De ander warmt je kant van het bed op', 'Vijf oprechte complimenten achter elkaar', 'De ander maakt je lunch voor morgen', 'Een uur geen vragen', 'De ander doet een dansje op een nummer dat jij kiest', 'Jij kiest het volgende uitje', 'Een potje van jouw lievelingsspel, zonder gemopper', 'De ander spreekt je een avond aan met Majesteit', 'De ander ruimt de vaatwasser in en uit', 'Een smoothie of milkshake, geserveerd met rietje', 'De ander leest je een hoofdstuk voor', 'Jij mag voorin en kiest de route', 'De ander maakt een mooie foto van jou met de kat', 'Popcorn bij de film, door de ander gemaakt', 'Een zoen op een moment naar keuze', 'Jij mag een kamer in huis anders neerzetten', 'De ander belt dat ene vervelende telefoontje', 'De ander zingt het refrein van jouw lievelingsnummer', 'Een verrassing van hooguit vijf euro', 'De ander draagt alle tassen', 'De ander staat op als de kat om eten roept', 'Een picknick op de vloer van de woonkamer', 'De ander vult een week lang je waterfles', 'Jij hoeft vandaag de kattenbak niet eens te ruiken', 'Een potje van jouw lievelingsspel, en de ander doet alsof het leuk is', 'Warme chocolademelk met te veel slagroom', 'De ander haalt je van de trein, met bordje', 'Een avond lang geen woord over werk', 'De ander strijkt je overhemd of jurk', 'Een voorstelling van tien minuten, met handpop', 'Jij kiest de geur van de geurkaars', 'De ander doet vandaag de deur open, elke keer', 'Een uur samen op de bank zonder scherm', 'De ander maakt je bed op als in een hotel, met handdoekzwaan', 'Tosti’s, op elk moment van de dag', 'De ander zegt een dag lang: goed idee, schat', 'Een foto van jou komt als achtergrond op de ander zijn telefoon', 'De ander zoekt een kwijtgeraakt ding voor je', 'Jij mag één ding in de boodschappenkar gooien, geen vragen', 'Een speech van een minuut over hoe geweldig je bent', 'De ander warmt je handdoek voor na het douchen', 'Jij bepaalt de temperatuur in huis, een hele dag', 'Ontbijt met je naam in de pannenkoek', 'De ander belt de afhaal en haalt het op', 'Een raadselzoektocht door het huis, met iets lekkers aan het eind', 'De ander doet vanavond alle lampen uit', 'Een middagdutje zonder schuldgevoel, de ander houdt de wacht', 'Jij krijgt het grootste stuk, altijd, een week lang', 'De ander leert één zin in de taal die jij kiest', 'Een zelfgemaakte kaart per post, met postzegel', 'De ander maakt je rugzak of tas op orde', 'Samen een nieuw recept koken, de ander snijdt de uien', 'Een week lang het voorste plekje in de douche', 'Jij kiest de serie, en de ander valt niet in slaap', 'De ander schenkt de hele avond in', 'Een karaoke-optreden in de keuken', 'De ander krabt je rug tot jij stop zegt', 'Een vrije avond, de ander zorgt voor alles', 'De ander geeft je een bijnaam die jij kiest, een hele dag', 'Jij wint de volgende discussie. Deze bon is het bewijs', 'Een wandeling met warme broodjes onderweg', 'De ander maakt de badkamer schoon', 'Een kattenselfie, ingelijst', 'De ander vouwt alle sokken, op kleur', 'Een nachtelijke snackronde, ook al is het koud']
/// De grote prijzen, bij elke honderd punten.
export const GROOT = ['Een dag waarop jij alles mag bepalen', 'Uit eten, en de ander betaalt', 'Een driegangendiner, gekookt door de ander', 'Een hele zaterdag geen huishouden', 'Een dagje uit naar een plek die jij kiest', 'Een filmavond met alles erop en eraan: dekens, snoep, telefoons weg', 'Een cadeau van hooguit vijfentwintig euro', 'Een uur massage, in delen op te nemen', 'Een weekend lang ontbijt op bed', 'De ander plant een geheime date', 'Een week lang geen afwas', 'Jij kiest het volgende weekendje weg', 'Een verrassingsuitje, en jij hoort pas onderweg waarheen', 'Een nacht in een hotel, de ander regelt het', 'Een spelletjesavond met vrienden, de ander doet alles', 'Een dag als toerist in eigen stad, met gids', 'Een concert, museum of film naar keuze, met eten erbij', 'De ander leert jouw lievelingsgerecht perfect te maken', 'Een hele zondag in pyjama, met bediening', 'Een fotoalbum van jullie laatste jaar', 'Een etentje thuis in stijl: kaarsen, muziek en een menukaart', 'Jij mag een kamer opnieuw inrichten, de ander tilt', 'Een maand lang koffie of thee op bed in het weekend', 'Een workshop samen, en jij kiest welke']
const nieuw = () => ({ punten: { m: 0, a: 0 }, per: {}, maanden: {}, medailles: { m: {}, a: {} }, bonnen: [], eigen: [], reeks: { w: null, n: 0 }, log: [], laatst: null, nr: 0 })
/// De eerste keer tellen de potjes van vóór de prijzenkast mee. Daar horen geen bonnen bij.
export function kast(stand, op = Date.now()) {
  if (stand.prijzen) return stand.prijzen
  const p = nieuw(), oud = { yahtzee: stand.yahtzeestand, zee: stand.zeestand, schets: stand.schetsstand, dertig: stand.dertigstand, kent: stand.kentstand, woord: stand.woordstand, galg: stand.galgstand, film: stand.filmquizstand, muziek: stand.muziekquizstand }
  for (const [spel, s] of Object.entries(oud)) if (s && (s.m || s.a || s.gelijk)) { p.per[spel] = { m: s.m || 0, a: s.a || 0, gelijk: s.gelijk || 0 }; for (const w of ['m', 'a']) p.punten[w] += (s[w] || 0) * WAARDE[spel] + (s.gelijk || 0) }
  uitreiken(p, {}, op, 999)
  return stand.prijzen = p
}
// Beloningen: kistjes met stickers voor het album, extra punten, een dubbelaar of een titel.
const SERIE = [['Katten', '🐈 🐈‍⬛ 😺 😻 😼 🙀 😾 🐾'], ['Lekkers', '🥞 🍕 🍦 🧇 🍩 🥨 🍿 🧁'], ['Japan', '🗾 🗻 🍣 🏯 🎏 🍡 🎎 🚅'], ['Spelen', '🎲 🃏 🧩 🎯 🕹️ 🎳 🪀 🏓'], ['Ruimte', '🚀 🪐 🌙 ☄️ 🛸 👩‍🚀 🔭 🌌'], ['Beesten', '🦊 🦔 🐙 🦉 🐢 🦦 🐝 🦄']]
export const ALBUM = SERIE.map(([n, l]) => ({ n, l: l.split(' ') }))
export const TITELS = ['de Onverslagene', 'Baas van de Bank', 'Meester Dobbelaar', 'Hare of Zijne Majesteit', 'Kattenfluisteraar', 'Schrik van de Spelletjestafel', 'de Strateeg', 'Professor Geluk', 'Kampioen Slechte Verliezer', 'Snackmeester', 'de Bluffer', 'Ridder van de Ronde Tafel', 'Het Orakel', 'Troonopvolger', 'de Nachtuil', 'Koning van de Kruisjes', 'Opperhoofd Gezelligheid', 'de Ongelooflijke', 'Minister van Snoep', 'Vals Spelen Is Ook Een Talent']
const spullen = (p, w) => ((p.spullen ||= {})[w] ||= { kistjes: 1, stickers: {}, titels: [], titel: null, dubbel: 0, aan: false, series: [] }), spul = (p, w) => spullen(p, w), kistje = (p, w, waarom) => { const s = spullen(p, w); s.kistjes++; s.waarom = waarom }
/// Opent een kistje. Alles wat eruit komt, is nieuw of iets waard. Dubbele stickers worden punten.
export function openKistje(p, w, { maand, op = Date.now(), id = () => crypto.randomBytes(6).toString('hex'), rol = n => crypto.randomInt(n) }) {
  const s = spullen(p, w); if (s.kistjes < 1) return false; s.kistjes--
  const k = rol(100), over = TITELS.filter(t => !s.titels.includes(t)); let uit
  if (k < 10) { s.dubbel++; uit = { soort: 'dubbel', e: '⏫', t: 'Een dubbelaar! Zet hem aan voor een potje, en als je wint telt het dubbel.' } }
  else if (k < 25) { const n = 3 + rol(6); klaar(p, w, n, 'Uit een kistje', '🧰', maand, op, id); uit = { soort: 'punten', e: '🪙', t: `${n} punten. Haal ze op bij je beloningen.` } }
  else if (k < 37 && over.length) { const t = over[rol(over.length)]; s.titels.push(t); uit = { soort: 'titel', e: '🎗️', t: `Een titel: ${t}. Zet hem achter je naam als je durft.` } }
  else {
    const alle = ALBUM.flatMap(x => x.l), nieuw = alle.filter(x => !s.stickers[x]), x = nieuw.length && rol(100) < 75 ? nieuw[rol(nieuw.length)] : alle[rol(alle.length)], dubbel = !!s.stickers[x]; s.stickers[x] = (s.stickers[x] || 0) + 1
    if (dubbel) { klaar(p, w, 1, 'Dubbele sticker', x, maand, op, id); uit = { soort: 'sticker', e: x, t: 'Die had je al. Je krijgt er een punt voor.' } }
    else { const serie = ALBUM.find(y => y.l.includes(x)), vol = serie.l.every(y => s.stickers[y]) && !s.series.includes(serie.n); uit = { soort: 'sticker', e: x, t: `Nieuwe sticker voor de serie ${serie.n}.` }; if (vol) { s.series.push(serie.n); const l = [...GROOT], keuze = []; while (keuze.length < 3) keuze.push(l.splice(rol(l.length), 1)[0]); p.bonnen.unshift({ id: id(), w, tekst: '', keuze, groot: true, op, gebruikt: 0, gedaan: 0 }); uit.t = `De serie ${serie.n} is vol! Je mag een grote prijs kiezen.`; uit.vol = true } }
  }
  return uit
}
export function zetDubbel(p, w) { const s = spullen(p, w); if (s.aan) { s.aan = false; s.dubbel++; return } if (s.dubbel < 1) return false; s.dubbel--; s.aan = true }
export function kiesTitel(p, w, t) { const s = spullen(p, w); if (t !== null && !s.titels.includes(t)) return false; s.titel = t }
/// Kijkt welke medailles erbij komen. info gaat over het spel dat net klaar is, of is leeg.
/// Er komen er hooguit twee tegelijk per persoon. De rest ligt klaar en komt na een volgend potje, zo blijft elke medaille leuk.
export const PERKEER = 2
export function uitreiken(p, info, op = Date.now(), max = PERKEER) {
  const bij = [], wacht = p.wacht ||= { m: [], a: [] }
  for (const w of ['m', 'a']) {
    const nu = MEDAILLES.filter(([m, , , , test]) => !p.medailles[w][m] && !wacht[w].includes(m) && test(p, w, info)).map(m => m[0]), rij = [...nu, ...wacht[w].filter(m => !p.medailles[w][m])]
    for (const m of rij.splice(0, max)) { p.medailles[w][m] = op; bij.push({ w, id: m }); if (Object.keys(p.medailles[w]).length % 5 === 0) kistje(p, w, 'vijf medailles') } wacht[w] = rij
  }
  return bij
}
/// Sluit maanden af die voorbij zijn: wie de meeste punten had, krijgt de beker.
export function bekers(p, maand, op = Date.now()) { for (const [m, s] of Object.entries(p.maanden)) if (m < maand && s.beker === undefined) { for (const w of ['m', 'a']) for (const x of p.open?.[w] || []) if (x.maand === m) { s[w] += x.n; x.maand = null } s.beker = s.m === s.a ? 'gelijk' : s.m > s.a ? 'm' : 'a'; if (s.beker !== 'gelijk') p.medailles[s.beker].beker ||= op } }
/// Om de vijfentwintig punten mag je een waardebon kiezen uit drie. Bij elke honderd is het een grote.
export const niveaus = [[0, 'Toeschouwer'], [10, 'Pion'], [25, 'Dobbelaar'], [50, 'Speelvogel'], [100, 'Kaartridder'], [175, 'Tafelbaas'], [275, 'Spelmeester'], [400, 'Grootmeester'], [600, 'Orakel van de bank'], [850, 'Keizer van de keukentafel'], [1200, 'Levende legende'], [2000, 'Hier wordt een straat naar vernoemd']]
function geef(p, w, n, maand, op, id) {
  const was = p.punten[w], bonnen = []; p.punten[w] += n; if (maand) (p.maanden[maand] ||= { m: 0, a: 0 })[w] += n
  // Een niveau omhoog? Dan staat er een kistje klaar.
  if (niveaus.filter(([v]) => v <= p.punten[w]).length > niveaus.filter(([v]) => v <= was).length) kistje(p, w, 'een nieuw niveau')
  for (let i = Math.floor(was / PER_BON) + 1; i <= Math.floor(p.punten[w] / PER_BON); i++) {
    const groot = i * PER_BON % 100 === 0, l = groot ? GROOT : [...BONNEN, ...p.eigen], oud = p.bonnen.slice(0, 12).flatMap(b => [b.tekst, ...(b.keuze || [])]), vers = l.filter(t => !oud.includes(t)), uit = vers.length >= 3 ? vers : [...l], keuze = []
    while (keuze.length < 3) keuze.push(uit.splice(crypto.randomInt(uit.length), 1)[0])
    const b = { id: id(), w, tekst: '', keuze, groot, op, gebruikt: 0, gedaan: 0 }; p.bonnen.unshift(b); bonnen.push(b); if (groot) p.groot = { ...p.groot, [w]: (p.groot?.[w] || 0) + 1 }
  }
  return bonnen
}
/// Gewonnen punten liggen klaar tot je ze zelf ophaalt.
const klaar = (p, w, n, t, e, maand, op, id) => { const l = (p.open ||= { m: [], a: [] })[w]; l.push({ id: id(), n, t, e, maand, op }); if (l.length > 60) { const [a, b] = l.splice(0, 2); l.unshift({ ...b, n: a.n + b.n, t: 'Eerdere potjes', e: '🎲' }) } }
export function claim(p, w, welk, { maand, op = Date.now(), id = () => crypto.randomBytes(6).toString('hex') }) {
  const l = p.open?.[w] || [], pak = welk === 'alles' ? l : l.filter(x => x.id === welk); if (!pak.length) return false
  const bonnen = pak.flatMap(x => geef(p, w, x.n, x.maand === null || p.maanden[x.maand]?.beker !== undefined ? null : x.maand || maand, op, id)); p.open[w] = l.filter(x => !pak.includes(x)); return { n: pak.reduce((n, x) => n + x.n, 0), bonnen: bonnen.length }
}
export function win(stand, spel, uit, x, { maand, uur, dag, max = PERKEER, op = Date.now(), id = () => crypto.randomBytes(6).toString('hex') }) {
  const p = kast(stand, op); bekers(p, maand, op)
  const s = p.per[spel] ||= { m: 0, a: 0, gelijk: 0 }, erbij = { m: 0, a: 0 }; if (!['m', 'a', 'gelijk', 'samen', 'verloren'].includes(uit)) return null
  // Samen tegen het spel: allebei de volle punten, of allebei eentje voor de moeite. De reeks van wie er wint, blijft staan.
  s[uit] = (s[uit] || 0) + 1; if (uit === 'samen' || uit === 'verloren') { erbij.m = erbij.a = uit === 'samen' ? WAARDE[spel] || 1 : 1; p.samenreeks = uit === 'samen' ? (p.samenreeks || 0) + 1 : 0 } else if (uit === 'gelijk') { erbij.m = erbij.a = 1; p.reeks = { w: null, n: 0 } } else { erbij[uit] = WAARDE[spel] || 1; p.reeks = p.reeks.w === uit ? { w: uit, n: p.reeks.n + 1 } : { w: uit, n: 1 } }
  // Wie een dubbelaar had klaargezet en wint, krijgt twee keer zoveel.
  const dubbel = []; for (const w of ['m', 'a']) { if (p.spullen?.[w]?.aan && (uit === w || uit === 'samen')) { erbij[w] *= 2; p.spullen[w].aan = false; dubbel.push(w) } if (erbij[w]) klaar(p, w, erbij[w], spel, null, maand, op, id) }
  const gehaald = []
  if (dag) {
    // Van de laatste twee weken blijft bewaard wat er gespeeld is. Daar worden de uitdagingen uit geteld.
    const grens = new Date(Date.parse(dag + 'T12:00:00Z') - 14 * 864e5).toISOString().slice(0, 10); p.potjes = [...(p.potjes || []).filter(y => y.dag > grens), { ...structuredClone(x), spel, uit, uur, dag }]; p.dagen = [...new Set([...(p.dagen || []), dag])].slice(-500)
    const g = p.gehaald ||= { m: {}, a: {} }, t = p.uitgedaagd ||= { m: 0, a: 0, dag: { m: 0, a: 0 }, week: { m: 0, a: 0 } }, lijst = uitdaging.stand(p, dag)
    for (const w of ['m', 'a']) { const nu = {}; for (const u of lijst) if (u.ver[w] >= u.n && !g[w][u.sleutel] && !nu[u.soort]) { nu[u.soort] = true /* per potje hooguit één van de dag en één van de week */; g[w][u.sleutel] = op; t[w]++; klaar(p, w, u.punten, u.t, u.e, maand, op, id); gehaald.push({ w, e: u.e, t: u.t, punten: u.punten }); const deel = lijst.filter(y => y.soort === u.soort); if (deel.every(y => g[w][y.sleutel])) { t[u.soort][w]++; kistje(p, w, u.soort === 'dag' ? 'alle uitdagingen van vandaag' : 'alle uitdagingen van de week') } } for (const k of Object.keys(g[w])) if (g[w][k] < op - 21 * 864e5) delete g[w][k] }
  }
  p.bonnen = p.bonnen.filter((b, i) => i < 100 || !b.gedaan)
  const medailles = uitreiken(p, { spel, uit, uur, dag, ...x, dubbel }, op, max)
  p.nr++; p.laatst = { nr: p.nr, spel, uit, erbij, medailles, gehaald, dubbel, bonnen: [], reeks: ['samen', 'verloren'].includes(uit) ? 0 : p.reeks.n, op }
  p.log.unshift({ spel, uit, erbij, dag, op }); p.log = p.log.slice(0, 60); return p.laatst
}
/// De winnaar kiest er een uit drie.
export function kies(p, id, w, i) { const b = p.bonnen.find(b => b.id === id); if (!b || b.w !== w || b.tekst || !b.keuze?.[i]) return false; b.tekst = b.keuze[i]; delete b.keuze }
const rang = n => { const i = niveaus.findLastIndex(([v]) => n >= v), volgende = niveaus[i + 1]; return { naam: niveaus[i][1], nr: i + 1, van: niveaus[i][0], tot: volgende?.[0] ?? null, hierna: volgende?.[1] ?? null } }
export const voor = (p, maand, dag) => ({ uitdagingen: dag ? uitdaging.stand(p, dag).map(u => ({ ...u, klaar: { m: !!p.gehaald?.m[u.sleutel], a: !!p.gehaald?.a[u.sleutel] } })) : [], uitgedaagd: { m: p.uitgedaagd?.m || 0, a: p.uitgedaagd?.a || 0 }, rang: { m: rang(p.punten.m), a: rang(p.punten.a) }, punten: p.punten, per: p.per, maand: p.maanden[maand] || { m: 0, a: 0 }, bekers: Object.entries(p.maanden).filter(([m, s]) => m < maand && s.beker).map(([m, s]) => ({ m, w: s.beker, punten: [s.m, s.a] })).slice(-12), medailles: p.medailles, soorten: GROEPEN.flatMap(([groep, l]) => l.map(([id, e, n, u, , geheim]) => geheim && !p.medailles.m[id] && !p.medailles.a[id] ? { id, groep, e: '❔', n: 'Geheim', u: 'Merk je vanzelf', geheim } : { id, groep, e, n, u })), bonnen: p.bonnen.slice(0, 30), eigen: p.eigen, reeks: p.reeks, laatst: p.laatst, log: p.log.slice(0, 12), waarde: WAARDE, perbon: PER_BON, open: p.open || { m: [], a: [] }, wacht: { m: p.wacht?.m.length || 0, a: p.wacht?.a.length || 0 }, spullen: { m: spul(p, 'm'), a: spul(p, 'a') }, album: ALBUM })
