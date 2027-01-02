// Samen: klusjes, films kiezen, uitjes, aftellen en spelletjes voor twee, op je eigen server.
// Sleutels staan in instellingen.json op de server en komen nooit in de webpagina of de app terecht.
import http from 'node:http'
import fs from 'node:fs'
import path from 'node:path'
import crypto from 'node:crypto'
import { zaken } from './moordspel.mjs'
import { opdrachten, porren } from './moordextra.mjs'
import * as galg from './galgje.mjs'
import * as faceid from './sleutel.mjs'
import * as yahtzee from './yahtzee.mjs'
import * as schets from './schets.mjs'
import * as dertig from './dertig.mjs'
import * as kent from './kent.mjs'
import * as zee from './zeeslag.mjs'
import * as woordduel from './woordduel.mjs'
import * as quiz from './quiz.mjs'
import * as katten from './katten.mjs'
import * as golf from './golf.mjs'
import * as bke from './bke.mjs'
import * as keer from './keer.mjs'
import { SPEL, TEGELS } from './nieuwespellen.mjs'
import * as pesten from './pesten.mjs'
import * as wieben from './wieben.mjs'
import * as prijzen from './prijzen.mjs'
import { ideeen } from './ideeen.mjs'

const MAP = process.env.DATA || '/data', POORT = Number(process.env.POORT || 8377), HIER = import.meta.dirname
const inst = JSON.parse(fs.readFileSync(path.join(MAP, 'instellingen.json'), 'utf8'))
const TEST = process.env.TEST === '1'
const nu = () => TEST && globalThis.klok ? globalThis.klok : Date.now()
const TZ = 'Europe/Amsterdam'
const delen = (t = nu()) => Object.fromEntries(new Intl.DateTimeFormat('en-CA', { timeZone: TZ, year: 'numeric', month: '2-digit', day: '2-digit', hour: '2-digit', minute: '2-digit', hourCycle: 'h23' }).formatToParts(new Date(t)).map(p => [p.type, p.value]))
export const dag = (t = nu()) => { const d = delen(t); return `${d.year}-${d.month}-${d.day}` }
const minuut = (t = nu()) => { const d = delen(t); return Number(d.hour) * 60 + Number(d.minute) }
/// 1 = maandag, 7 = zondag
const weekdag = d => new Date(d + 'T12:00:00Z').getUTCDay() || 7
const plus = (d, n) => new Date(Date.parse(d + 'T12:00:00Z') + n * 864e5).toISOString().slice(0, 10)
const verschil = (a, b) => Math.round((Date.parse(b + 'T12:00:00Z') - Date.parse(a + 'T12:00:00Z')) / 864e5)
const maandag = d => plus(d, 1 - weekdag(d))
const id = () => crypto.randomBytes(6).toString('hex')

// MARK: Bewaren

const BESTAND = path.join(MAP, 'stand.json')
const leeg = () => ({
  klusjes: [
    { id: 'kattenbak', naam: 'Kattenbak verschonen', icoon: '🐈', soort: 'dagen', dagen: [2, 6], uur: 19, punten: 3 },
    { id: 'fontein', naam: 'Drinkfontein schoonmaken', icoon: '💧', soort: 'weekend', uur: 11, punten: 2 },
    { id: 'dweilen', naam: 'Dweilen', icoon: '🧽', soort: 'vrij', elke: 7, uur: 11, punten: 4 },
  ],
  gedaan: [], uitstel: {}, gemeld: {}, uitjes: [], aftellen: [], swipes: {}, matches: [], stappen: { m: {}, a: {} }, reis: null, vrij: [], bezet: [],
  raden: [{ id: 'afwas', naam: 'Wie doet de afwas?', opties: [inst.namen?.m || 'M', inst.namen?.a || 'A'] }, { id: 'eten', naam: 'Wat eten we?', opties: ['Pasta', 'Rijst', 'Soep', 'Ovenschotel', 'Wraps', 'Restjes'] }, { id: 'film', naam: 'Welke film?', soort: 'films', opties: [] }],
  gedraaid: {}, daden: [], prijs: {}, spel: null, uitslagen: [], briefjes: [], maaltijden: [], voorraad: [], producten: {}, koken: null, steam: { wens: [], prijs: {}, op: '' },
})
let stand
/// Is het bestand kapot, dan de nieuwste dagkopie. Nooit stilletjes leeg beginnen, want dan is alles kwijt.
export function laad(map = MAP) {
  const f = path.join(map, 'stand.json'), k = path.join(map, 'kopie')
  if (!fs.existsSync(f) && !fs.existsSync(k)) return leeg()
  for (const pad of [f, ...(fs.existsSync(k) ? fs.readdirSync(k).sort().reverse().map(x => path.join(k, x)) : [])]) {
    try { const j = JSON.parse(fs.readFileSync(pad, 'utf8')); if (!j || typeof j !== 'object' || Array.isArray(j)) throw new Error('geen gegevens'); if (pad !== f) console.log('Gegevens teruggezet uit', path.basename(pad)); return { ...leeg(), ...j } } catch (e) { console.log('Lezen lukt niet:', path.basename(pad), e.message); if (pad === f && fs.existsSync(f)) try { fs.copyFileSync(f, f + '.kapot') } catch { /* dan niet */ } }
  }
  return leeg()
}
stand = laad(); prijzen.kast(stand)
let wacht
function bewaar() {
  clearTimeout(wacht)
  wacht = setTimeout(schrijf, TEST ? 0 : 400)
  for (const r of luisteraars) r.write('data: nieuw\n\n')
}
function schrijf() {
  fs.writeFileSync(BESTAND + '.nieuw', JSON.stringify(stand), { mode: 0o600 }); fs.renameSync(BESTAND + '.nieuw', BESTAND)
  const kopie = path.join(MAP, 'kopie'), vandaag = path.join(kopie, `stand-${dag()}.json`)
  if (!fs.existsSync(vandaag)) { fs.mkdirSync(kopie, { recursive: true }); fs.copyFileSync(BESTAND, vandaag); for (const oud of fs.readdirSync(kopie).sort().slice(0, -14)) fs.rmSync(path.join(kopie, oud)) }
}
const luisteraars = new Set()

// MARK: Klusjes

/// De dag waarop een klusje aan de beurt is, gezien vanaf vandaag. Een gemiste beurt blijft staan tot hij gedaan is.
export function beurt(k, vandaag, s = stand) {
  const laatst = s.gedaan.filter(g => g.klus === k.id).map(g => dag(g.op)).sort().at(-1)
  if (k.soort === 'dagen') {
    // De laatste vaste dag tot en met vandaag die nog niet is gedaan, en anders de volgende.
    for (let i = 0; i < 7; i++) { const d = plus(vandaag, -i); if (k.dagen.includes(weekdag(d))) { if (!laatst ? i === 0 : laatst < d) return d; break } }
    for (let i = 1; i <= 7; i++) { const d = plus(vandaag, i); if (k.dagen.includes(weekdag(d))) return d }
  }
  if (k.soort === 'weekend') {
    const zat = plus(maandag(vandaag), 5)
    if (vandaag >= zat) return laatst && laatst >= zat ? plus(zat, 7) : zat
    return zat
  }
  const elke = k.elke || 7, vanaf = laatst ? plus(laatst, elke) : vandaag
  if (k.soort !== 'vrij') return vanaf
  // Een vrije dag volgens het rooster; weet de app dat niet, dan de zaterdag.
  const start = vanaf > vandaag ? vanaf : vandaag
  const vrij = (s.vrij || []).filter(d => d >= start && d <= plus(start, 6)).sort()[0]
  if (vrij) return vrij
  if ((s.bezet || []).length && weekdag(start) < 6) { for (let i = 0; i < 7; i++) { const d = plus(start, i); if (!s.bezet.includes(d)) return d } }
  for (let i = 0; i < 7; i++) { const d = plus(start, i); if (weekdag(d) === 6) return d }
}
function klusjes(vandaag = dag()) {
  return stand.klusjes.map(k => {
    const op = beurt(k, vandaag), uit = stand.uitstel[k.id], laatst = stand.gedaan.filter(g => g.klus === k.id).sort((a, b) => b.op - a.op)[0]
    const dan = uit && uit > vandaag && op <= vandaag ? uit : op
    return { ...k, op: dan, nu: dan <= vandaag, telaat: dan < vandaag ? verschil(dan, vandaag) : 0, laatst: laatst ? { wie: laatst.wie, op: laatst.op } : null }
  }).sort((a, b) => a.op.localeCompare(b.op))
}
function klaar(klus, wie) {
  const k = stand.klusjes.find(k => k.id === klus)
  if (!k) return false
  // Twee keer tikken telt één keer.
  if (stand.gedaan.some(g => g.klus === klus && nu() - g.op < 60 * 60e3)) return true
  stand.gedaan.push({ id: id(), klus, naam: k.naam, wie, op: nu(), punten: k.punten || 1 })
  stand.gedaan = stand.gedaan.slice(-1500)
  delete stand.uitstel[klus]
  bewaar(); return true
}

// MARK: Tegen elkaar

const STAP = 2000 // zoveel stappen is één punt
function week(van = maandag(dag())) {
  const tot = plus(van, 7), uit = {}
  for (const w of ['m', 'a']) {
    const klus = stand.gedaan.filter(g => g.wie === w && dag(g.op) >= van && dag(g.op) < tot), stappen = Object.entries(stand.stappen[w] || {}).filter(([d]) => d >= van && d < tot).reduce((n, [, v]) => n + v, 0)
    uit[w] = { klusjes: klus.length, stappen, punten: klus.reduce((n, g) => n + (g.punten || 1), 0) + Math.floor(stappen / STAP) }
  }
  return { van, ...uit, winnaar: uit.m.punten === uit.a.punten ? null : uit.m.punten > uit.a.punten ? 'm' : 'a' }
}
function wedstrijd() {
  const deze = week(), vorige = week(plus(deze.van, -7))
  return { deze, vorige, kiezer: vorige.winnaar }
}

// MARK: Films

let films = [], filmsOp = 0
const jelly = p => fetch(inst.jellyfin.adres + p, { headers: { Authorization: `MediaBrowser Token="${inst.jellyfin.sleutel}"` }, signal: AbortSignal.timeout(15000) })
async function laadFilms() {
  if (nu() - filmsOp < 30 * 60e3 && films.length) return films
  const lijst = []
  try {
    const gebruiker = (await (await jelly('/Users')).json())[0]?.Id
    const r = await (await jelly(`/Items?Recursive=true&IncludeItemTypes=Movie&Fields=Genres,Overview&Limit=500${gebruiker ? `&userId=${gebruiker}&IsPlayed=false` : ''}`)).json()
    for (const f of r.Items || []) lijst.push({ id: 'j' + f.Id, titel: f.Name, jaar: f.ProductionYear, tekst: (f.Overview || '').slice(0, 400), soort: (f.Genres || []).slice(0, 3), duur: Math.round((f.RunTimeTicks || 0) / 6e8), cijfer: f.CommunityRating ? Math.round(f.CommunityRating * 10) / 10 : null, thuis: true })
  } catch (e) { console.log('Jellyfin:', e.message) }
  try {
    for (const n of [1, 2]) {
      const r = await (await fetch(`${inst.seerr.adres}/api/v1/discover/movies?page=${n}&language=nl`, { headers: { 'X-Api-Key': inst.seerr.sleutel }, signal: AbortSignal.timeout(15000) })).json()
      for (const f of r.results || []) if (f.posterPath && !f.adult && !lijst.some(l => l.titel === f.title)) lijst.push({ id: 't' + f.id, titel: f.title, jaar: Number((f.releaseDate || '').slice(0, 4)) || null, tekst: (f.overview || '').slice(0, 400), soort: [], cijfer: f.voteAverage ? Math.round(f.voteAverage * 10) / 10 : null, poster: f.posterPath, thuis: false })
    }
  } catch (e) { console.log('Seerr:', e.message) }
  if (lijst.length) { films = lijst; filmsOp = nu() }
  return films
}
function volgende(wie) {
  const open = films.filter(f => stand.swipes[f.id]?.[wie] === undefined)
  // Wat de ander al leuk vond komt eerst, zodat een match snel komt. Daarna films die thuis klaarstaan.
  const ander = wie === 'm' ? 'a' : 'm', gewicht = f => (stand.swipes[f.id]?.[ander] === 1 ? 0 : 2) + (f.thuis ? 0 : 1)
  return open.map((f, i) => [gewicht(f), i, f]).sort((a, b) => a[0] - b[0] || a[1] - b[1]).slice(0, 20).map(x => x[2])
}

// MARK: Uitjes

let weer = { op: 0, dagen: {} }
async function laadWeer() {
  if (!inst.plek || nu() - weer.op < 3 * 36e5) return weer.dagen
  try {
    const r = await (await fetch(`https://api.open-meteo.com/v1/forecast?latitude=${inst.plek.lat}&longitude=${inst.plek.lon}&daily=weather_code,temperature_2m_max,precipitation_probability_max&timezone=Europe%2FAmsterdam&forecast_days=14`, { signal: AbortSignal.timeout(12000) })).json()
    weer = { op: nu(), dagen: Object.fromEntries(r.daily.time.map((d, i) => [d, { max: Math.round(r.daily.temperature_2m_max[i]), regen: r.daily.precipitation_probability_max[i] ?? 0, code: r.daily.weather_code[i] }])) }
  } catch (e) { console.log('Weer:', e.message) }
  return weer.dagen
}
export function verras(vandaag, dagen, s, gooi = Math.random) {
  const kan = []
  for (let i = 0; i < 14; i++) { const d = plus(vandaag, i); if (s.vrij?.length ? s.vrij.includes(d) : weekdag(d) > 5) kan.push(d) }
  if (!kan.length) kan.push(plus(vandaag, 6 - Math.min(weekdag(vandaag), 6)))
  const op = kan[Math.floor(gooi() * Math.min(kan.length, 4))], w = dagen[op], nat = w ? w.regen >= 50 : false, koud = w ? w.max < 6 : false
  const eigen = s.uitjes.filter(u => !u.geweest).map(u => ({ titel: u.naam, tekst: u.notitie || 'Van jullie eigen lijst.', binnen: u.binnen, uitje: u.id, link: u.link }))
  const past = l => l.filter(x => x.binnen === undefined || (nat || koud ? x.binnen : true))
  const lijst = eigen.length && gooi() < 0.6 && past(eigen).length ? past(eigen) : past(ideeen)
  const k = lijst[Math.floor(gooi() * lijst.length)]
  return { op, weer: w || null, titel: k.titel, tekst: k.tekst, uitje: k.uitje || null, link: k.link || null, tip: nat ? 'Neem een paraplu mee, of ga vroeg naar binnen.' : koud ? 'Muts op, en onderweg iets warms.' : w && w.max >= 25 ? 'Water mee en smeren.' : 'Gewoon gaan. Wat kan er misgaan.' }
}

// MARK: Naar Home Assistant

async function meld(bericht) {
  if (!inst.meldpunt) return
  if (TEST) { (globalThis.verstuurd ??= []).push(bericht); return }
  try { await fetch(inst.meldpunt, { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(bericht), signal: AbortSignal.timeout(10000) }) } catch (e) { console.log('Melding:', e.message) }
}
const naam = w => inst.namen?.[w] || (w === 'm' ? 'M' : 'A')

/// Een melding op de telefoon van Martijn als zijn partner iets achterlaat. Wat hij zelf doet, weet hij al.
function seintje(w, titel, bericht) { if (w === 'a' && mag('seintje', 12, 36e5)) meld({ soort: 'huis', titel, bericht: bericht.slice(0, 200), link: 'homehub://samen' }) }

const grap = {
  kattenbak: ['De katten hebben een klacht ingediend.', 'Je ruikt het of je ruikt het niet. Vandaag is het zaterdag of dinsdag, dus je ruikt het.', 'Vrijwilligers gezocht. Er is er maar één komen opdagen: jij.'],
  fontein: ['De katten drinken uit een fontein. Jij uit de kraan. Toch moet jij hem schoonmaken.', 'Vers water, schone fontein, tevreden directie.'],
  dweilen: ['Je bent vrij. Dat dacht de vloer ook.', 'De vloer vraagt nergens om. Hij kijkt alleen maar.'],
}
const kies = (lijst, d = dag()) => lijst[[...d].reduce((n, c) => (n * 31 + c.charCodeAt(0)) >>> 0, 7) % lijst.length]

let laatsteDag = dag()
/// Eén keer per minuut: is er iets te melden?
export async function tik() {
  const vandaag = dag(), m = minuut()
  // Na middernacht moet de tablet ook weten dat het morgen is geworden.
  if (laatsteDag !== vandaag) { laatsteDag = vandaag; for (const r of luisteraars) r.write('data: nieuw\n\n') }
  schetsTijd(); dertigTijd(); quizTijd()
  for (const k of klusjes(vandaag)) {
    // Pas op de afgesproken tijd, één keer per dag, en nooit in de nacht.
    if (!k.nu || m < k.uur * 60 || m >= 23 * 60 || stand.gemeld[k.id] === vandaag) continue
    stand.gemeld[k.id] = vandaag; bewaar()
    await meld({ soort: 'klusje', klus: k.id, titel: k.naam, bericht: k.telaat ? `Dit stond ${k.telaat === 1 ? 'gisteren' : `${k.telaat} dagen geleden`} al op de planning. Ik zeg verder niets.` : kies(grap[k.id] || ['Het wordt er niet minder van als je wacht.']), link: 'homehub://klusjes' })
  }
  if (m >= 22 * 60 && m < 23 * 60 && stand.gemeld.verslag !== vandaag) {
    stand.gemeld.verslag = vandaag; bewaar()
    const v = verslag(vandaag)
    if (v) await meld({ soort: 'verslag', titel: 'Dagverslag van je huis', bericht: v, link: 'homehub://dagverslag' })
  }
  const over = bijnaOver(vandaag, 2)
  if (over.length && m >= 16 * 60 && m < 21 * 60 && stand.gemeld.voorraad !== vandaag) {
    stand.gemeld.voorraad = vandaag; bewaar()
    await meld({ soort: 'huis', titel: over.length === 1 ? 'Dit moet op' : 'Deze moeten op', bericht: `${over.slice(0, 4).map(v => v.naam).join(', ')}. ${kies(['Vanavond eten we dus dat.', 'Het kijkt je al een week aan.', 'Morgen is het een wetenschappelijk experiment.'])}`, link: 'homehub://voorraad' })
  }
  if (stand.steam.wens.length && m >= 19 * 60 + 15 && m < 22 * 60 && stand.steam.op !== vandaag) await steamKijk(vandaag)
  if (stand.koken && nu() - stand.koken.op > 6 * 36e5) { stand.koken = null; bewaar() }
  if (weekdag(vandaag) === 7 && m >= 17 * 60 && m < 22 * 60 && stand.gemeld.week !== vandaag) {
    stand.gemeld.week = vandaag; bewaar()
    await meld({ soort: 'week', titel: 'Je week in het kort', bericht: weekbericht(vandaag), link: 'homehub://week' })
  }
}
export function verslag(d = dag()) {
  const daden = stand.daden.filter(x => dag(x.op) === d), klus = stand.gedaan.filter(g => dag(g.op) === d)
  if (!daden.length && !klus.length) return null
  const samen = new Map(); for (const x of daden) samen.set(x.tekst, (samen.get(x.tekst) || 0) + 1)
  const regels = [...samen].slice(0, 5).map(([t, n]) => n > 1 ? `${t} (${n} keer)` : t)
  const slot = kies(['Graag gedaan.', 'Applaus is niet nodig, maar wordt gewaardeerd.', 'Jullie sliepen, aten en waren er ook.', 'Morgen doe ik het weer. Ik heb geen keus.', 'Tot zover mijn sociale leven.'], d)
  return [daden.length ? `Ik deed vandaag ${daden.length === 1 ? 'één ding' : `${daden.length} dingen`}: ${regels.join(', ')}.` : 'Ik deed vandaag niets, en dat ging prima.', klus.length ? `Jullie deden ook wat: ${klus.map(g => `${naam(g.wie)} ${g.naam.toLowerCase()}`).join(', ')}.` : '', slot].filter(Boolean).join(' ')
}
function weekbericht(vandaag) {
  const komt = klusjes(vandaag).filter(k => k.op <= plus(vandaag, 7)).length, tel = stand.aftellen.filter(a => a.op >= vandaag && a.op <= plus(vandaag, 7)), w = week()
  const werk = (stand.bezet || []).filter(d => d > vandaag && d <= plus(vandaag, 7)).length
  return [stand.bezet?.length ? `${werk || 'geen'} ${werk === 1 ? 'werkdag' : 'werkdagen'}` : '', `${komt || 'geen'} ${komt === 1 ? 'klusje' : 'klusjes'}`, tel.length ? tel.map(a => a.titel).join(' en ') : '', w.winnaar ? `${naam(w.winnaar)} wint deze week en kiest de film` : 'het staat gelijk, dus niemand kiest de film'].filter(Boolean).join(', ').replace(/^./, c => c.toUpperCase()) + '.'
}

// MARK: Huis

/// Licht, tv en muziek. Home Assistant vertelt de stand en voert alleen uit wat hier en daar op de lijst staat. De voordeur loopt apart, zie deur().
let huis = null, huisGevraagd = 0
const teller = new Map()
/// Hooguit n keer per periode, per persoon.
function mag(sleutel, n, ms) { const l = (teller.get(sleutel) || []).filter(t => nu() - t < ms); if (l.length >= n) return false; l.push(nu()); teller.set(sleutel, l); return true }
function vraagHuis() { if (nu() - huisGevraagd < 4000) return; huisGevraagd = nu(); meld({ soort: 'bediening', knop: 'stand', waarde: '' }) }
const AANUIT = ['woonkamer', 'plafond', 'keuken', 'haken', 'tv', 'apple'], FEL = ['woonkamer_fel', 'plafond_fel', 'keuken_fel', 'muziek_volume'], TIK = ['tv_harder', 'tv_zachter', 'apple_speel', 'muziek_speel', 'muziek_volgende', 'muziek_vorige', 'spel_zachter', 'spel_harder']
function bedien(b, w) {
  const k = b.knop; let waarde = ''
  if (AANUIT.includes(k)) waarde = b.waarde === true ? 'aan' : b.waarde === false ? 'uit' : null
  else if (FEL.includes(k)) waarde = Number.isFinite(b.waarde) ? String(Math.min(Math.max(Math.round(b.waarde), 1), 100)) : null
  else if (!TIK.includes(k)) waarde = null
  if (waarde === null) return false
  if (!mag('huis' + w, 60, 60e3)) return 'Rustig aan, de lampen worden duizelig. Probeer het zo weer.'
  // Vast tonen wat je koos; Home Assistant stuurt daarna de echte stand.
  if (huis) { const [deel, wat] = k.split('_'); if (AANUIT.includes(k)) { if (k === 'haken') huis.haken = waarde === 'aan'; else huis[k].aan = waarde === 'aan' } else if (wat === 'fel') Object.assign(huis[deel], { fel: Number(waarde), aan: true }); else if (k === 'muziek_volume' && huis.muziek) huis.muziek.volume = Number(waarde); else if (k === 'muziek_speel' && huis.muziek) huis.muziek.speelt = !huis.muziek.speelt }
  meld({ soort: 'bediening', knop: k, waarde })
}
/// Alleen bekende velden overnemen, zodat een vreemd bericht niets kan toevoegen.
function huisBij(t) {
  let j; try { j = JSON.parse(t) } catch { return }
  const lamp = x => ({ aan: !!x?.aan, er: x?.er !== false, fel: Math.min(Math.max(Math.round(Number(x?.fel)) || 0, 0), 100) }), m = j.muziek
  huis = { woonkamer: lamp(j.woonkamer), plafond: lamp(j.plafond), keuken: lamp(j.keuken), haken: !!j.haken, tv: { aan: !!j.tv?.aan }, apple: { aan: !!j.apple?.aan, speelt: !!j.apple?.speelt, titel: tekst(j.apple?.titel, 80) }, muziek: m ? { speelt: !!m.speelt, titel: tekst(m.titel, 80), artiest: tekst(m.artiest, 80), op: tekst(m.op, 40), volume: Math.min(Math.max(Math.round(Number(m.volume)) || 0, 0), 100) } : null }
  for (const r of luisteraars) r.write('data: nieuw\n\n')
}

// MARK: Picnic en recepten

/// De winkelwagen van Picnic, via Home Assistant. Erin leggen kan, weghalen en bestellen niet.
let picnic = null, picnicGevraagd = 0
function vraagPicnic() { if (nu() - picnicGevraagd < 10000) return; picnicGevraagd = nu(); meld({ soort: 'bediening', knop: 'picnic', waarde: '' }) }
function picnicBij(t) {
  let j; try { j = JSON.parse(t) } catch { return }
  picnic = { er: j.er !== false, n: Math.max(Number(j.n) || 0, 0), totaal: Math.max(Number(j.totaal) || 0, 0), items: (Array.isArray(j.items) ? j.items : []).slice(0, 60).map(x => tekst(x, 80)).filter(Boolean), op: nu() }
  // Een volle wagen die ineens leeg is, is meestal een bestelling. HomeHub vraagt dan of het in de voorraad mag.
  if (picnic.items.length) { stand.picnicwagen = { items: picnic.items, op: nu() }; bewaar() } else if (picnic.er && stand.picnicwagen?.items.length >= 3) { stand.picnicbesteld = stand.picnicwagen; stand.picnicwagen = null; bewaar() }
  for (const r of luisteraars) r.write('data: nieuw\n\n')
}
function naarPicnic(b, w) {
  const lijst = (Array.isArray(b.producten) ? b.producten : [b.product]).slice(0, 30).map(x => tekst(x, 60).replace(/[^\p{L}\p{N} .,%&'+-]/gu, ' ').replace(/\s+/g, ' ').trim()).filter(x => /\p{L}/u.test(x))
  if (!lijst.length) return 'Vul in wat je nodig hebt.'
  const aantal = Math.min(Math.max(Math.round(Number(b.aantal)) || 1, 1), 10)
  for (const _ of lijst) if (!mag('picnic' + w, 60, 36e5)) return 'Dat is wel heel veel boodschappen in een uur. Probeer het straks weer.'
  for (const waarde of lijst) meld({ soort: 'bediening', knop: 'picnic_erbij', waarde, aantal })
}

const MEALIE = () => inst.mealie?.adres || 'http://192.168.2.63:9925'
const mealie = (pad, o = {}, sleutel = inst.mealie?.sleutel) => fetch(MEALIE() + '/api' + pad, { ...o, headers: { Authorization: 'Bearer ' + sleutel, ...(o.body ? { 'Content-Type': 'application/json' } : {}) }, signal: AbortSignal.timeout(o.body ? 90000 : 15000) })
const kaal = t => String(t || '').toLowerCase().replace(/^https?:\/\/(www\.)?|[?#].*$|\/$/g, '')
const EENHEID = "gram|gr|g|kilo|kg|ml|milliliter|cl|dl|deciliter|liter|l|el|eetlepels?|tl|theelepels?|stuks?|teentjes?|tenen|teen|snuf(?:je)?s?|blik(?:je)?s?|zak(?:je)?s?|pak(?:je)?s?|bos(?:je)?s?|takjes?|plak(?:ken|jes?)?|handvol|scheut(?:je)?|flinke|potjes?|pot|kopjes?|cups?|tbsp|tsp|oz|tablespoons?|teaspoons?|ounces?|pounds?|lbs?|cloves?|pinch(?:es)?|cans?|bakjes?|bak|kuipjes?|krop(?:pen)?|stengels?|blaadjes|cm|grote|groot|kleine|klein|verse|vers|fijngesneden|gesneden|gehakte|gesnipperde?|geraspte?|geperste?|halve|rijpe|middelgrote|biologische|optioneel|naar smaak|ongeveer|ca\\.?"
/// Waar je in de winkel op zoekt: het product zonder hoeveelheid en bereiding.
function zoekwoord(regel) { const t = ' ' + String(regel).replace(/\([^)]*\)/g, ' ').split(',')[0] + ' ', uit = t.replace(/\d+([.,/]\d+)?|[½¼¾⅓⅔⅛]|(?<=\s)-(?=\s)/g, ' ').replace(/\s+/g, '  ').replace(new RegExp(`(?<=\\s)(?:${EENHEID})\\.?(?=\\s)`, 'gi'), ' ').replace(/\s+/g, ' ').trim(); return uit || regel }
const GOED = t => /^[\p{L}\p{N}_-]{1,200}$/u.test(String(t || '')), regelVan = g => tekst([g.display, g.originalText, g.note].find(v => v?.trim()) || g.food?.name || '', 300)
// Buitenlandse recepten gaan meteen naar het Nederlands, via de assistent van Home Assistant. Elk recept één keer.
const wachtend = new Map()
function vertaaldBij(t) {
  const [nr, i, n, stuk = ''] = t.split(' '), v = wachtend.get(nr); if (!v || !(Number(n) <= 40)) return
  v.stukken[Number(i) - 1] = stuk; if (v.stukken.filter(x => x !== undefined).length < Number(n)) return
  if (v.lees) { try { const t_ = Buffer.from(v.stukken.join('').slice(1), 'base64').toString(); v.klaar(v.lees(JSON.parse(t_.slice(t_.indexOf('{'), t_.lastIndexOf('}') + 1)))) } catch { v.klaar(null) } return }
  try { const tekst_ = Buffer.from(v.stukken.join('').slice(1), 'base64').toString(), lijst = JSON.parse(tekst_.slice(tekst_.indexOf('['), tekst_.lastIndexOf(']') + 1)); v.klaar(Array.isArray(lijst) && lijst.length === v.aantal && lijst.every(x => typeof x === 'string' && x.trim()) ? lijst : null) } catch { v.klaar(null) }
}
function vraagVertaling(teksten) {
  const nummer = 'v' + id()
  return new Promise(ja => { const klaar = x => { clearTimeout(slot); wachtend.delete(nummer); ja(x) }, slot = setTimeout(() => klaar(null), TEST ? 200 : 85000); wachtend.set(nummer, { stukken: [], aantal: teksten.length, klaar }); meld({ soort: 'vertaal', nummer, teksten }) })
}
// Foto van de koelkast: de AI-dienst in Home Assistant kijkt ernaar, en de uitkomst zien jullie allebei. De foto zelf wordt niet bewaard.
let koelfoto = null
const woordlijst = (l, n, max) => (Array.isArray(l) ? l : []).slice(0, n).map(x => tekst(x, max)).filter(Boolean)
function koelLees(j) { return { zie: woordlijst(j.zie, 40, 40), gerechten: (Array.isArray(j.gerechten) ? j.gerechten : []).slice(0, 4).map(g => ({ naam: tekst(g?.naam, 80), waarom: tekst(g?.waarom, 200), mist: woordlijst(g?.mist, 12, 50), nodig: woordlijst(g?.nodig, 20, 80), stappen: woordlijst(g?.stappen, 8, 300) })).filter(g => g.naam) } }
async function koelkast(req, res, w) {
  const stukken = []; let n = 0
  for await (const c of req) { n += c.length; if (n > 6e6) { stuur(res, 413, { fout: 'Deze foto is te groot.' }); req.destroy(); return } stukken.push(c) }
  const beeld = Buffer.concat(stukken); if (beeld[0] !== 0xff || beeld[1] !== 0xd8) return stuur(res, 400, { fout: 'Dit is geen foto die ik kan lezen.' })
  if (koelfoto) return stuur(res, 429, { fout: 'Er wordt al een foto bekeken. Even geduld.' })
  if (!mag('koelkast' + w, 12, 36e5)) return stuur(res, 429, { fout: 'Twaalf keer in een uur in de koelkast kijken is genoeg.' })
  const nummer = 'v' + id(); koelfoto = { code: crypto.randomBytes(16).toString('hex'), beeld, op: nu() }
  try {
    const r = await new Promise(ja => { const klaar = x => { clearTimeout(slot); wachtend.delete(nummer); ja(x) }, slot = setTimeout(() => klaar(null), TEST ? 300 : 90000); wachtend.set(nummer, { stukken: [], klaar, lees: koelLees }); meld({ soort: 'koelkast', nummer, foto: koelfoto.code, voorraad: stand.voorraad.slice(0, 40).map(v => v.naam).join(', ') }) })
    if (!r) return stuur(res, 503, { fout: 'Dat lukte niet. Probeer het zo nog eens.' })
    if (!r.zie.length && !r.gerechten.length) return stuur(res, 400, { fout: 'Ik zie hier geen eten in. Probeer een foto van dichterbij.' })
    stand.koelkast = { ...r, op: nu(), van: w }; bewaar(); for (const l of luisteraars) l.write('data: nieuw\n\n')
    return stuur(res, 200, { ok: true })
  } finally { koelfoto = null }
}

// Voordeur. Kijken mag als je bent ingelogd. Openen kan alleen met Face ID, op een telefoon die eerst is goedgekeurd in HomeHub.
// Een pincode, een gestolen koekje of de sleutel van HomeHub is hier dus niet genoeg.
const deurvragen = new Map(), deurwacht = new Map()
let deurkijk = null, deurvraag = 0, deurfoto = null
function deurBij(t) {
  const [wat, ...rest] = t.split(' ')
  if (wat === 'open') { deurwacht.get(rest[0])?.(rest[1] === 'ok'); return }
  if (wat !== 'kijk') return
  try {
    const j = JSON.parse(rest.join(' ')), bel = Date.parse(j.gebeld), op = Date.parse(j.open)
    // Bij het openen geeft de deurbel zelf ook een belsignaal. Dat telt niet.
    deurkijk = { sleutel: /^[0-9a-f]{32,128}$/.test(j.sleutel) ? j.sleutel : '', op: nu(), gebeld: bel && !(op && Math.abs(op - bel) < 2000) ? bel : deurkijk?.gebeld || null }
    for (const k of deurwacht.get('kijk') || []) k(); deurwacht.delete('kijk')
  } catch { /* volgende keer beter */ }
}
/// De camera geeft elke paar minuten een nieuwe tijdelijke sleutel.
async function deurSleutel(vers) {
  if (!vers && deurkijk && nu() - deurkijk.op < 3 * 60e3) return deurkijk.sleutel
  const l = deurwacht.get('kijk') || []; deurwacht.set('kijk', l)
  const klaar = new Promise(ja => { l.push(ja); setTimeout(ja, TEST ? 100 : 6000) })
  if (nu() - deurvraag > 3000) { deurvraag = nu(); meld({ soort: 'deur', wat: 'kijk' }) }
  await klaar; return deurkijk?.sleutel || ''
}
async function deurBeeld() {
  if (deurfoto && nu() - deurfoto.op < 900) return deurfoto.beeld
  for (const vers of [false, true]) {
    const k = await deurSleutel(vers); if (!k || !inst.meldpunt) continue
    const r = await fetch(new URL(`/api/camera_proxy/camera.fietscamera_hd_stream_direct?token=${k}`, inst.meldpunt), { signal: AbortSignal.timeout(10000) }).catch(() => null)
    if (r?.ok) { const beeld = Buffer.from(await r.arrayBuffer()); if (beeld[0] === 0xff && beeld[1] === 0xd8) { deurfoto = { beeld, op: nu() }; return beeld } }
  }
  return null
}
function deurVoor(w) {
  if (w !== 'm' && w !== 'a') return undefined
  const x = stand.deur || {}
  return { zonder: zonderGezicht(w), telefoons: (x.telefoons || []).filter(t => w === 'm' || t.van === w).map(t => ({ code: t.code, nr: t.nr, van: t.van, goed: t.goed, op: t.op, sleutel: t.van === w ? t.id : undefined })), geopend: (x.geopend || []).slice(0, 5), gebeld: deurkijk?.gebeld || null }
}
function deurTelefoon(b, w) {
  const l = stand.deur?.telefoons || [], t = l.find(t => t.nr === b.nr); if (!t || (w !== 'm' && t.van !== w)) return false
  if (b.weg === true) { stand.deur.telefoons = l.filter(x => x !== t); return }
  if (b.goed !== true || w !== 'm') return 'Alleen in HomeHub kun je een telefoon goedkeuren.'
  t.goed = true
}
/// Openen zonder Face ID staat uit, tot Martijn het voor deze persoon aanzet in de instellingen op de server.
const zonderGezicht = w => w !== 'm' && inst.deurzondergezicht?.[w] === true
async function deur(req, res, p, w, ip, buiten) {
  if (p === '/api/deur/beeld' && req.method === 'GET') { const f = await deurBeeld(); if (!f) return stuur(res, 503, { fout: 'Geen beeld van de camera.' }); res.writeHead(200, { 'Content-Type': 'image/jpeg', 'Cache-Control': 'no-store', 'Content-Length': f.length }); return res.end(f) }
  if (req.method !== 'POST') return stuur(res, 404, { fout: 'Onbekend.' })
  const host = String(req.headers.host || '').toLowerCase()
  if (!buiten || !/^[a-z0-9.-]+$/.test(host)) return stuur(res, 400, { fout: 'Openen kan alleen op het beveiligde adres van de site.' })
  const slot = 'deur' + w; if (opSlot(slot)) return stuur(res, 429, { fout: 'Te vaak geprobeerd. Wacht een kwartier.' })
  const b = await lees(req), d = (stand.deur ||= { telefoons: [], geopend: [] })
  if (p === '/api/deur/vraag') { if (!mag('deurvraag' + w, 60, 10 * 60e3)) return stuur(res, 429, { fout: 'Even rustig aan.' }); const v = crypto.randomBytes(32).toString('base64url'); deurvragen.set(v, { w, tot: nu() + 5 * 60e3 }); for (const [k, x] of deurvragen) if (x.tot < nu()) deurvragen.delete(k); return stuur(res, 200, { vraag: v }) }
  // Elke vraag geldt één keer, voor één persoon en hooguit vijf minuten.
  const v = deurvragen.get(b.vraag); deurvragen.delete(b.vraag); const vraag_ = v && v.w === w && v.tot > nu() ? b.vraag : null
  if (p === '/api/deur/telefoon') {
    if (b.los === true && !zonderGezicht(w)) return stuur(res, 403, { fout: 'Zonder Face ID kan hier niet.' })
    const t = b.los === true ? faceid.losNieuw(b, vraag_, host) : faceid.nieuw(b, vraag_, host); if (!t) { fout(slot, 5); return stuur(res, 400, { fout: 'Dat lukte niet. Probeer het nog eens.' }) }
    if (d.telefoons.filter(x => x.van === w).length >= 4) return stuur(res, 400, { fout: 'Er staan al vier telefoons. Haal er eerst een weg.' })
    if (!d.telefoons.some(x => x.id === t.id)) d.telefoons.push({ ...t, nr: id(), code: String(crypto.randomInt(1000, 10000)), van: w, goed: false, op: nu() }), seintje(w, `${naam(w)} wil de voordeur kunnen openen`, 'Keur de telefoon goed in HomeHub, bij Samen, Huis, Voordeur. Vergelijk eerst de code.')
    bewaar(); return stuur(res, 200, { ok: true })
  }
  if (p === '/api/deur/open') {
    const t = d.telefoons.find(x => x.id === b.id && x.van === w)
    if (!t || (t.los ? !zonderGezicht(w) || t.host !== host || !faceid.losKlopt(b, t, vraag_) : !faceid.klopt(b, t, vraag_))) { fout(slot, 5); return stuur(res, 403, { fout: 'De controle klopte niet. De deur blijft dicht.' }) }
    if (!t.goed) return stuur(res, 403, { fout: 'Deze telefoon is nog niet goedgekeurd.' })
    if (!mag('deuropen' + w, 6, 10 * 60e3)) return stuur(res, 429, { fout: 'De deur is net al een paar keer geopend. Wacht even.' })
    // Een goedgekeurde telefoon die nog één keer Face ID gebruikt, stapt daarna vanzelf over op zijn eigen sleutel.
    if (!t.los && b.stap && zonderGezicht(w)) { const n = faceid.losNieuw(b.stap, vraag_, host); if (n) { d.telefoons = d.telefoons.filter(x => x !== t && x.id !== n.id); d.telefoons.push({ ...n, nr: id(), code: t.code, van: w, goed: true, op: nu() }); bewaar() } }
    fouten.delete(slot); const nummer = 'd' + id()
    const goed = await new Promise(ja => { const slot_ = setTimeout(() => ja(null), TEST ? 300 : 12000); deurwacht.set(nummer, x => { clearTimeout(slot_); ja(x) }); meld({ soort: 'deur', wat: 'open', nummer }) }); deurwacht.delete(nummer)
    if (!goed) return stuur(res, 503, { fout: goed === null ? 'Ik kreeg geen antwoord. Kijk zelf even of de deur open is.' : 'De deur ging niet open.' })
    seintje(w, 'Voordeur geopend', `${naam(w)} deed de deur open via de site.`)
    d.geopend = [{ w, op: nu() }, ...(d.geopend || [])].slice(0, 30); bewaar(); return stuur(res, 200, { ok: true })
  }
  return stuur(res, 404, { fout: 'Onbekend.' })
}

// Yahtzee
function yahtzeeActie(b, w) {
  if (!['m', 'a'].includes(w)) return false
  const y = stand.yahtzee
  if (b.wat === 'nieuw') { if (y && !y.uit && y.laatst && b.toch !== true) return 'Er loopt nog een spel.'; stand.yahtzee = yahtzee.nieuw(y ? (y.begint === 'm' ? 'a' : 'm') : w); return }
  if (b.wat === 'stop') { stand.yahtzee = null; return }
  const uit = yahtzee.zet(y, b, w)
  if (y?.uit && !y.geteld) { y.geteld = true; const s = stand.yahtzeestand ||= { m: 0, a: 0, gelijk: 0 }; s[y.uit]++; const hoog = Math.max(yahtzee.totaal(y.blad.m).alles, yahtzee.totaal(y.blad.a).alles); if (hoog > (s.record?.punten || 0)) s.record = { punten: hoog, wie: y.uit === 'gelijk' ? null : y.uit, op: nu() }; gewonnen('yahtzee', y.uit, { score: beide(p => yahtzee.totaal(y.blad[p]).alles), yahtzee: beide(p => y.blad[p].yahtzee > 0), extra: beide(p => y.blad[p].extra || 0), bonus: beide(p => yahtzee.totaal(y.blad[p]).bonus > 0), blad: y.blad }) }
  return uit
}

// Teken en raad. De tekening zelf staat alleen in het geheugen; de punten worden bewaard.
let schetsblad = { nr: 0, lijnen: [], n: 0 }, schetsklok
const roep = (soort, j) => { const t = `event: ${soort}\ndata: ${JSON.stringify(j)}\n\n`; for (const l of luisteraars) l.write(t) }
function schetsKlaar(s, geraden) {
  clearTimeout(schetsklok); s.fase = 'klaar'; s.geraden = geraden
  // Na deze beurt pas versturen, dan staan de punten er ook bij.
  setImmediate(() => roep('schetsuit', { nr: s.nr }))
  if (geraden) { const rest = s.tot - nu(); s.erbij = { [s.rader]: rest > 60e3 ? 3 : rest > 30e3 ? 2 : 1, [s.tekenaar]: 2 }; for (const w of ['m', 'a']) s.punten[w] += s.erbij[w] } else s.erbij = { m: 0, a: 0 }
  if (s.ronde >= schets.RONDES) { s.fase = 'einde'; s.winnaar = s.punten.m === s.punten.a ? 'gelijk' : s.punten.m > s.punten.a ? 'm' : 'a'; const t = stand.schetsstand ||= { m: 0, a: 0, gelijk: 0 }; t[s.winnaar]++; gewonnen('schets', s.winnaar, { score: s.punten }) }
}
/// Is de tijd om, dan is de ronde voorbij. Ook als de server intussen opnieuw is gestart.
function schetsTijd() { const s = stand.schets; if (s?.fase === 'bezig' && nu() >= s.tot) { schetsKlaar(s, false); bewaar() } }
function schetsVoor(w) {
  schetsTijd(); const s = stand.schets; if (!s) return null
  const ik = s.tekenaar === w, open = ['klaar', 'einde'].includes(s.fase)
  return { nr: s.nr, fase: s.fase, ronde: s.ronde, rondes: schets.RONDES, tekenaar: s.tekenaar, rader: s.rader, punten: s.punten, erbij: s.erbij, geraden: s.geraden, winnaar: s.winnaar, over: s.fase === 'bezig' ? Math.max(s.tot - nu(), 0) : null, tijd: schets.TIJD, gokken: s.gokken, woord: ik || open ? s.woord : null, letters: s.fase === 'bezig' && !ik ? s.woord.replace(/[^ ]/g, '_') : null, gewisseld: s.gewisseld, stand: stand.schetsstand || {} }
}
function schetsRonde(s, tekenaar) {
  const woord = schets.pak(stand.schetsoud || []); stand.schetsoud = [woord, ...(stand.schetsoud || [])].slice(0, 80)
  Object.assign(s, { nr: (s.nr || 0) + 1, ronde: (s.ronde || 0) + 1, fase: 'woord', tekenaar, rader: tekenaar === 'm' ? 'a' : 'm', woord, gokken: [], erbij: null, geraden: null, gewisseld: false, tot: 0 }); schetsblad = { nr: s.nr, lijnen: [], n: 0 }
}
function schetsActie(b, w) {
  if (!['m', 'a'].includes(w)) return false
  schetsTijd(); let s = stand.schets
  if (b.wat === 'nieuw') { if (s && s.fase !== 'einde' && b.toch !== true) return 'Er loopt nog een spel.'; clearTimeout(schetsklok); s = { nr: s?.nr || 0, punten: { m: 0, a: 0 } }; schetsRonde(s, w); stand.schets = s; return }
  if (!s) return false
  if (b.wat === 'stop') { clearTimeout(schetsklok); stand.schets = null; return }
  if (b.wat === 'volgende') { if (s.fase !== 'klaar' || b.nr !== s.nr) return; schetsRonde(s, s.rader); return }
  if (b.wat === 'ander') { if (s.fase !== 'woord' || w !== s.tekenaar || s.gewisseld) return false; s.woord = schets.pak(stand.schetsoud || []); stand.schetsoud = [s.woord, ...(stand.schetsoud || [])].slice(0, 80); s.gewisseld = true; return }
  if (b.wat === 'begin') { if (s.fase !== 'woord' || w !== s.tekenaar) return false; s.fase = 'bezig'; s.tot = nu() + schets.TIJD; clearTimeout(schetsklok); schetsklok = setTimeout(schetsTijd, schets.TIJD + 50); schetsklok.unref?.(); return }
  if (b.wat === 'gok') {
    if (s.fase !== 'bezig' || w !== s.rader) return 'De tijd is om.'
    const t = tekst(b.tekst, 40); if (!t) return 'Vul in wat je ziet.'
    const o = schets.oordeel(t, s.woord); s.gokken = [{ t, bijna: o === 1 }, ...s.gokken].slice(0, 20); if (o === 2) schetsKlaar(s, true); return
  }
  return false
}
/// Een stukje lijn van de tekenaar. Gaat meteen door naar de ander, zonder iets te bewaren.
function schetsLijn(b, w) {
  const s = stand.schets; if (!s || s.fase !== 'bezig' || w !== s.tekenaar || b.nr !== s.nr || nu() >= s.tot) return false
  if (schetsblad.nr !== s.nr) schetsblad = { nr: s.nr, lijnen: [], n: 0 }
  const n_ = Number.isInteger(b.n) && b.n >= 0 ? b.n : null
  if (b.wat === 'wis') schetsblad.lijnen = []; else if (b.wat === 'terug') { if (n_ === null) schetsblad.lijnen.pop(); else if (n_ < schetsblad.lijnen.length) schetsblad.lijnen.length = n_ }
  else {
    let p = schets.punten(b.p); const i = Number(b.i); if (!p || schetsblad.n + p.length > 60000 || !(i === schetsblad.lijnen.length || i === schetsblad.lijnen.length - 1)) return false
    if (i === schetsblad.lijnen.length) schetsblad.lijnen.push({ k: Math.min(Math.max(Number(b.k) || 0, 0), 7), d: Math.min(Math.max(Number(b.d) || 0, 0), 2), p: [] })
    // Een stukje kan door een haperende verbinding twee keer komen. Dan telt alleen wat nieuw is.
    const l = schetsblad.lijnen[i], vanaf = Number.isInteger(b.vanaf) ? b.vanaf : l.p.length; if (vanaf > l.p.length) return false
    p = p.slice(l.p.length - vanaf); if (!p.length) return true
    roep('schets', { nr: s.nr, i, k: l.k, d: l.d, vanaf: l.p.length, p }); l.p.push(...p); schetsblad.n += p.length; return true
  }
  roep('schets', { nr: s.nr, wat: b.wat, n: schetsblad.lijnen.length }); return true
}

// Dertig seconden. Met zijn tweeën: wie raadt, krijgt de stappen. Met teams: het team dat aan de beurt is.
let dertigklok
function dertigTijd() { const s = stand.dertig; if (s?.fase === 'bezig' && nu() >= s.tot) { clearTimeout(dertigklok); s.fase = 'tel'; bewaar() } }
function dertigVoor(w) {
  dertigTijd(); const s = stand.dertig; if (!s) return null
  // De kaart is alleen voor wie uitlegt, tot de tijd om is.
  const open = s.fase === 'tel' || (s.fase === 'bezig' && s.uitlegger === w)
  return { nr: s.nr, duo: s.duo, steen: s.steen, teams: s.teams, beurt: s.beurt, fase: s.fase, uitlegger: s.uitlegger, kaart: open ? s.kaart : null, goed: s.fase === 'klaar' || s.fase === 'einde' ? null : s.goed, over: s.fase === 'bezig' ? Math.max(s.tot - nu(), 0) : null, tijd: dertig.TIJD, lengte: dertig.LENGTE, laatst: s.laatst, winnaar: s.winnaar, stand: stand.dertigstand || {}, aantal: dertig.kaarten.length }
}
const dertigBeurt = s => { s.nr++; s.fase = 'klaar'; s.kaart = null; s.goed = null; s.uitlegger = s.duo ? (s.beurt === 0 ? 'a' : 'm') : null }
function dertigActie(b, w) {
  if (!['m', 'a'].includes(w)) return false
  dertigTijd(); const s = stand.dertig
  if (b.wat === 'nieuw') {
    if (s && s.fase !== 'einde' && s.laatst && b.toch !== true) return 'Er loopt nog een spel.'
    const namen = (Array.isArray(b.teams) ? b.teams : []).map(t => tekst(t, 20)).filter(Boolean).slice(0, 4), duo = !namen.length
    if (!duo && namen.length < 2) return 'Vul minstens twee teams in.'
    clearTimeout(dertigklok); stand.dertig = { nr: s?.nr || 0, duo, steen: b.steen === true, teams: (duo ? [naam('m'), naam('a')] : namen).map(naam_ => ({ naam: naam_, plek: 0 })), beurt: duo ? (s?.duo ? 1 - (s.begon || 0) : w === 'm' ? 1 : 0) : 0, laatst: null, winnaar: null }
    stand.dertig.begon = stand.dertig.beurt; dertigBeurt(stand.dertig); return
  }
  if (!s) return false
  if (b.wat === 'stop') { clearTimeout(dertigklok); stand.dertig = null; return }
  if (b.nr !== s.nr) return
  if (b.wat === 'begin') {
    if (s.fase !== 'klaar') return; if (s.duo && s.uitlegger !== w) return `${naam(s.uitlegger)} legt uit, jij raadt.`
    s.uitlegger = w; s.kaart = dertig.kaart(stand.dertigoud || []); stand.dertigoud = [...s.kaart.map(k => k.t), ...(stand.dertigoud || [])].slice(0, 1200); s.goed = [false, false, false, false, false]; s.fase = 'bezig'; s.tot = nu() + dertig.TIJD
    clearTimeout(dertigklok); dertigklok = setTimeout(dertigTijd, dertig.TIJD + 50); dertigklok.unref?.(); return
  }
  if (b.wat === 'goed') { const i = Number(b.i); if (!(i >= 0 && i < 5) || !['bezig', 'tel'].includes(s.fase) || s.uitlegger !== w) return false; s.goed[i] = b.goed === true; if (s.fase === 'bezig' && s.goed.every(Boolean)) { clearTimeout(dertigklok); s.fase = 'tel' } return }
  if (b.wat === 'loop') {
    if (s.fase !== 'tel') return; if (s.duo ? s.uitlegger === w : s.uitlegger !== w) return s.duo ? `${naam(w === 'm' ? 'a' : 'm')} mag eerst rustig kijken en drukt dan door.` : `${naam(s.uitlegger)} telt de punten.`
    const t = s.teams[s.beurt], goed = s.goed.filter(Boolean).length, min = s.steen ? crypto.randomInt(3) : 0, van = t.plek; t.plek = Math.min(van + Math.max(goed - min, 0), dertig.LENGTE); s.laatst = { team: s.beurt, goed, min, van, naar: t.plek }
    if (t.plek >= dertig.LENGTE) { s.fase = 'einde'; s.winnaar = s.beurt; if (s.duo) { const x = stand.dertigstand ||= { m: 0, a: 0 }; x[s.beurt ? 'a' : 'm']++; gewonnen('dertig', s.beurt ? 'a' : 'm') } return }
    s.beurt = (s.beurt + 1) % s.teams.length; dertigBeurt(s); return
  }
  return false
}

// Wie kent wie, zeeslag en woordduel: wie wint, staat in stand.<spel>stand.
/// Elk spel meldt hier wie won. De prijzenkast deelt punten, medailles en bonnen uit.
const maandnu = () => dag().slice(0, 7)
function gewonnen(spel, uit, x = {}) {
  const d_ = new Intl.DateTimeFormat('en-GB', { timeZone: 'Europe/Amsterdam', hour: '2-digit', minute: '2-digit', hourCycle: 'h23' }).format(new Date(nu())).split(':').map(Number)
  prijzen.win(stand, spel, uit, x, { maand: maandnu(), dag: dag(), uur: d_[0] + d_[1] / 60, op: nu() })
}
/// De andere vier spellen werken allemaal hetzelfde: beginnen, zetten en stoppen.
function tweespel(soort, b, w, begin, zet, x) {
  if (!['m', 'a'].includes(w)) return false
  const s = stand[soort]
  // Wie net nog aan het tikken was, mag de uitslag niet per ongeluk wegtikken.
  if ((!TEST || globalThis.uitslagwacht) && s?.einde && nu() - s.einde < 4000 && ['nieuw', 'stop'].includes(b.wat)) return 'Kijk eerst even naar de uitslag.'
  if (b.wat === 'nieuw') { if (s && !s.uit && b.toch !== true) return 'Er loopt nog een spel.'; stand[soort] = begin(s); return }
  if (!s) return false
  if (b.wat === 'stop') { stand[soort] = null; return }
  const uit = zet(s); if (s.uit && !s.geteld) { s.geteld = true; s.einde = nu(); telUit(soort + 'stand', s.uit); gewonnen(soort, s.uit, x(s)) } return uit
}
const beide = f => ({ m: f('m'), a: f('a') }), wissel = (s, w) => s?.begint ? (s.begint === 'm' ? 'a' : 'm') : w
const golfActie = (b, w) => tweespel('golf', b, w, s => golf.begin(w, stand.golfoud ||= [], s?.nr || 0), s => golf.zet(s, b, w, stand.golfoud ||= [], tekst), s => ({ roos: s.roos, score: s.punten }))
const bkeActie = (b, w) => tweespel('bke', b, w, s => bke.begin(wissel(s, w), b.gemeen === true, s?.nr || 0), s => bke.zet(s, b, w), s => ({ gemeen: s.gemeen }))
const keerActie = (b, w) => tweespel('keer', b, w, s => keer.begin(w, s?.nr || 0), s => keer.zet(s, b, w), s => ({ score: beide(p => keer.punten(s, p).alles), kleuren: beide(p => Object.values(s.kleur).filter(e => e[p]).length) }))
const pestenActie = (b, w) => tweespel('pesten', b, w, s => pesten.begin(wissel(s, w), s?.nr || 0), s => pesten.zet(s, b, w), s => ({ pak: s.pak, betrapt: s.betrapt, top: s.top, getrokken: s.getrokken, over: beide(p => s.hand[p].length) }))
/// De twaalf spellen die allemaal op dezelfde manier werken.
const spelctx = { tekst: (...a) => tekst(...a), nu: () => nu(), films: () => quizfilmlijst.length ? quizfilmlijst : films.filter(f => f.thuis), recepten: () => memrecepten }
let memrecepten = []
/// Posters en recepten voor Memory. Die liggen klaar voordat iemand begint.
async function laadMemory() {
  const recepten = async () => { if (!inst.mealie) return; const r = await mealie('/recipes?page=1&perPage=200'); if (r.ok) memrecepten = (await r.json()).items.filter(x => !zonderFoto(x)).map(x => ({ id: x.id, naam: x.name, v: String(x.image) })) }
  // Duurt het te lang, dan begint het spel met wat er al is.
  await Promise.race([Promise.allSettled([inst.jellyfin ? laadQuizfilms() : null, recepten()]), new Promise(k => setTimeout(k, 6000))])
}
const nieuwActie = id => (b, w) => { const uit = tweespel(id, b, w, s => SPEL[id].begin(s?.begint ? (s.begint === 'm' ? 'a' : 'm') : w, b, (s?.nr || stand.spelnr?.[id] || 0) + 1, spelctx), s => SPEL[id].zet(s, b, w, spelctx), s => SPEL[id].info(s)); if (stand[id]) (stand.spelnr ||= {})[id] = stand[id].nr; return uit }
/// Spellen met een klok: de bom, de ontsnappingskamer en wie is sneller. Ook als niemand iets doet, loopt de tijd af.
function klokSpellen() {
  let om = false; for (const id of ['bom', 'kamer', 'snel', 'letters']) { const s = stand[id]; if (s && !s.uit && SPEL[id].tik(s, nu())) { om = true; if (s.uit && !s.geteld) { s.geteld = true; s.einde = nu(); telUit(id + 'stand', s.uit); gewonnen(id, s.uit, SPEL[id].info(s)) } } }
  if (om) { bewaar(); for (const l of luisteraars) l.write('data: nieuw\n\n') }
}
if (!TEST) setInterval(klokSpellen, 1000).unref()
const wiebenActie = (b, w) => tweespel('wieben', b, w, s => wieben.begin(wissel(s, w), stand.wiebenoud ||= [], s?.nr || 0), s => wieben.zet(s, b, w, stand.wiebenoud ||= [], tekst), s => ({ vragen: s.vragen }))
/// De wijzer van Golflengte loopt live mee bij de ander, zonder dat de hele site ververst.
function golfWijzer(b, w) { const s = stand.golf; if (!s || b.nr !== s.nr || s.fase !== 'draai') return false; if (golf.zet(s, { ...b, wat: 'draai' }, w, [], tekst) === false) return false; roep('golf', { nr: s.nr, v: s.wijzer }); return true }
/// Een waardebon inwisselen, afvinken of zelf een idee toevoegen.
function bonActie(b, w) {
  if (!['m', 'a'].includes(w)) return false
  const p = prijzen.kast(stand), x = p.bonnen.find(x => x.id === b.id)
  if (b.wat === 'idee') { const t = tekst(b.tekst, 80); if (!t) return 'Schrijf op wat de winnaar krijgt.'; if (p.eigen.length >= 40) return 'Veertig ideeën is genoeg.'; if (![...prijzen.BONNEN, ...p.eigen].some(y => y.toLowerCase() === t.toLowerCase())) p.eigen.push(t); prijzen.uitreiken(p, {}, nu()); return }
  if (b.wat === 'ideeweg') { p.eigen = p.eigen.filter(t => t !== b.tekst); return }
  if (b.wat === 'claim') return prijzen.claim(p, w, b.id ? String(b.id) : 'alles', { maand: maandnu(), op: nu() })
  if (b.wat === 'kist') { const uit = prijzen.openKistje(p, w, { maand: maandnu(), op: nu() }); return uit && { kist: uit } }
  if (b.wat === 'dubbel') return prijzen.zetDubbel(p, w)
  if (b.wat === 'titel') return prijzen.kiesTitel(p, w, b.titel ?? null)
  if (!x) return false
  if (b.wat === 'kies') return prijzen.kies(p, b.id, w, Number(b.i))
  if (b.wat === 'wissel') { if (x.w !== w || x.gebruikt) return false; if (!x.tekst) return 'Kies eerst welke prijs je wilt.'; x.gebruikt = nu(); prijzen.uitreiken(p, {}, nu()); seintje(w, `${naam(w)} wisselt een waardebon in`, x.tekst); return }
  if (b.wat === 'gedaan') { if (!x.gebruikt) return false; x.gedaan = nu(); prijzen.uitreiken(p, {}, nu()); return }
  return false
}
const telUit = (naam_, uit) => { const x = stand[naam_] ||= { m: 0, a: 0, gelijk: 0 }; x[uit] = (x[uit] || 0) + 1 }
function kentActie(b, w) {
  if (!['m', 'a'].includes(w)) return false
  const s = stand.kent, oud = (stand.kentoud ||= [])
  if (b.wat === 'nieuw') { if (s && s.fase !== 'einde' && b.toch !== true) return 'Er loopt nog een spel.'; stand.kent = kent.begin(w, oud, s?.nr || 0); return }
  if (b.wat === 'stop') { stand.kent = null; return }
  const uit = kent.zet(s, b, w, oud); if (s?.uit && !s.geteld) { s.geteld = true; telUit('kentstand', s.uit); gewonnen('kent', s.uit, { score: s.punten }) } return uit
}
function zeeActie(b, w) {
  if (!['m', 'a'].includes(w)) return false
  const s = stand.zee
  if (b.wat === 'nieuw') { if (s && s.fase !== 'einde' && b.toch !== true) return 'Er loopt nog een spel.'; stand.zee = zee.begin(s ? (s.eerst === 'm' ? 'a' : 'm') : w); return }
  if (b.wat === 'stop') { stand.zee = null; return }
  const uit = zee.zet(s, b, w); if (s?.uit && !s.geteld) { s.geteld = true; telUit('zeestand', s.uit); const z = zee.voor(s, 'm'); gewonnen('zee', s.uit, { schoten: beide(p => s.schoten[p].length), over: z.over }) } return uit
}
function woordActie(b, w) {
  if (!['m', 'a'].includes(w)) return false
  const s = stand.woord, oud = (stand.woordoud ||= [])
  if (b.wat === 'nieuw') { if (s && !s.uit && (s.pog.m.length || s.pog.a.length) && b.toch !== true) return 'Er loopt nog een woord.'
    // Pas door als jullie allebei het vorige woord gezien hebben.
    if (s?.uit) { s.verder = { ...s.verder, [w]: true }; if (!(s.verder.m && s.verder.a)) return }
    stand.woord = woordduel.begin(oud, s?.nr || 0); stand.woordoud = [stand.woord.woord, ...oud].slice(0, 200); return }
  if (b.wat === 'stop') { stand.woord = null; return }
  const uit = woordduel.zet(s, b, w); if (s?.uit && !s.geteld) { s.geteld = true; telUit('woordstand', s.uit); gewonnen('woord', s.uit, { keer: beide(p => s.pog[p].includes(s.woord) ? s.pog[p].length : 99) }) } return uit
}

// De quiz. Bij muziek kiest Spotify het nummer, zet Home Assistant het op de JBL Bar en vertelt het ons wat er speelt.
let quizklok, quizfilmlijst = [], quizfilmsOp = 0
async function laadQuizfilms() {
  if (quizfilmlijst.length && nu() - quizfilmsOp < 6 * 36e5) return
  try {
    const r = await (await jelly('/Items?Recursive=true&IncludeItemTypes=Movie&Fields=Overview,People&Limit=1000')).json()
    const l = (r.Items || []).map(f => ({ id: 'j' + f.Id, titel: f.Name, jaar: f.ProductionYear, tekst: (f.Overview || '').slice(0, 600), spelers: (f.People || []).filter(p => p.Type === 'Actor').slice(0, 4).map(p => p.Name) })); if (l.length) { quizfilmlijst = l; quizfilmsOp = nu() }
  } catch (e) { console.log('Filmquiz:', e.message) }
}
/// Na deze tijd kijkt de server zelf of de vraag voorbij is, of dat Spotify niets liet horen.
function quizTijd() {
  const s = stand.quiz; if (!s) return
  if (quiz.tijd(s, nu())) { clearTimeout(quizklok); bewaar() } else if (s.fase === 'wacht' && !s.mis && nu() > s.sinds + 90000) { s.mis = 'Spotify gaf geen antwoord.'; bewaar() }
}
const quizZet = ms => { clearTimeout(quizklok); quizklok = setTimeout(quizTijd, ms + 60); quizklok.unref?.() }
const quizMuziek = (s, wat) => { s.sinds = nu(); s.mis = null; s.fase = 'wacht'; s.nummer = 'q' + id(); quizZet(90000); meld({ soort: 'quiz', wat, nummer: s.nummer, lijst: wat === 'start' ? s.uri : '' }) }
const quizPauze = () => meld({ soort: 'quiz', wat: 'pauze' })
const muzieklijsten = () => [...(stand.muzieklijsten || []), ...quiz.lijsten]
function quizFilmvraag(s) { const l = quizfilmlijst.length ? quizfilmlijst : films, v = quiz.filmvraag(l, (stand.quizoud || []).slice(0, Math.floor(l.length / 2))); if (!v) return 'Ik kan nu geen films vinden. Probeer het zo nog eens.'; stand.quizoud = [v.film, ...(stand.quizoud || [])].slice(0, 300); quiz.stel(s, v, nu()); quizZet(quiz.TIJD.film) }
function quizActie(b, w) {
  if (!['m', 'a'].includes(w)) return false
  quizTijd(); const s = stand.quiz
  if (b.wat === 'nieuw') {
    if (s && s.fase !== 'einde' && b.toch !== true) return 'Er loopt nog een quiz.'
    if (b.soort === 'muziek') {
      const l = muzieklijsten().find(x => x.id === b.lijst); if (!l) return 'Kies eerst een genre.'
      stand.quiz = quiz.begin('muziek', w, { lijst: l.id, lijstnaam: l.naam, uri: l.uri, gehad: [] }, s?.nr || 0); quizMuziek(stand.quiz, 'start'); return
    }
    const nieuw = quiz.begin('film', w, {}, s?.nr || 0), fout_ = quizFilmvraag(nieuw); if (fout_) return fout_
    if (s?.soort === 'muziek' && s.fase !== 'einde') quizPauze(); stand.quiz = nieuw; return
  }
  if (!s) return false
  if (b.wat === 'stop') { clearTimeout(quizklok); if (s.soort === 'muziek' && s.fase !== 'einde') quizPauze(); stand.quiz = null; return }
  if (b.wat === 'opnieuw') { if (s.fase === 'wacht' && s.mis) quizMuziek(s, 'start'); return }
  if (b.nr !== s.nr) return
  if (b.wat === 'kies') { quiz.antwoord(s, w, Number(b.i), nu()); if (s.fase === 'uitslag') clearTimeout(quizklok); return }
  if (b.wat === 'volgende') {
    if (s.fase !== 'uitslag') return
    if (s.ronde >= quiz.RONDES) { quiz.klaar(s); telUit(s.soort + 'quizstand', s.uit); gewonnen(s.soort, s.uit, { score: s.punten }); if (s.soort === 'muziek') quizPauze(); return }
    if (s.soort === 'film') return quizFilmvraag(s)
    quizMuziek(s, 'volgende'); return
  }
  return false
}
function liedBij(t) {
  const s = stand.quiz, [nummer, ...rest] = t.split(' '); if (!s || s.fase !== 'wacht' || nummer !== s.nummer) return
  let j; try { j = JSON.parse(rest.join(' ')) } catch { return }
  const lied = { id: tekst(j.id, 100), titel: tekst(j.titel, 150), artiest: tekst(j.artiest, 150), album: tekst(j.album, 150) }
  if (!j.speelt || !lied.titel || !lied.artiest) { s.mis = 'Spotify wil nu niet spelen. Staat er ergens anders muziek aan op jouw Spotify?'; return bewaar() }
  // Hetzelfde nummer nog een keer? Dan stilletjes door naar het volgende.
  if (s.gehad.includes(lied.id) && (s.dubbel = (s.dubbel || 0) + 1) <= 3) return quizMuziek(s, 'volgende')
  const oud = (stand.gehoord ||= {})[s.lijst] ||= [], v = quiz.liedvraag(lied, s.lijst, oud); if (!v) { s.mis = 'Hier kan ik geen vraag van maken.'; return bewaar() }
  s.dubbel = 0; s.gehad.push(lied.id); if (!oud.some(o => o.titel === lied.titel)) stand.gehoord[s.lijst] = [{ titel: lied.titel, artiest: lied.artiest }, ...oud].slice(0, 120)
  quiz.stel(s, v, nu()); quizZet(quiz.TIJD.muziek); bewaar()
}
/// Tijdens de muziekquiz mag de site niet zelf verklappen wat er speelt.
const geheimLied = () => stand.quiz?.soort === 'muziek' && ['wacht', 'vraag'].includes(stand.quiz.fase)
function muzieklijst(b) {
  const t = tekst(b.link, 300), m = t.match(/(?:open\.spotify\.com\/(?:intl-[a-z]+\/)?|spotify:)(playlist|album|artist)[/:]([A-Za-z0-9]{15,30})/); if (!m) return 'Plak de link van een afspeellijst uit Spotify. Delen, Link kopiëren.'
  const naam_ = tekst(b.naam, 30); if (!naam_) return 'Geef de lijst een naam.'
  const l = (stand.muzieklijsten ||= []), uri = `spotify:${m[1]}:${m[2]}`; if (l.some(x => x.uri === uri)) return 'Die lijst staat er al.'; if (l.length >= 20) return 'Twintig lijsten is genoeg.'
  l.push({ id: 'e' + id(), icoon: '💛', naam: naam_, uri, eigen: true })
}

// Het rad: wat er vanzelf op staat, plus wat jullie erbij zetten, min wat jullie eraf halen.
function radVan(r) {
  const auto = r.soort === 'films' || (r.id === 'eten' && stand.maaltijden.length > 0), basis = r.soort === 'films' ? (stand.matches.length ? stand.matches.map(m => m.film.titel) : films.filter(f => f.thuis).map(f => f.titel)).slice(0, 12) : auto ? stand.maaltijden.slice(0, 14) : r.opties
  const weg = r.zonder || [], erbij = r.extra || [], lijst = [...new Set([...erbij, ...basis])].filter(o => !weg.includes(o)).slice(0, 24)
  return { id: r.id, naam: r.naam, soort: r.soort, auto, opties: lijst, erbij, weg: weg.filter(o => basis.includes(o)) }
}
function radOptie(b) {
  const r = stand.raden.find(r => r.id === b.id), o = tekst(b.optie, 60); if (!r || !o) return 'Vul in wat erbij moet.'
  if (b.weg === true) { if ((r.extra || []).includes(o)) r.extra = r.extra.filter(x => x !== o); else r.zonder = [...new Set([...(r.zonder || []), o])].slice(-100); return }
  if ((r.zonder || []).includes(o)) { r.zonder = r.zonder.filter(x => x !== o); return }
  const nu_ = radVan(r).opties; if (nu_.some(x => x.toLowerCase() === o.toLowerCase())) return 'Dat staat er al op.'; if (nu_.length >= 24) return 'Het rad is vol. Haal er eerst iets af.'
  r.extra = [o, ...(r.extra || [])]
}

// Katten: paspoort, chip, gewicht, zorg en polis. Foto en pdf staan in een eigen map op de server.
const KATMAP = path.join(MAP, 'katten'), katBestand = (k, soort) => path.join(KATMAP, `${k.id}.${soort}`)
async function katPad(req, res, p, u, w) {
  const k = (stand.katten || []).find(k => k.id === u.searchParams.get('id')), soort = p === '/api/kat/foto' ? 'jpg' : 'pdf'; if (!k) return stuur(res, 404, { fout: 'Deze kat ken ik niet.' })
  const f = katBestand(k, soort), pdf = soort === 'pdf'
  if (req.method === 'GET') { if (!fs.existsSync(f)) return stuur(res, 404, { fout: 'Dat is er nog niet.' }); const d = fs.readFileSync(f); res.writeHead(200, { 'Content-Type': pdf ? 'application/pdf' : 'image/jpeg', 'Content-Length': d.length, 'Cache-Control': pdf ? 'no-store' : 'private, max-age=604800', 'X-Content-Type-Options': 'nosniff', ...(pdf ? { 'Content-Disposition': `inline; filename="Polis ${k.naam.normalize('NFD').replace(/[^A-Za-z0-9 _-]/g, '') || 'kat'}.pdf"` } : {}) }); return res.end(d) }
  if (req.method !== 'POST') return stuur(res, 404, { fout: 'Onbekend.' })
  const max = pdf ? 20e6 : 6e6, stukken = []; let n = 0; for await (const c of req) { n += c.length; if (n > max) { stuur(res, 413, { fout: pdf ? 'Deze pdf is te groot. Maximaal 20 MB.' : 'Deze foto is te groot.' }); req.destroy(); return } stukken.push(c) }
  const d = Buffer.concat(stukken); if (pdf ? !d.subarray(0, 1024).includes('%PDF-') : d[0] !== 0xff || d[1] !== 0xd8) return stuur(res, 400, { fout: pdf ? 'Dit is geen pdf.' : 'Dit is geen foto die ik kan lezen.' })
  if (!mag('kat' + w, 60, 36e5)) return stuur(res, 429, { fout: 'Dat zijn er veel in een uur. Wacht even.' })
  fs.mkdirSync(KATMAP, { recursive: true, mode: 0o700 }); fs.writeFileSync(f + '.nieuw', d, { mode: 0o600 }); fs.renameSync(f + '.nieuw', f)
  if (pdf) k.pdf = { naam: tekst(u.searchParams.get('naam'), 100) || 'Polis.pdf', op: nu() }; else k.foto = nu(); bewaar(); return stuur(res, 200, { ok: true })
}
const katActie = (b, w) => w === 'tablet' ? false : katten.zet((stand.katten ||= []), b, { id, tekst, isDag, dag: dag(), weg: (k, soort) => fs.rmSync(katBestand(k, soort), { force: true }) })
function arts(b, w) { if (w === 'tablet') return false; const x = { naam: tekst(b.naam, 80), telefoon: tekst(b.telefoon, 30).replace(/[^\d+ ()-]/g, ''), spoed: tekst(b.spoed, 30).replace(/[^\d+ ()-]/g, ''), adres: tekst(b.adres, 200), site: link(b.site), tijden: tekst(b.tijden, 400) }; if (!x.naam) return 'Vul de naam in.'; stand.dierenarts = x }

// Galgje
function galgVoor(w) {
  const g = stand.galg; if (!g || w === 'tablet') return null
  const uit = galg.af(g), kent = uit || g.van === w
  return { thema: g.thema, van: g.van, voor: g.voor, fout: galg.fouten(g), max: galg.FOUTEN, uit, letters: g.letters, wie: g.wie, woord: kent ? g.woord : null, vakjes: galg.stukjes(g.woord).map(c => /[a-z]/.test(galg.plat(c)) ? uit || g.letters.some(l => l.l === galg.plat(c)) ? c : '' : c), stand: stand.galgstand || {} }
}
function galgActie(b, w) {
  if (!['m', 'a'].includes(w)) return false
  const g = stand.galg, bezig_ = g && !galg.af(g)
  if (b.wat === 'nieuw') {
    if (bezig_ && b.toch !== true) return 'Er loopt nog een spel. Maak dat eerst af.'
    if (b.woord !== undefined) { const woord = galg.goedWoord(b.woord); if (!woord) return 'Neem een woord van minstens drie letters, zonder cijfers.'; stand.galg = { woord, thema: tekst(b.hint, 60) || 'Zelf bedacht', van: w, voor: w === 'm' ? 'a' : 'm', letters: [], op: nu() } }
    else { const t = Object.keys(galg.woorden), thema = galg.woorden[b.thema] && Object.hasOwn(galg.woorden, b.thema) ? b.thema : t[crypto.randomInt(t.length)], l = galg.woorden[thema].filter(x => !(stand.galgoud || []).includes(x)), kies_ = l.length ? l : galg.woorden[thema], woord = kies_[crypto.randomInt(kies_.length)]; stand.galgoud = [woord, ...(stand.galgoud || [])].slice(0, 60); stand.galg = { woord, thema, van: null, voor: null, letters: [], op: nu() } }
    return
  }
  if (b.wat === 'weg') { stand.galg = null; return }
  if (!bezig_) return false
  if (g.van === w) return 'Jij kent het woord al. Handen op je rug.'
  if (b.wat === 'letter') { const l = galg.plat(b.letter || ''); if (!/^[a-z]$/.test(l)) return false; if (g.letters.some(x => x.l === l)) return; g.letters.push({ l, w }) }
  else if (b.wat === 'woord') { const t = galg.plat(tekst(b.woord, 40)).replace(/\s+/g, ' '); if (!t) return 'Vul het hele woord in.'; if (t !== galg.plat(g.woord)) { const over = 'abcdefghijklmnopqrstuvwxyz'.split('').find(l => !g.letters.some(x => x.l === l) && !galg.plat(g.woord).includes(l)); if (over) g.letters.push({ l: over, w, gok: true }); if (!galg.af(g)) { bewaar(); return 'Helaas, dat is het niet. De kat komt dichterbij.' } } else for (const l of new Set(t.replace(/[^a-z]/g, ''))) if (!g.letters.some(x => x.l === l)) g.letters.push({ l, w }) }
  else return false
  const uit = galg.af(g); if (uit) { const s = stand.galgstand ||= { m: 0, a: 0, kat: 0 }; if (uit === 'gewonnen') { if (g.van) s[w]++; else { s.samen = (s.samen || 0) + 1 } } else if (g.van) s[g.van]++; else s.kat++ ; g.wie = uit === 'gewonnen' ? w : g.van || 'kat'; if (g.van) gewonnen('galg', g.wie); else if (uit === 'gewonnen') gewonnen('galg', 'gelijk') }
}

/// Telt woorden die vrijwel alleen in het Nederlands voorkomen.
export function isNederlands(t) { const w = t.toLowerCase().match(/\p{L}+/gu) || [], n = w.filter(x => /^(het|een|en|van|met|voor|niet|naar|tot|uit|snijd?|snij|voeg|bak|kook|roer|toe|eetlepels?|theelepels?|uur|minuten|ui|uien|teentjes?|peper|zout|boter|melk|eieren|suiker|bloem|kip|kaas|door|meng|verwarm|oven|gram|el|tl|stuks?|op|aan|dan|zijn|of|om)$/.test(x)).length; return !w.length || n / w.length > .16 }
const bezigVertalen = new Map()
function vertaal(slug) { if (!bezigVertalen.has(slug)) bezigVertalen.set(slug, vertaalNu(slug).catch(e => { console.log('Vertalen:', e.message); return slug }).finally(() => bezigVertalen.delete(slug))); return bezigVertalen.get(slug) }
async function vertaalNu(slug) {
  const r = await mealie('/recipes/' + encodeURIComponent(slug)); if (!r.ok) return slug
  const x = await r.json(), al = (stand.vertaald ||= {}); if (al[x.id] === 'ja' || al[x.id] >= 3) return slug
  const ing = x.recipeIngredient || [], st = x.recipeInstructions || [], teksten = [], plek = t => { const v = tekst(t, 4000); return v ? teksten.push(v) - 1 : -1 }
  const p = { naam: plek(x.name), over: plek(x.description), tijd: plek(x.totalTime), ing: ing.map(g => [plek(regelVan(g)), plek(g.title)]), st: st.map(g => [plek(g.text), plek(g.title)]) }
  if (isNederlands(teksten.join(' '))) { al[x.id] = 'ja'; bewaar(); return slug }
  const nl = await vraagVertaling(teksten)
  if (!nl) { al[x.id] = (al[x.id] || 0) + 1; bewaar(); return slug }
  const f = path.join(MAP, 'recepten-origineel.json'); let oud = {}; try { oud = JSON.parse(fs.readFileSync(f, 'utf8')) } catch { /* nog geen */ } oud[x.id] = x; fs.writeFileSync(f, JSON.stringify(oud), { mode: 0o600 })
  const op = i => i < 0 ? '' : tekst(nl[i], 4000)
  const u = await mealie('/recipes/' + encodeURIComponent(slug), { method: 'PATCH', body: JSON.stringify({ name: op(p.naam).slice(0, 150) || x.name, description: op(p.over), totalTime: op(p.tijd) || x.totalTime, recipeIngredient: ing.map((g, i) => ({ ...(g.referenceId ? { referenceId: g.referenceId } : {}), title: op(p.ing[i][1]) || null, note: op(p.ing[i][0]), quantity: 0 })), recipeInstructions: st.map((g, i) => ({ ...g, title: op(p.st[i][1]), text: op(p.st[i][0]) })) }) })
  al[x.id] = u.ok ? 'ja' : (al[x.id] || 0) + 1; bewaar(); if (!u.ok) return slug
  for (const l of luisteraars) l.write('data: nieuw\n\n')
  return (await u.json()).slug
}
// Foto's bij recepten. Mealie geeft het snel op en schrijft dan \"no image\". Dan zoeken we hem zelf op de pagina.
export const zonderFoto = x => { const t = String(x?.image ?? '').trim().toLowerCase(); return !t || t === 'no image' || t === 'none' }
export function fotosVan(html, pagina) {
  const uit = [], erbij = t => { try { const u = new URL(String(t).trim().replace(/&amp;/g, '&').replace(/&#x2F;|&#47;/gi, '/'), pagina); if (/^https?:$/.test(u.protocol) && !uit.includes(u.href)) uit.push(u.href) } catch { /* geen adres */ } }, diep = v => { if (typeof v === 'string') erbij(v); else if (Array.isArray(v)) v.forEach(diep); else if (v) { if (v.url) diep(v.url); if (v.contentUrl) diep(v.contentUrl) } }
  const zoek = v => { if (Array.isArray(v)) return v.forEach(zoek); if (!v || typeof v !== 'object') return; if ([].concat(v['@type'] || []).includes('Recipe')) { diep(v.image); diep(v.thumbnailUrl) } if (v['@graph']) zoek(v['@graph']); if (v.mainEntity) zoek(v.mainEntity) }
  for (const m of html.matchAll(/<script[^>]*application\/ld\+json[^>]*>([\s\S]*?)<\/script/gi)) try { zoek(JSON.parse(m[1])) } catch { /* kapotte json */ }
  const waarde = (naam, tag) => tag.match(new RegExp(`\\s${naam}\\s*=\\s*("([^"]*)"|'([^']*)')`, 'i'))?.slice(2).find(x => x !== undefined)
  for (const [tag] of html.matchAll(/<meta\b[^>]*>/gi)) if (/^(og:image(:url|:secure_url)?|twitter:image(:src)?)$/i.test(waarde('property', tag) || waarde('name', tag) || '')) { const c = waarde('content', tag); if (c) erbij(c) }
  return uit.filter(u => !/^data:/.test(u)).slice(0, 8)
}
const buitenhuis = async u => { const { hostname } = new URL(u); if (!/\.[a-z]{2,}$/i.test(hostname) || /\.(local|lan|home|internal|localhost|arpa)$/i.test(hostname)) return false; const { lookup } = await import('node:dns/promises'); const l = await lookup(hostname, { all: true }).catch(() => []); return l.length > 0 && l.every(({ address: a }) => !/^(0\.|10\.|127\.|169\.254\.|192\.168\.|172\.(1[6-9]|2\d|3[01])\.|100\.(6[4-9]|[7-9]\d|1[01]\d|12[0-7])\.|::1?$|f[cd]|fe80|::ffff:)/i.test(a)) }
/// Haalt iets van een website, nooit van iets in huis. Ook niet via een omweg.
async function vanBuiten(u, soort, max, kop = {}) {
  for (let i = 0; i < 5; i++) { if (!await buitenhuis(u)) return null; const r = await fetch(u, { redirect: 'manual', headers: { Accept: soort, 'Accept-Language': 'nl', ...kop }, signal: AbortSignal.timeout(25000) }); if (r.status >= 300 && r.status < 400 && r.headers.get('location')) { u = new URL(r.headers.get('location'), u).href; continue } if (!r.ok || Number(r.headers.get('content-length')) > max) return null; const b = Buffer.from(await r.arrayBuffer()); return b.length <= max ? { b, soort: r.headers.get('content-type') || '' } : null }
  return null
}
async function fotoErbij(x) {
  if (!x?.orgURL || !zonderFoto(x)) return false
  const al = (stand.fotozoek ||= {}); if (al[x.id] >= 2) return false; al[x.id] = (al[x.id] || 0) + 1; bewaar()
  const pagina = await vanBuiten(x.orgURL, 'text/html', 6e6); if (!pagina) return false
  for (const f of fotosVan(pagina.b.toString(), x.orgURL)) try {
    const r = await vanBuiten(f, 'image/*', 15e6, { Referer: x.orgURL }), ext = r?.soort.match(/^image\/(jpeg|png|webp)/)?.[1]?.replace('jpeg', 'jpg'); if (!ext || r.b.length < 8000) continue
    const fd = new FormData(); fd.append('extension', ext); fd.append('image', new Blob([r.b], { type: r.soort }), 'recept.' + ext)
    if ((await fetch(`${MEALIE()}/api/recipes/${encodeURIComponent(x.slug)}/image`, { method: 'PUT', headers: { Authorization: 'Bearer ' + inst.mealie.sleutel }, body: fd, signal: AbortSignal.timeout(60000) })).ok) { for (const l of luisteraars) l.write('data: nieuw\n\n'); return true }
  } catch { /* volgende foto */ }
  return false
}
// Voor-, hoofd- of nagerecht. Het staat in Mealie zelf, dus de site en HomeHub zien hetzelfde.
export const SOORTEN = ['Voorgerecht', 'Hoofdgerecht', 'Nagerecht', 'Overig']
/// Raadt de soort uit de naam, uit het stuk voor "met" of "in". Kip in citroensaus is geen saus.
export function raadSoort(naam) {
  const n = String(naam || '').toLowerCase(), kop = n.split(/ (?:met|in|van|op|uit) /)[0]
  if (/hartige|maaltijd|plaattaart|pannenkoek/.test(kop)) return 'Hoofdgerecht'
  if (/(saus|dressing|dip|marinade|kruiden|kruidenmix|pesto|chutney|mayonaise|mayo|jam|bouillon|siroop|smoothie|limonade|cocktail|boter|brood|deeg|relish|guacamole|hummus|tzatziki)$/.test(kop) && !/garnalencocktail/.test(kop)) return 'Overig'
  if (/toetje|dessert|nagerecht|taart|cake|\bijs\b|ijsje|roomijs|mousse|pudding|tiramisu|brownie|koekje|koek\b|muffin|panna ?cotta|crumble|trifle|parfait|\bvla\b|pavlova|wafel|chocola|sorbet|cr[eè]me br|donut|cr[eê]pe|strudel|clafoutis/.test(kop)) return 'Nagerecht'
  if (/soep|crostini|bruschetta|carpaccio|won ?ton|loempia|hapje|borrel|tapas|amuse|voorgerecht|tartaartje|garnalencocktail|bitterbal|gyoza|dim ?sum|vitello/.test(kop)) return 'Voorgerecht'
  return 'Hoofdgerecht'
}
const soortVan = x => (x.recipeCategory || []).map(c => c.name).find(n => SOORTEN.includes(n)) || null
let soortrij = Promise.resolve()
function zetSoort(slug, soort) {
  const werk = soortrij.then(async () => {
    const l = await mealie('/organizers/categories?page=1&perPage=200'); if (!l.ok) return false
    let c = (await l.json()).items.find(x => x.name === soort); if (!c) { const n = await mealie('/organizers/categories', { method: 'POST', body: JSON.stringify({ name: soort }) }); if (!n.ok) return false; c = await n.json() }
    const o = await mealie('/recipes/' + encodeURIComponent(slug)); if (!o.ok) return false
    const rest = ((await o.json()).recipeCategory || []).filter(x => !SOORTEN.includes(x.name)), r = await mealie('/recipes/' + encodeURIComponent(slug), { method: 'PATCH', body: JSON.stringify({ recipeCategory: [...rest, { id: c.id, name: c.name, slug: c.slug, groupId: c.groupId }] }) })
    return r.ok
  })
  soortrij = werk.catch(() => false); return werk
}
/// Kijkt elke minuut of er ergens een nieuw recept bij kwam, ook als HomeHub het toevoegde.
async function vertaalNieuw() {
  if (!inst.mealie?.sleutel) return
  try { const r = await mealie('/recipes?page=1&perPage=200&orderBy=created_at&orderDirection=desc'); if (!r.ok) return; const alle_ = (await r.json()).items; for (const x of alle_) if (stand.vertaald?.[x.id] !== 'ja' && !(stand.vertaald?.[x.id] >= 3)) await vertaal(x.slug); for (const x of alle_.filter(x => !soortVan(x)).slice(0, 60)) await zetSoort(x.slug, raadSoort(x.name)); for (const x of alle_.filter(zonderFoto).slice(0, 30)) await fotoErbij(x) } catch (e) { console.log('Vertalen:', e.message) }
}
async function recepten(req, res, p, u, w, buiten) {
  if (p === '/api/koppel' && req.method === 'POST') {
    if (w !== 'm' || buiten) return stuur(res, 404, { fout: 'Onbekend.' })
    const sleutel = tekst((await lees(req)).sleutel, 600); let r
    try { r = await mealie('/users/self', {}, sleutel) } catch { return stuur(res, 503, { fout: 'Mealie geeft geen antwoord.' }) }
    if (!r.ok) return stuur(res, 400, { fout: 'Mealie kent deze sleutel niet.' })
    inst.mealie = { adres: MEALIE(), sleutel }; const f = path.join(MAP, 'instellingen.json'); fs.writeFileSync(f + '.nieuw', JSON.stringify(inst, null, 1), { mode: 0o600 }); fs.renameSync(f + '.nieuw', f)
    return stuur(res, 200, { ok: true })
  }
  if (!inst.mealie?.sleutel) return stuur(res, 200, { gekoppeld: false, zelf: w === 'm' && !buiten, recepten: [] })
  try {
    const lijst = async () => { const r = await mealie('/recipes?page=1&perPage=200&orderBy=created_at&orderDirection=desc'); if (!r.ok) throw Error(r.status === 401 ? 'De sleutel van Mealie werkt niet meer.' : 'Mealie doet het even niet.'); return (await r.json()).items }
    if (p === '/api/recepten') return stuur(res, 200, { gekoppeld: true, soorten: SOORTEN, recepten: (await lijst()).map(x => ({ soort: soortVan(x) || raadSoort(x.name), id: x.id, naam: x.name, slug: x.slug, tijd: x.totalTime || '', personen: x.recipeServings || 0, foto: String(x.image || '') })) })
    if (p === '/api/recept/foto') {
      const i = u.searchParams.get('id') || ''; if (!/^[0-9a-f-]{36}$/.test(i)) return stuur(res, 404, {})
      const r = await mealie(`/media/recipes/${i}/images/min-original.webp`); if (!r.ok) return stuur(res, 404, {})
      res.writeHead(200, { 'Content-Type': 'image/webp', 'Cache-Control': 'private, max-age=86400' }); return res.end(Buffer.from(await r.arrayBuffer()))
    }
    const vol = async slug => { const r = await mealie('/recipes/' + encodeURIComponent(slug)); if (!r.ok) return null; const x = await r.json(); return { soort: soortVan(x) || raadSoort(x.name), id: x.id, slug: x.slug, naam: x.name, tijd: x.totalTime || '', personen: x.recipeServings || 0, foto: String(x.image || ''), link: link(x.orgURL), nodig: (x.recipeIngredient || []).map(g => { const t = regelVan(g); return t && { tekst: t, product: g.food?.name || zoekwoord(t) } }).filter(Boolean), stappen: (x.recipeInstructions || []).map(s => s.text).filter(Boolean) } }
    if (p === '/api/recept' && req.method !== 'POST') { const slug = u.searchParams.get('naam') || '', x = GOED(slug) && await vol(slug); return x ? stuur(res, 200, x) : stuur(res, 404, { fout: 'Dit recept is er niet meer.' }) }
    if (p === '/api/recept/soort' && req.method === 'POST') { const b = await lees(req); if (!GOED(b.slug) || !SOORTEN.includes(b.soort)) return stuur(res, 400, { fout: 'Die soort ken ik niet.' }); return await zetSoort(b.slug, b.soort) ? stuur(res, 200, { ok: true }) : stuur(res, 400, { fout: 'Mealie wil dit niet bewaren.' }) }
    // Bewerken: wat niet veranderd is, blijft precies zoals Mealie het had.
    if (p === '/api/recept/bewaar' && req.method === 'POST') {
      const b = await lees(req), naam_ = tekst(b.naam, 150), regels = (v, max) => (Array.isArray(v) ? v : []).slice(0, 100).map(t => tekst(t, max)).filter(Boolean)
      if (!naam_) return stuur(res, 400, { fout: 'Geef het recept een naam.' })
      const nieuw = !b.slug
      if (nieuw) {
        if (!mag('recept' + w, 20, 36e5)) return stuur(res, 429, { fout: 'Dat zijn er veel in een uur. Eerst maar eens koken.' })
        const m = await mealie('/recipes', { method: 'POST', body: JSON.stringify({ name: naam_ }) }); if (!m.ok) return stuur(res, 400, { fout: 'Mealie wil dit recept niet maken.' }); b.slug = await m.json()
      }
      if (!GOED(b.slug)) return stuur(res, 404, { fout: 'Dit recept is er niet meer.' })
      const o = await mealie('/recipes/' + encodeURIComponent(b.slug)); if (!o.ok) return stuur(res, 404, { fout: 'Dit recept is er niet meer.' })
      const oud = await o.json(), pak = (lijst, van) => { const over = [...(lijst || [])]; return t => { const i = over.findIndex(x => van(x) === t); return i < 0 ? null : over.splice(i, 1)[0] } }
      const g = pak(oud.recipeIngredient, regelVan), st = pak(oud.recipeInstructions, x => tekst(x.text, 4000)), body = nieuw ? {} : { name: naam_ }
      if (b.nodig) body.recipeIngredient = regels(b.nodig, 300).map(t => g(t) || { note: t, quantity: 0 })
      if (b.stappen) body.recipeInstructions = regels(b.stappen, 4000).map(t => st(t) || { text: t })
      if (b.personen !== undefined) body.recipeServings = Math.min(Math.max(Math.round(Number(b.personen)) || 0, 0), 50)
      if (nieuw) { body.orgURL = link(b.link); body.recipeIngredient ||= []; body.recipeInstructions ||= [] }
      if (typeof b.tijd === 'string') body.totalTime = tekst(b.tijd, 60)
      const r = await mealie('/recipes/' + encodeURIComponent(b.slug), { method: 'PATCH', body: JSON.stringify(body) })
      if (!r.ok && nieuw) await mealie('/recipes/' + encodeURIComponent(b.slug), { method: 'DELETE' })
      else if (r.ok && nieuw) { stand.daden.push({ op: nu(), tekst: `een recept erbij gezet door ${naam(w)}` }); bewaar() }
      if (!r.ok) return stuur(res, 400, { fout: 'Mealie wil dit niet bewaren. Bestaat er al een recept met deze naam?' })
      const na = (await r.json()).slug; return stuur(res, 200, { slug: nieuw ? await vertaal(na) : na })
    }
    if (p === '/api/recept/nieuwefoto' && req.method === 'POST') {
      const slug = u.searchParams.get('naam') || '', stukken = []; let n = 0; if (!GOED(slug)) return stuur(res, 404, { fout: 'Dit recept is er niet meer.' })
      for await (const c of req) { n += c.length; if (n > 8e6) { stuur(res, 413, { fout: 'Deze foto is te groot.' }); req.destroy(); return } stukken.push(c) }
      const foto = Buffer.concat(stukken); if (foto[0] !== 0xff || foto[1] !== 0xd8) return stuur(res, 400, { fout: 'Dit is geen foto die ik kan lezen.' })
      if (!mag('foto' + w, 30, 36e5)) return stuur(res, 429, { fout: 'Dat zijn er veel in een uur. Wacht even.' })
      const f = new FormData(); f.append('extension', 'jpg'); f.append('image', new Blob([foto], { type: 'image/jpeg' }), 'recept.jpg')
      const r = await fetch(`${MEALIE()}/api/recipes/${encodeURIComponent(slug)}/image`, { method: 'PUT', headers: { Authorization: 'Bearer ' + inst.mealie.sleutel }, body: f, signal: AbortSignal.timeout(60000) })
      return r.ok ? stuur(res, 200, { ok: true }) : stuur(res, 400, { fout: 'Mealie wil deze foto niet.' })
    }
    if (p === '/api/recept') {
      // Uit gedeelde tekst de link vissen. Alleen echte websites, niets in huis.
      const url = String((await lees(req)).link || '').match(/https?:\/\/[^\s<>"]+/i)?.[0]?.slice(0, 600); let host; try { host = new URL(url).hostname } catch { return stuur(res, 400, { fout: 'Plak hier de link van een recept, die begint met https.' }) }
      if (!/\.[a-z]{2,}$/i.test(host) || /\.(local|lan|home|internal|localhost|arpa)$/i.test(host)) return stuur(res, 400, { fout: 'Dit is geen adres van een website.' })
      if (!mag('recept' + w, 20, 36e5)) return stuur(res, 429, { fout: 'Dat zijn er veel in een uur. Eerst maar eens koken.' })
      const al = (await lijst()).find(x => kaal(x.orgURL) === kaal(url)); if (al) return stuur(res, 200, { slug: al.slug, al: true })
      const r = await mealie('/recipes/create/url', { method: 'POST', body: JSON.stringify({ url }) }).catch(() => ({ ok: false }))
      // Soms klaagt Mealie over de foto, terwijl het recept er gewoon staat.
      if (!r.ok) { const toch = (await lijst(true)).find(x => kaal(x.orgURL) === kaal(url)); if (toch) return stuur(res, 200, { slug: toch.slug }) }
      if (!r.ok) return stuur(res, 400, { plakken: true, link: url, fout: /(^|\.)ah\.nl$/.test(host) ? 'Albert Heijn laat onze server niet binnen. Plak de tekst van de pagina.' : 'Hier kan ik geen recept uit halen. Plak de tekst van de pagina.' })
      const slug = await vertaal(await r.json()); if (!TEST) { const x_ = await mealie('/recipes/' + encodeURIComponent(slug)).then(q => q.json()).catch(() => null); if (x_) await Promise.race([fotoErbij(x_).catch(() => 0), new Promise(k => setTimeout(k, 15000))]) } stand.daden.push({ op: nu(), tekst: `een recept erbij gezet door ${naam(w)}` }); bewaar(); return stuur(res, 200, { slug })
    }
  } catch (e) { return stuur(res, 503, { fout: /Mealie/.test(e.message) ? e.message : 'Mealie geeft geen antwoord.' }) }
  return stuur(res, 404, { fout: 'Onbekend.' })
}

// MARK: Labelprinter

/// Geeft een pdf door aan de labelprinter-app, die zelf bijsnijdt. Eerst een voorbeeld, dan pas printen.
async function label(req, res, p, u, w) {
  const stukken = []; let n = 0
  for await (const c of req) { n += c.length; if (n > 20e6) { stuur(res, 413, { fout: 'Deze pdf is te groot. Maximaal 20 MB.' }); req.destroy(); return } stukken.push(c) }
  const pdf = Buffer.concat(stukken)
  if (!pdf.subarray(0, 1024).includes('%PDF-')) return stuur(res, 400, { fout: 'Dit is geen pdf.' })
  const print = p === '/api/label/print'
  if (!mag((print ? 'print' : 'proef') + w, print ? 15 : 120, 36e5)) return stuur(res, 429, { fout: 'Dat zijn er veel in een uur. Wacht even.' })
  const nr = Math.min(Math.max(parseInt(u.searchParams.get('label')) || 1, 1), 20), adres = inst.labelprinter || 'http://192.168.2.63:9180'
  let r; try { r = await fetch(adres + (print ? '/print' : `/preview?label=${nr}`), { method: 'POST', headers: { 'Content-Type': 'application/pdf' }, body: pdf, signal: AbortSignal.timeout(90000) }) } catch { return stuur(res, 503, { fout: 'De labelprinter geeft geen antwoord.' }) }
  if (!r.ok) { const j = await r.json().catch(() => ({})); return stuur(res, r.status === 400 ? 400 : 503, { fout: r.status === 400 ? `Dat lukt niet: ${tekst(j.error, 120) || 'de pdf is niet te lezen'}.` : `De printer meldt: ${tekst(j.error, 120) || 'er ging iets mis'}.` }) }
  if (print) { const j = await r.json(); stand.daden.push({ op: nu(), tekst: `${j.labels === 1 ? 'een label' : (Number(j.labels) || 1) + ' labels'} geprint voor ${naam(w)}` }); bewaar(); return stuur(res, 200, { ok: true, labels: Number(j.labels) || 1 }) }
  res.writeHead(200, { 'Content-Type': 'image/png', 'Cache-Control': 'no-store', 'X-Labels': String(Number(r.headers.get('x-labels')) || 1) }); res.end(Buffer.from(await r.arrayBuffer()))
}

// MARK: Voorraadkast

/// De drie vaste plekken en wat jullie er zelf bij maken. Oude namen gaan vanzelf mee.
const VAST = ['Koelkast', 'Keukenkast', 'Woonkamerkastjes'], plekken = () => [...VAST, ...(stand.plekken || [])], opPlek = p => plekken().find(x => x.toLowerCase() === String(p || '').trim().toLowerCase()) || ({ vriezer: 'Koelkast', berging: 'Woonkamerkastjes' })[String(p || '').trim().toLowerCase()] || 'Keukenkast'
/// Klopt het controlecijfer? Zo niet, dan las de camera verkeerd.
export const echteCode = c => /^(\d{8}|\d{12,14})$/.test(c) && [...c].reverse().reduce((n, x, i) => n + Number(x) * (i % 2 ? 3 : 1), 0) % 10 === 0
/// Vlees en kaas uit de winkel hebben de prijs in de code staan. Het eerste stuk is het product.
export const kern = c => { const k = c.length === 12 ? '0' + c : c; return /^2\d{12}$/.test(k) ? k.slice(0, 7) : k }
/// Zoekt een streepjescode op bij Open Food Facts en de zusjes voor verzorging en spullen. Wat jij zelf invulde, gaat voor.
async function product(ruw) {
  const code = kern(ruw); if (stand.producten[code]) return { code, ...stand.producten[code] }
  if (code.length === 7) return { code, naam: '', merk: '' }
  let stuk = false
  for (const site of ['food', 'beauty', 'products', 'petfood']) try {
    const r = await fetch(`https://world.open${site}facts.org/api/v2/product/${code}.json?fields=product_name,product_name_nl,lang,brands,quantity`, { headers: { 'User-Agent': 'HomeHub thuisgebruik' }, signal: AbortSignal.timeout(7000) }); if (r.status === 404) continue; if (!r.ok) { stuk = true; continue }
    const p = (await r.json()).product, merk = tekst((p?.brands || '').split(',')[0], 30), naam = tekst(p?.product_name_nl || p?.product_name, 60) || ''
    if (naam) { const maat = tekst(p?.quantity, 20); return { code, naam: [naam, maat && !naam.toLowerCase().replace(/ /g, '').includes(maat.toLowerCase().replace(/ /g, '')) && maat].filter(Boolean).join(' '), merk, ...(!p?.product_name_nl && p?.lang !== 'nl' ? { vreemd: true } : {}) } }
  } catch { stuk = true }
  return { code, naam: '', merk: '', ...(stuk ? { stuk: true } : {}) }
}
/// Zet iets in de voorraad, of telt op bij wat er al ligt.
function erin({ naam, code = '', merk = '', aantal = 1, houdbaar = null, plek }) {
  const p = opPlek(plek), al = stand.voorraad.find(v => v.plek === p && v.houdbaar === houdbaar && (v.naam === naam || (code && v.code === code))); if (al) { al.aantal = Math.min(al.aantal + aantal, 99); return al }
  const v = { id: id(), naam, code, merk, aantal, houdbaar, plek: p, op: nu() }; stand.voorraad.push(v); stand.voorraad = stand.voorraad.slice(-1000); return v
}
const gescand = new Map(), teVertalen = new Map(); let vertaalKlok = null
/// Een buitenlandse naam gaat na het scannen naar het Nederlands, een handvol tegelijk. Gaf jij hem intussen zelf een naam, dan blijft die staan.
function naarNederlands(p) { if (teVertalen.has(p.code) || stand.producten[p.code]) return; teVertalen.set(p.code, p); clearTimeout(vertaalKlok); vertaalKlok = setTimeout(() => vertaalNamen().catch(e => console.log('Namen:', e.message)), TEST ? 20 : 4000); vertaalKlok.unref?.() }
async function vertaalNamen() {
  const lijst = [...teVertalen.values()].slice(0, 30); if (!lijst.length) return
  const nl = await vraagVertaling(lijst.map(p => p.naam)); for (const p of lijst) teVertalen.delete(p.code)
  lijst.forEach((p, i) => {
    const naam = tekst(nl?.[i], 80); if (!naam || stand.producten[p.code]) return
    stand.producten[p.code] = { naam, merk: p.merk }; for (const v of stand.voorraad) if (v.code === p.code && v.naam === p.naam) v.naam = naam
  })
  if (nl) { bewaar(); for (const l of luisteraars) l.write('data: nieuw\n\n') } if (teVertalen.size) return vertaalNamen()
}
/// Eén piepje van de scanner. Herkend gaat meteen de voorraad in, onbekend komt op een lijstje om een naam te geven.
async function scan(b) {
  const ruw = String(b.code || ''), zet = tekst(b.zet, 40); if (!echteCode(ruw)) return null
  // Dezelfde scan nog eens gestuurd door een haperende verbinding telt niet dubbel.
  if (zet && gescand.has(zet)) return gescand.get(zet)
  const werk = (async () => {
    const p = await product(ruw), plek = opPlek(b.plek); let uit
    if (p.naam) { const v = erin({ naam: p.naam, code: p.code, merk: p.merk, houdbaar: p.dagen > 0 ? plus(dag(), p.dagen) : null, plek }); if (p.vreemd) naarNederlands(p); uit = { bekend: true, code: p.code, id: v.id, naam: v.naam, merk: v.merk, aantal: v.aantal, plek } }
    else { const l = (stand.onbekend ||= []), al = l.find(x => x.code === p.code && x.plek === plek); if (al) { al.aantal = Math.min(al.aantal + 1, 99); al.op = nu() } else l.push({ id: id(), code: p.code, plek, aantal: 1, op: nu() }); const x = al || l.at(-1); if (p.stuk) x.stuk = true; stand.onbekend = l.slice(-200); uit = { bekend: false, code: p.code, id: x.id, aantal: x.aantal, plek, stuk: !!p.stuk } }
    bewaar(); for (const l of luisteraars) l.write('data: nieuw\n\n'); return uit
  })()
  if (zet) { gescand.set(zet, werk); if (gescand.size > 500) gescand.delete(gescand.keys().next().value) } return werk
}
/// Was de opzoekdienst er even niet, dan proberen we het later nog eens.
async function zoekNa() { for (const x of (stand.onbekend || []).filter(x => x.stuk).slice(0, 10)) { const p = await product(x.code); if (p.stuk) return; delete x.stuk; if (p.naam && stand.onbekend.includes(x)) { stand.onbekend = stand.onbekend.filter(y => y !== x); erin({ naam: p.naam, code: p.code, merk: p.merk, aantal: x.aantal, plek: x.plek }) } bewaar() } }
if (!TEST) setInterval(() => zoekNa().catch(() => 0), 10 * 60000).unref()
const bijnaOver = (vandaag, n = 3) => stand.voorraad.filter(v => v.houdbaar && v.houdbaar <= plus(vandaag, n)).sort((a, b) => a.houdbaar.localeCompare(b.houdbaar))

// MARK: Steam

/// Kijkt één keer per dag of iets van de verlanglijst goedkoper is geworden. Alleen nummers en prijzen, geen account.
async function steamKijk(vandaag) {
  const s = stand.steam, lager = []
  for (let i = 0; i < s.wens.length; i += 40) {
    try {
      const r = await fetch(`https://store.steampowered.com/api/appdetails?appids=${s.wens.slice(i, i + 40).map(w => w.id).join(',')}&cc=nl&filters=price_overview`, { signal: AbortSignal.timeout(15000) }), j = await r.json()
      for (const w of s.wens.slice(i, i + 40)) { const p = j[w.id]?.data?.price_overview; if (!p) continue; if (s.prijs[w.id] !== undefined && p.final < s.prijs[w.id]) lager.push({ ...w, nu: p.final, korting: p.discount_percent }); s.prijs[w.id] = p.final }
    } catch (e) { console.log('Steam:', e.message) }
  }
  s.op = vandaag; bewaar()
  if (!lager.length) return
  const e = c => '€ ' + (c / 100).toFixed(2).replace('.', ',')
  await meld({ soort: 'huis', titel: lager.length === 1 ? `${lager[0].naam || 'Een spel'} is goedkoper` : `${lager.length} spellen van je lijst zijn goedkoper`, bericht: lager.slice(0, 4).map(l => `${l.naam || l.id}: ${e(l.nu)}`).join(', ') + '. Zet het eerst op je afkoellijst. Ik zeg het maar.', link: 'homehub://steam' })
}

// MARK: Reisdagboek

/// Waar je was. Apart bestand, alleen te lezen met de sleutel van HomeHub, dus nooit in de webapp van een ander.
const DAGBOEK = path.join(MAP, 'reisdagboek.json')
let boek = []; try { boek = JSON.parse(fs.readFileSync(DAGBOEK, 'utf8')) } catch { /* nog leeg */ }
function boekBij(lijst) {
  const bekend = new Map(boek.map((b, i) => [b.op, i]))
  for (const b of lijst.slice(0, 500)) {
    const op = Number(b.op), lat = Number(b.lat), lon = Number(b.lon)
    if (!(op > 1.6e12 && op < nu() + 864e5 && Math.abs(lat) <= 90 && Math.abs(lon) <= 180)) continue
    const rij = { op, tot: Number(b.tot) > op ? Number(b.tot) : null, lat: Math.round(lat * 1e5) / 1e5, lon: Math.round(lon * 1e5) / 1e5, naam: tekst(b.naam, 80) }
    if (bekend.has(op)) boek[bekend.get(op)] = rij; else { bekend.set(op, boek.length); boek.push(rij) }
  }
  boek = boek.sort((a, b) => a.op - b.op).slice(-60000); boekSchrijf()
}
const boekSchrijf = () => { fs.writeFileSync(DAGBOEK + '.nieuw', JSON.stringify(boek), { mode: 0o600 }); fs.renameSync(DAGBOEK + '.nieuw', DAGBOEK) }

// MARK: Filmlicht

/// Kijkt of er thuis iets speelt. Pauze zet het licht snel terug, stoppen pas na een halve minuut, want vaak volgt er nog een aflevering.
export const licht = { stand: 'uit', sinds: 0 }
export function filmlicht(sessies, t = nu()) {
  const thuis = sessies.filter(s => ['Movie', 'Episode'].includes(s.NowPlayingItem?.Type) && (thuisadres(s.RemoteEndPoint) || viaTunnel(s, t)))
  const speelt = thuis.some(s => !s.PlayState?.IsPaused), wens = speelt ? 'dim' : 'uit'
  if (wens === licht.stand) { licht.sinds = 0; return null }
  licht.sinds ||= t
  const geduld = wens === 'dim' ? 0 : thuis.length ? 3000 : 30000
  if (t - licht.sinds < geduld) return null
  licht.stand = wens; licht.sinds = 0
  return { soort: 'filmlicht', wat: wens === 'dim' ? 'dim' : 'terug' }
}
export const thuisadres = a => { const ip = (a || '').replace(/^::ffff:/, '').replace(/^\[|\](:\d+)?$/g, ''); return inst.thuisnet ? ip.startsWith(inst.thuisnet) : false }
/// HomeHub kijkt via de eigen Tailscale-verbinding, en dan ziet Jellyfin alleen het adres van de server zelf.
/// De server beantwoordt daarom de vraag of die iPhone nu op de wifi thuis zit (samen-thuis.sh). Eenmaal thuis blijft dat gelden tot de film stopt.
const tunnelThuis = new Set()
export function viaTunnel(s, t = nu(), lees = f => fs.readFileSync(f, 'utf8')) {
  if (!/^(::ffff:)?172\.17\.0\.1$/.test(s.RemoteEndPoint || '')) return false
  const wie = `${s.Id || s.DeviceId}|${s.NowPlayingItem?.Id}`
  if (tunnelThuis.has(wie)) return true
  try { const a = JSON.parse(lees(path.join(MAP, 'thuis.json'))); if (a.thuis === true && Math.abs(t - a.op * 1000) < 20000) { tunnelThuis.add(wie); if (tunnelThuis.size > 200) tunnelThuis.delete(tunnelThuis.values().next().value); return true } } catch { /* nog geen antwoord */ }
  try { fs.writeFileSync(path.join(MAP, 'vraag-thuis'), String(t)) } catch { /* volgende keer */ }
  return false
}
async function kijkJellyfin() {
  try { const m = filmlicht(await (await jelly('/Sessions?activeWithinSeconds=60')).json()); if (m) await meld(m) } catch { /* Jellyfin start opnieuw op of is even weg */ }
}

// MARK: Moordspel

/// De avond in stappen. Bij een ronde of verhoor staat welke het is.
const STAPPEN = [['proloog'], ['ronde', 0], ['verhoor', 0], ['ronde', 1], ['wending'], ['verhoor', 1], ['ronde', 2], ['stemmen'], ['einde']]
const hint = k => typeof k === 'string' ? k : k.tekst
function deel(s, z) {
  // Elke ronde krijgt iedereen eigen aanwijzingen; samen hebben jullie ze allemaal.
  const hints = z.rondes[s.ronde].hints, geef = (p, tekst) => p.kaarten.push({ tekst, ronde: s.ronde })
  if (s.spelers.length >= hints.length) s.spelers.forEach((p, i) => geef(p, hints[i % hints.length]))
  else hints.forEach((h, i) => geef(s.spelers[(i + s.ronde) % s.spelers.length], h))
}
const magHoren = s => s.spelers.length <= 3 ? 2 : 1
const en = l => l.length < 2 ? l.join('') : l.slice(0, -1).join(', ') + ' en ' + l.at(-1)
function punten(s, z, p) { return (s.stemmen[p.id] === z.dader ? 3 : 0) + (p.vermoeden === z.dader ? 1 : 0) + (p.gelukt ? 1 : 0) }
function ranglijst() { const t = {}; for (const u of stand.uitslagen) for (const [n, p] of Object.entries(u.punten || Object.fromEntries((u.goed || []).map(n => [n, 3])))) { t[n] ??= { naam: n, punten: 0, zaken: 0 }; t[n].punten += p; t[n].zaken++ } return Object.values(t).sort((a, b) => b.punten - a.punten).slice(0, 8) }

// Vertellen: de muziek start op de JBL Bar, daarna leest de Echo in stukjes voor. Amazon weigert opdrachten die te snel na elkaar komen, dus er zit altijd rust tussen.
let vertelNr = 0, laatstGezegd = 0
const muziekAdres = n => `${inst.eigenadres || 'http://192.168.2.63:8377'}/geluid/${n}.mp3`
export function stukjes(t, max = 420) { const uit = ['']; for (const z of t.match(/[^.!?]+[.!?]+\s*|[^.!?]+$/g) || []) { if (uit.at(-1) && uit.at(-1).length + z.length > max) uit.push(''); uit[uit.length - 1] += z } return uit.map(x => x.trim()).filter(Boolean) }
async function vertel(s, rij) {
  const nr = ++vertelNr; if (!s.geluid) return
  const wacht = ms => TEST ? null : new Promise(k => setTimeout(k, ms))
  for (const x of rij) {
    if (x.wacht) await wacht(x.wacht)
    if (nr !== vertelNr) return
    if (x.effect === 'einde') s.schoon = true
    if (x.effect || x.muziek) { meld({ soort: 'spel', tekst: '', effect: x.effect || '', geluid: '', muziek: x.muziek ? muziekAdres(x.muziek) : '' }); if (x.tekst) await wacht(x.na ?? 6500) }
    for (const t of x.tekst ? stukjes(x.tekst) : []) {
      if (!TEST && nu() - laatstGezegd < 7000) await wacht(7000 - (nu() - laatstGezegd))
      if (nr !== vertelNr) return
      laatstGezegd = nu(); meld({ soort: 'spel', tekst: t, effect: '', geluid: '', muziek: '' }); await wacht(t.length / 13 * 1000 + 3500)
    }
  }
}
function spelVoor(speler, baas) {
  const s = stand.spel
  if (!s) return null
  const z = zaken.find(z => z.id === s.zaak), ik = s.spelers.find(p => p.id === speler), wie = id => z.verdachten.find(v => v.id === id)?.naam, einde = s.fase === 'einde'
  const tekst_ = { lobby: null, proloog: z.intro, ronde: z.rondes[s.ronde].tekst, verhoor: s.verhoor ? 'Het tweede verhoor. Nu weten jullie meer. Wie moet er nog eens komen uitleggen hoe het zit?' : 'Tijd voor het verhoor. Kies wie jij wilt ondervragen. Alleen jij hoort het antwoord.', wending: z.wending, stemmen: 'Wie heeft het gedaan?', einde: null }[s.fase]
  return { code: s.code, fase: s.fase, stap: s.stap, stappen: STAPPEN.length, ronde: s.ronde, rondes: z.rondes.length, titel: z.titel, intro: z.intro, verteller: tekst_, bij: s.fase === 'ronde' ? z.bij[s.ronde] : null, verdachten: z.verdachten, sinds: s.sinds,
    spelers: s.spelers.map(p => ({ id: p.id, naam: p.naam, koos: s.stemmen[p.id] !== undefined, klaar: s.fase === 'verhoor' ? p.gehoord.filter(g => g.keer === s.verhoor).length >= magHoren(s) : s.fase === 'wending' ? !!p.vermoeden : undefined })),
    ik: ik ? { id: ik.id, naam: ik.naam, kaarten: ik.kaarten.map(hint), nieuw: s.fase === 'ronde' ? ik.kaarten.filter(k => k.ronde === s.ronde).map(hint) : [], gehoord: ik.gehoord.map(g => ({ naam: wie(g.wie), icoon: z.verdachten.find(v => v.id === g.wie)?.icoon, tekst: z.verhoor[g.wie][g.keer], nu: s.fase === 'verhoor' && g.keer === s.verhoor, wie: g.wie })), nogHoren: s.fase === 'verhoor' ? magHoren(s) - ik.gehoord.filter(g => g.keer === s.verhoor).length : 0, opdracht: ik.opdracht, gelukt: !!ik.gelukt, vermoeden: ik.vermoeden || null, stem: s.stemmen[ik.id] ?? null } : null,
    baas, geluid: s.geluid, oplossing: einde ? { dader: z.dader, tekst: z.oplossing, goed: s.spelers.filter(p => s.stemmen[p.id] === z.dader).map(p => p.naam), scores: s.spelers.map(p => ({ naam: p.naam, koos: wie(s.stemmen[p.id]) || null, goed: s.stemmen[p.id] === z.dader, vroeg: p.vermoeden === z.dader, opdracht: p.opdracht, gelukt: !!p.gelukt, punten: punten(s, z, p) })).sort((a, b) => b.punten - a.punten) } : null }
}
/// Wat er na de oplossing wordt voorgelezen: wie het goed had, wie niet, en wie er wint.
export function slotwoord(s, z) {
  const goed = s.spelers.filter(p => s.stemmen[p.id] === z.dader).map(p => p.naam), fout = s.spelers.filter(p => s.stemmen[p.id] !== z.dader), wie = id => z.verdachten.find(v => v.id === id)?.naam
  const uit = [goed.length === s.spelers.length ? `En jullie hadden het allemaal goed! Een applaus voor ${en(goed)}.` : goed.length ? `Goed geraden door ${en(goed)}. Knap gespeurd.` : 'Niemand had het goed. De dader lacht het laatst.']
  for (const p of fout) uit.push(s.stemmen[p.id] ? `${p.naam} dacht aan ${wie(s.stemmen[p.id])}. Fout, maar wel met overtuiging.` : `${p.naam} heeft niemand aangewezen. Voorzichtig, of in slaap gevallen.`)
  const vroeg = s.spelers.filter(p => p.vermoeden === z.dader).map(p => p.naam); if (vroeg.length) uit.push(`${en(vroeg)} rook halverwege al onraad. Dat is een punt extra.`)
  const op = s.spelers.filter(p => p.gelukt); for (const p of op) uit.push(`De geheime opdracht van ${p.naam} was: ${p.opdracht} En dat is gelukt.`)
  const l = s.spelers.map(p => [p.naam, punten(s, z, p)]).sort((a, b) => b[1] - a[1]), top = l.filter(x => x[1] === l[0][1]).map(x => x[0])
  uit.push(`De eindstand. ${l.map(([n, p]) => `${n}: ${p} ${p === 1 ? 'punt' : 'punten'}.`).join(' ')}`)
  uit.push(l[0][1] === 0 ? 'Er is vanavond geen winnaar. Behalve de dader dan.' : top.length === 1 ? `De beste speurder van vanavond is ${top[0]}. Gefeliciteerd.` : `Gelijkspel tussen ${en(top)}. Dan moeten jullie nog een zaak doen.`)
  return uit.join(' ')
}
function spelActie(b, speler) {
  const s = stand.spel
  if (b.wat === 'proef') { if (s && s.fase !== 'lobby') return; if (mag('proef' + speler, 8, 10 * 60e3)) vertel({ geluid: true }, [{ muziek: 'spook' }, { wacht: 9000, effect: 'proefstart', muziek: 'spook-donder', na: 13000, tekst: 'Dit is een geluidstest. Als het goed is, hoorde je net een flinke donderslag. Er is nog niemand vermoord.' }, { wacht: 2000, effect: 'proef' }]); return }
  if (b.wat === 'nieuw') {
    const over = zaken.filter(z => !stand.uitslagen.slice(0, zaken.length - 1).some(u => u.zaak === z.id)), z = zaken.find(z => z.id === b.zaak) || over[crypto.randomInt(over.length)]
    stand.spel = { code: String(crypto.randomInt(1000, 10000)), zaak: z.id, fase: 'lobby', stap: -1, ronde: 0, verhoor: 0, spelers: [], stemmen: {}, geluid: b.geluid !== false, op: nu(), sinds: nu() }
    // Alvast muziek in de wachtkamer, dan is de JBL Bar wakker als het begint.
    vertel(stand.spel, [{ muziek: z.muziek[0].split('-')[0] }])
    return
  }
  if (!s) return
  const z = zaken.find(z => z.id === s.zaak)
  if (b.wat === 'stop') { vertelNr++; if (s.geluid && !s.schoon) meld({ soort: 'spel', tekst: '', effect: s.fase === 'lobby' ? 'proef' : 'einde', geluid: '', muziek: '' }); stand.spel = null; return }
  if (b.wat === 'opnieuw') { const t = { proloog: z.intro, ronde: `${z.rondes[s.ronde].tekst} ${z.bij[s.ronde]}`, wending: z.wending, einde: z.oplossing }[s.fase]; if (t && s.geluid && mag('opnieuw', 8, 10 * 60e3)) vertel(s, [{ tekst: t }, ...(s.fase === 'einde' ? [{ tekst: slotwoord(s, z) }] : [])]); return }
  if (b.wat === 'start' ? s.fase !== 'lobby' || s.spelers.length < 2 : b.wat === 'verder' ? s.fase === 'lobby' || s.fase === 'stemmen' || s.fase === 'einde' : b.wat !== 'onthul' || s.fase !== 'stemmen') return
  // Twee keer tikken mag niet twee stappen overslaan.
  if (Number.isInteger(b.stap) && b.stap !== s.stap) return
  const [fase, nr] = STAPPEN[++s.stap]; s.fase = fase; s.sinds = nu()
  if (fase === 'ronde') { s.ronde = nr; deel(s, z) } else if (fase === 'verhoor') s.verhoor = nr
  if (fase === 'proloog') { const l = [...opdrachten].sort(() => crypto.randomInt(3) - 1); s.spelers.forEach((p, i) => { p.opdracht = l[i % l.length] }) }
  const por = { wacht: 4 * 60e3, tekst: porren[crypto.randomInt(porren.length)] }
  if (fase === 'proloog') vertel(s, [{ effect: 'start', muziek: z.muziek[0], na: 9000, tekst: `Goedenavond. Welkom bij het moordspel. De speurders van vanavond zijn ${en(s.spelers.map(p => p.naam))}. Deze zaak heet: ${z.titel}.` }, { tekst: z.intro }, { tekst: z.voorstel }, { tekst: 'Eén van hen heeft het gedaan. Vertrouw niemand. Ook elkaar niet, want iedereen heeft een geheime opdracht op zijn telefoon. Zijn jullie er klaar voor? Dan beginnen we met het onderzoek.' }])
  else if (fase === 'ronde') vertel(s, [{ effect: 'schrik', muziek: z.muziek[[1, 2, 4][nr]], na: 9000, tekst: z.rondes[nr].tekst }, { tekst: z.bij[nr] }, { tekst: ['Er staan nieuwe aanwijzingen op jullie telefoon. Vertel elkaar wat je weet, of wat je wilt dat de ander denkt.', 'Kijk op je telefoon voor nieuwe aanwijzingen.', 'Dit zijn de laatste aanwijzingen. Daarna moeten jullie kiezen.'][nr] }, por])
  else if (fase === 'verhoor') vertel(s, [{ effect: 'verhoor', muziek: ['verhoor-klop', 'verhoor-telefoon'][nr], na: 9000, tekst: nr ? 'Het tweede verhoor. Wie moet er nog eens komen uitleggen hoe het zit? Kies op je telefoon. Let op wat iemand zegt, en vooral op wat iemand per ongeluk zegt.' : 'Tijd voor het verhoor. Kies op je telefoon wie jij wilt ondervragen. Alleen jij krijgt het antwoord te lezen. Wat je ermee doet, moet je zelf weten.' }, por])
  else if (fase === 'wending') vertel(s, [{ effect: 'schrik', muziek: z.muziek[3], na: 9000, tekst: z.wending }, { tekst: 'Wie verdenk jij op dit moment? Geef het stiekem door op je telefoon. Heb je het nu al goed, dan krijg je straks een extra punt.' }])
  else if (fase === 'stemmen') vertel(s, [{ effect: 'stil', muziek: 'klok-hart', na: 9000, tekst: `Het is tijd. Er is genoeg gepraat. ${en(z.verdachten.map(v => v.naam))}. Wijs in stilte de dader aan op je telefoon. En vertel eerlijk of je geheime opdracht is gelukt.` }])
  else if (fase === 'einde') {
    stand.uitslagen.unshift({ zaak: z.id, op: nu(), goed: s.spelers.filter(p => s.stemmen[p.id] === z.dader).map(p => p.naam), punten: Object.fromEntries(s.spelers.map(p => [p.naam, punten(s, z, p)])) }); stand.uitslagen = stand.uitslagen.slice(0, 200)
    { const u = stand.uitslagen[0].punten, pm = u[naam('m')], pa = u[naam('a')]; if (pm !== undefined && pa !== undefined) gewonnen('moord', pm === pa ? 'gelijk' : pm > pa ? 'm' : 'a') }
    vertel(s, [{ effect: 'stil', muziek: 'feest-trom', na: 5000, tekst: `De dader is... ${z.verdachten.find(v => v.id === z.dader).naam}!` }, { tekst: z.oplossing }, { effect: 'feest', tekst: slotwoord(s, z), na: 500 }, { wacht: 75e3, effect: 'einde' }])
  }
}
/// Wat een speler op zijn eigen telefoon kiest.
function spelKeuze(wat, b, speler) {
  const s = stand.spel, p = s?.spelers.find(x => x.id === speler), z = s && zaken.find(z => z.id === s.zaak), kan = z?.verdachten.some(v => v.id === b.wie); if (!p) return false
  if (wat === 'stem' && s.fase === 'stemmen' && kan) s.stemmen[speler] = b.wie
  else if (wat === 'vermoeden' && s.fase === 'wending' && kan) p.vermoeden = b.wie
  else if (wat === 'opdracht' && s.fase === 'stemmen') p.gelukt = b.gelukt === true
  else if (wat === 'hoor' && s.fase === 'verhoor' && kan && !p.gehoord.some(g => g.wie === b.wie && g.keer === s.verhoor) && p.gehoord.filter(g => g.keer === s.verhoor).length < magHoren(s)) p.gehoord.push({ wie: b.wie, keer: s.verhoor })
  else return false
  bewaar(); for (const l of luisteraars) l.write('data: nieuw\n\n')
  return true
}

// MARK: Wie ben je

const geheim = inst.geheim, fouten = new Map()
const tekenaar = t => crypto.createHmac('sha256', geheim).update(t).digest('hex').slice(0, 32)
const gelijk = (a, b) => { const x = Buffer.from(String(a)), y = Buffer.from(String(b)); return x.length === y.length && crypto.timingSafeEqual(x, y) }
const koek = (req, n) => (req.headers.cookie || '').split(/; */).map(c => c.split('=')).find(c => c[0] === n)?.[1]
/// Het tweede wachtwoord wordt nooit bewaard, alleen een versleutelde vorm waar je het niet uit kunt halen.
const hak = (t, zout) => crypto.scryptSync(String(t || '').normalize('NFC').slice(0, 200), zout, 32).toString('hex')
const klopt = (t, x) => typeof t === 'string' && gelijk(hak(t, x.zout), x.hak)
const bewaarInst = () => { const f = path.join(MAP, 'instellingen.json'); fs.writeFileSync(f + '.nieuw', JSON.stringify(inst, null, 1), { mode: 0o600 }); fs.renameSync(f + '.nieuw', f) }
const binnenlaten = res => { const v = `a.${versieVan('a')}`; zetKoek(res, 'samen', `${v}.${tekenaar(v)}`, 400) }
/// Instellen, wijzigen of weghalen. Iedereen die was ingelogd moet daarna opnieuw, behalve wie het net deed.
async function extraWachtwoord(req, res, w, ip, buiten) {
  if (!['m', 'a'].includes(w)) return stuur(res, 403, { fout: 'Niet toegestaan' })
  const b = await lees(req), nieuw = String(b.nieuw || '')
  if (w === 'a') {
    if (opSlot(ip, buiten)) return stuur(res, 429, { fout: 'Te vaak geprobeerd. Wacht een kwartier.' })
    if (!(inst.pin && gelijk(inst.pin, tekenaar('pin:' + b.pin))) || (inst.extra && !klopt(b.oud, inst.extra))) { fout(ip, 6, buiten); return stuur(res, 400, { fout: inst.extra ? 'De pincode of het oude wachtwoord klopt niet.' : 'De pincode klopt niet.' }) }
  }
  if (b.weg === true) delete inst.extra
  else {
    if ([...nieuw].length < 12) return stuur(res, 400, { fout: 'Neem minstens 12 tekens. Een zinnetje is het makkelijkst.' })
    if (nieuw.length > 200) return stuur(res, 400, { fout: 'Dat is wel heel lang. Hooguit 200 tekens.' })
    if (new Set(nieuw.toLowerCase()).size < 5 || /^\d+$/.test(nieuw)) return stuur(res, 400, { fout: 'Deze is te makkelijk te raden. Neem een paar woorden achter elkaar.' })
    const zout = crypto.randomBytes(16).toString('hex'); inst.extra = { zout, hak: hak(nieuw, zout) }
  }
  inst.pinversie = (inst.pinversie || 1) + 1; bewaarInst(); if (w === 'a') binnenlaten(res)
  return stuur(res, 200, { ok: true })
}
const versieVan = w => w === 'a' ? String(inst.pinversie || 1) : '1'
function wie(req, buiten) {
  // Van buiten kan alleen je partner inloggen. De sleutel van HomeHub en de link van de tablet werken daar niet.
  if (buiten) { const [w, versie, t] = (koek(req, 'samen') || '').split('.'); return w === 'a' && versie === versieVan('a') && gelijk(t || '', tekenaar(`a.${versie}`)) ? 'a' : null }
  const h = req.headers.authorization
  if (h && gelijk(h, 'Bearer ' + inst.appsleutel)) return 'm'
  // De tablet toont de pagina in een kader van Home Assistant. Daar mogen geen koekjes, dus staat de sleutel in het adres.
  const los = new URL(req.url, 'http://x').searchParams.get('s'), k = los?.startsWith('tablet.') ? los : koek(req, 'samen')
  if (k) { const [w, versie, t] = k.split('.'); if (['m', 'a', 'tablet'].includes(w) && versie === versieVan(w) && gelijk(t || '', tekenaar(`${w}.${versie}`))) return w }
  return null
}
const zetKoek = (res, n, v, dagen) => res.appendHeader('Set-Cookie', `${n}=${v}; Path=/; Max-Age=${dagen * 86400}; HttpOnly; SameSite=Lax${res.buiten ? '; Secure' : ''}`)

// MARK: Overzicht

/// Verandert als de site is bijgewerkt. De tablet laadt zichzelf dan opnieuw.
const VERSIE = crypto.createHash('sha256').update(['app.js', 'stijl.css', 'spellen2.js', 'spellen2.css', 'gedeeld.mjs'].map(f => fs.readFileSync(path.join(HIER, 'web', f))).join('')).digest('hex').slice(0, 10)

function samenSpel(w) {
  quizTijd()
  return { kent: kent.voor(stand.kent, w), kentstand: stand.kentstand, zee: zee.voor(stand.zee, w), zeestand: stand.zeestand, woord: woordduel.voor(stand.woord, w), woordstand: stand.woordstand, quiz: quiz.voor(stand.quiz, w, nu()), filmquizstand: stand.filmquizstand, muziekquizstand: stand.muziekquizstand, muzieklijsten: muzieklijsten().map(({ uri, ...l }) => l), katten: katten.voor(stand.katten || [], dag()), dierenarts: stand.dierenarts || null,
    golf: golf.voor(stand.golf, w), golfstand: stand.golfstand, bke: bke.voor(stand.bke), bkestand: stand.bkestand, keer: keer.voor(stand.keer), keerbord: keer.vast, keerstand: stand.keerstand, pesten: pesten.voor(stand.pesten, w), pestenstand: stand.pestenstand, wieben: wieben.voor(stand.wieben, w), wiebenstand: stand.wiebenstand, ...Object.fromEntries(Object.entries(SPEL).flatMap(([id, x]) => [[id, stand[id] ? x.voor(stand[id], w, nu()) : null], [id + 'stand', stand[id + 'stand'] || null]])), prijzen: (prijzen.bekers(prijzen.kast(stand), maandnu(), nu()), prijzen.voor(stand.prijzen, maandnu(), dag())) }
}
/// Alle spellen, in de volgorde van de tegels. HomeHub toont deze lijst ook, dus een nieuw spel verschijnt daar vanzelf.
const SPELLEN = [['prijzen', '🏆', 'Prijzenkast', 'Punten, medailles en bonnen'], ...TEGELS, ['golf', '📡', 'Golflengte', 'Zit je op één lijn?'], ['keer', '🖍️', 'Kruis en kleur', 'Gooi, kies en kruis aan'], ['pesten', '🃏', 'Pesten', 'Zeven kleeft, acht wacht'], ['wieben', '🤔', 'Wie ben ik?', 'De ander weet het wel'], ['bke', '⭕', 'Boter, kaas en eieren', 'Ook met een gemene variant'], ['muziek', '🎵', 'Muziekquiz', 'Spotify op de JBL Bar'], ['film', '🎬', 'Filmquiz', 'Over jullie eigen films'], ['kent', '💞', 'Wie kent wie', 'Raad wat de ander kiest'], ['zee', '🚢', 'Zeeslag', 'Zink de vloot'], ['woord', '🔤', 'Woordduel', 'Vijf letters, zes keer'], ['yahtzee', '🎲', 'Yahtzee', 'Drie keer gooien'], ['schets', '✏️', 'Teken en raad', 'Kunst, of zoiets'], ['dertig', '⏱️', '30 seconden', 'Ook met visite'], ['galg', '🐈', 'Galgje', 'Met een kat'], ['moord', '🔎', 'Moordspel', 'Met z’n allen'], ['rad', '🎡', 'Rad van fortuin', 'Laat het lot kiezen']].map(([id, emoji, naam, detail]) => ({ id, emoji, naam, detail }))
/// De spellen waar deze persoon nu iets moet doen. HomeHub zet er een stipje bij.
/// Loopt er nog een potje? Dan onthoudt de site wie het stopt, zodat de ander dat ziet.
function bezigSpel(actie) {
  const k = { woordduel: 'woord', spel: 'spel' }[actie] || actie
  if (!['yahtzee', 'schets', 'dertig', 'galg', 'kent', 'zee', 'woord', 'quiz', 'golf', 'bke', 'keer', 'pesten', 'wieben', 'spel', ...Object.keys(SPEL)].includes(k)) return null
  const s = stand[k]; return s && !s.uit && !['einde', 'uitslag_'].includes(s.fase) ? { k, s, id: k === 'quiz' ? s.soort : k === 'spel' ? 'moord' : k } : null
}
function aanzet(w) {
  const y = stand.yahtzee, s = schetsVoor(w), g = galgVoor(w), t = stand.dertig, k = kent.voor(stand.kent, w), z = stand.zee, o = woordduel.voor(stand.woord, w), q = quiz.voor(stand.quiz, w, nu())
  const quizt = soort => q?.soort === soort && ((q.fase === 'vraag' && q.mijn === null) || q.fase === 'uitslag')
  return Object.entries({
    yahtzee: y && !y.uit && y.beurt === w, schets: s && (s.fase === 'woord' ? s.tekenaar === w : s.fase === 'bezig'), dertig: t && (t.fase === 'tel' && t.duo ? t.uitlegger !== w : ['klaar', 'bezig', 'tel'].includes(t.fase) && t.uitlegger === w), galg: g && !g.uit && g.van && g.van !== w,
    kent: k && (k.fase === 'uitslag' || (k.fase === 'kies' && k.mijn === null)), zee: z && !z.uit && (z.beurt === w || (z.fase === 'zetten' && !z.klaar[w])), woord: o && (o.uit ? !o.verder : !o.klaar), film: quizt('film'), muziek: quizt('muziek'),
    golf: stand.golf && (stand.golf.fase === 'hint' ? stand.golf.gever === w : stand.golf.fase === 'draai' ? stand.golf.gever !== w : stand.golf.fase === 'uitslag'), bke: stand.bke?.beurt === w, keer: stand.keer && !stand.keer.uit && keer.aan(stand.keer) === w, pesten: stand.pesten?.beurt === w, wieben: stand.wieben && (stand.wieben.fase === 'gok' ? stand.wieben.beurt !== w : stand.wieben.beurt === w),
    ...Object.fromEntries(Object.entries(SPEL).map(([id, x]) => [id, stand[id] && !stand[id].uit && x.beurt(stand[id], w)])),
  }).filter(([, v]) => v).map(([n]) => n)
}
function alles(w) {
  const vandaag = dag(), swipes = stand.swipes
  return {
    titel: inst.titel, wie: w, versie: VERSIE, huis: huis?.muziek && geheimLied() ? { ...huis, muziek: { ...huis.muziek, titel: 'Muziekquiz', artiest: 'Luister goed' } } : huis, picnic: w === 'tablet' ? null : picnic, namen: inst.namen, vandaag, klusjes: klusjes(vandaag), gedaan: stand.gedaan.slice(-30).reverse(), wedstrijd: wedstrijd(),
    films: w === 'tablet' ? [] : volgende(w), matches: stand.matches.map(m => ({ ...m, film: films.find(f => f.id === m.id) || m.film })).slice(0, 40), geteld: Object.values(swipes).filter(s => s[w] !== undefined).length,
    uitjes: stand.uitjes, aftellen: stand.aftellen.filter(a => a.op >= plus(vandaag, -1)).map(a => ({ ...a, nog: verschil(vandaag, a.op) })).sort((a, b) => a.op.localeCompare(b.op)),
    raden: stand.raden.map(radVan),
    gestopt: stand.gestopt || {}, gedraaid: stand.gedraaid, verslag: stand.daden.slice(-60).reverse(), briefjes: stand.briefjes, taken: (stand.taken || []).filter(t => !t.af || nu() - t.af < 864e5), spelcode: stand.spel?.code || null, pin: w === 'm' ? { ingesteld: !!inst.pin } : undefined, extra: w === 'tablet' ? undefined : !!inst.extra, deur: deurVoor(w), koelkast: w === 'tablet' ? null : stand.koelkast || null, galg: galgVoor(w), yahtzee: w === 'tablet' ? null : yahtzee.voor(stand.yahtzee, w), yahtzeestand: stand.yahtzeestand || {}, schets: w === 'tablet' ? null : schetsVoor(w), dertig: w === 'tablet' ? null : dertigVoor(w), reis: reis(w), ...(w === 'tablet' ? {} : { ...samenSpel(w), aanzet: aanzet(w), spellen: SPELLEN }), ...(w === 'm' ? { adres: inst.buitenadres || null, picnicbesteld: stand.picnicbesteld || null } : {}),
    voorraad: w === 'tablet' ? [] : [...stand.voorraad].sort((a, b) => (a.houdbaar || '9').localeCompare(b.houdbaar || '9') || a.naam.localeCompare(b.naam)), plekken: plekken(), eigenplekken: stand.plekken || [], onbekend: w === 'tablet' ? [] : stand.onbekend || [], verslagtekst: verslag(vandaag), koken: stand.koken, uitslagen: stand.uitslagen.slice(0, 10),
  }
}

// MARK: Reis

/// De echte afstand telt: driekwart meter per stap, van thuis naar Tokio. Met een tussenstop per grote stad.
const ROUTE = [['Thuis', 0], ['Berlijn', 590], ['Warschau', 1110], ['Kiev', 1800], ['Volgograd', 2850], ['Almaty', 5450], ['Ürümqi', 6300], ['Lanzhou', 7950], ['Beijing', 9150], ['Seoul', 10100], ['Fukuoka', 10650], ['Hiroshima', 10860], ['Osaka', 11140], ['Kyoto', 11180], ['Nagoya', 11290], ['Fuji', 11430], ['Tokio', 11530]]
function reis(w) {
  const per = ['m', 'a'].map(p => Object.values(stand.stappen[p] || {}).reduce((n, v) => n + v, 0)), km = (per[0] + per[1]) * 0.00075
  const i = ROUTE.findLastIndex(r => r[1] <= km), v = ROUTE[i + 1]
  return { km: Math.round(km * 10) / 10, totaal: ROUTE.at(-1)[1], laatst: ROUTE[i][0], volgende: v ? { naam: v[0], km: Math.round(v[1] - km) } : null, route: ROUTE.map(r => ({ naam: r[0], km: r[1] })), vandaag: { m: stand.stappen.m?.[dag()] || 0, a: stand.stappen.a?.[dag()] || 0 } }
}

// MARK: Verzoeken

const tekst = (v, n = 200) => typeof v === 'string' ? v.replace(/[\u0000-\u0008\u000b-\u001f]/g, '').trim().slice(0, n) : ''
const link = v => { const t = tekst(v, 600); return /^https?:\/\//i.test(t) ? t : '' }
const isDag = v => typeof v === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(v) && !Number.isNaN(Date.parse(v))
/// Precies één emoji, anders niets.
const emoji = v => { const e = [...new Intl.Segmenter('nl').segment(tekst(v, 40))][0]?.segment || ''; return /\p{Extended_Pictographic}|\p{Regional_Indicator}{2}|\u20e3/u.test(e) ? e : '' }
const acties = {
  klaar: (b, w) => klaar(tekst(b.klus, 40), ['m', 'a'].includes(b.wie) ? b.wie : w === 'tablet' ? 'm' : w),
  ongedaan: b => { stand.gedaan = stand.gedaan.filter(g => g.id !== b.id) },
  morgen: b => { stand.uitstel[tekst(b.klus, 40)] = plus(dag(), 1) },
  klus: b => {
    const soort = ['dagen', 'weekend', 'vrij', 'elke'].includes(b.soort) ? b.soort : 'elke', nieuw = { id: tekst(b.id, 40) || id(), naam: tekst(b.naam, 60), icoon: tekst(b.icoon, 8) || '🧹', soort, dagen: (Array.isArray(b.dagen) ? b.dagen : []).map(Number).filter(d => d >= 1 && d <= 7), elke: Math.min(Math.max(Number(b.elke) || 7, 1), 365), uur: Math.min(Math.max(Number(b.uur) || 10, 7), 22), punten: Math.min(Math.max(Number(b.punten) || 1, 1), 10) }
    if (!nieuw.naam || (soort === 'dagen' && !nieuw.dagen.length)) return false
    const i = stand.klusjes.findIndex(k => k.id === nieuw.id); if (i < 0) stand.klusjes.push(nieuw); else stand.klusjes[i] = nieuw
  },
  klusweg: b => { stand.klusjes = stand.klusjes.filter(k => k.id !== b.id) },
  swipe: (b, w) => {
    const f = films.find(f => f.id === b.film)
    if (!f || !['m', 'a'].includes(w)) return false
    const s = stand.swipes[f.id] ??= {}; s[w] = b.leuk ? 1 : 0
    if (s.m === 1 && s.a === 1 && !stand.matches.some(m => m.id === f.id)) { stand.matches.unshift({ id: f.id, op: nu(), film: f }); return { match: f } }
  },
  terugswipe: (b, w) => { const s = stand.swipes[b.film]; if (s) delete s[w]; stand.matches = stand.matches.filter(m => m.id !== b.film) },
  gezien: b => { stand.matches = stand.matches.filter(m => m.id !== b.film) },
  uitje: (b, w) => {
    const u = { id: tekst(b.id, 40) || id(), emoji: emoji(b.emoji), naam: tekst(b.naam, 80), link: link(b.link), adres: tekst(b.adres, 200), notitie: tekst(b.notitie, 500), soort: tekst(b.soort, 30) || 'Uitje', binnen: typeof b.binnen === 'boolean' ? b.binnen : undefined, geweest: isDag(b.geweest) ? b.geweest : null, door: w, op: nu(), cijfers: {}, plek: b.plek && Number.isFinite(b.plek.lat) && Number.isFinite(b.plek.lon) ? { lat: b.plek.lat, lon: b.plek.lon } : null }
    if (!u.naam) return false
    const i = stand.uitjes.findIndex(x => x.id === u.id); if (i < 0) stand.uitjes.unshift(u); else stand.uitjes[i] = { ...stand.uitjes[i], ...u, door: stand.uitjes[i].door, op: stand.uitjes[i].op, cijfers: stand.uitjes[i].cijfers, plek: u.plek || stand.uitjes[i].plek }
  },
  cijfer: (b, w) => { const u = stand.uitjes.find(u => u.id === b.id); if (!u) return false; u.cijfers ||= {}
    // Cijfer weg: is er geen cijfer meer over, dan staat het uitje weer op de lijst van nog te doen.
    if (b.cijfer === null) { delete u.cijfers[w]; if (!Object.keys(u.cijfers).length) u.geweest = null; return }
    u.cijfers[w] = Math.min(Math.max(Number(b.cijfer) || 1, 1), 10); u.geweest ||= dag() },
  nietgeweest: b => { const u = stand.uitjes.find(u => u.id === b.id); if (!u) return false; u.geweest = null; u.cijfers = {} },
  uitjeweg: b => { stand.uitjes = stand.uitjes.filter(u => u.id !== b.id) },
  aftellen: b => { if (!tekst(b.titel) || !isDag(b.op)) return false; const a = { id: tekst(b.id, 40) || id(), titel: tekst(b.titel, 60), icoon: tekst(b.icoon, 8) || '🎉', op: b.op }, i = stand.aftellen.findIndex(x => x.id === a.id); if (i < 0) stand.aftellen.push(a); else stand.aftellen[i] = a },
  aftelweg: b => { stand.aftellen = stand.aftellen.filter(a => a.id !== b.id) },
  radoptie: (b, w) => w === 'tablet' ? false : radOptie(b), radterug: b => { const r = stand.raden.find(r => r.id === b.id); if (!r) return false; r.zonder = [] },
  kent: (b, w) => kentActie(b, w), zee: (b, w) => zeeActie(b, w), woordduel: (b, w) => woordActie(b, w), quiz: (b, w) => quizActie(b, w),
  muzieklijst: (b, w) => w === 'tablet' ? false : muzieklijst(b), muzieklijstweg: b => { stand.muzieklijsten = (stand.muzieklijsten || []).filter(l => l.id !== b.id) },
  golf: (b, w) => golfActie(b, w), bke: (b, w) => bkeActie(b, w), keer: (b, w) => keerActie(b, w), pesten: (b, w) => pestenActie(b, w), wieben: (b, w) => wiebenActie(b, w), ...Object.fromEntries(Object.keys(SPEL).map(id => [id, nieuwActie(id)])), bon: (b, w) => bonActie(b, w),
  kat: (b, w) => katActie(b, w), dierenarts: (b, w) => arts(b, w),
  rad: b => { const r = { id: tekst(b.id, 40) || id(), naam: tekst(b.naam, 60), opties: (Array.isArray(b.opties) ? b.opties : []).map(o => tekst(o, 60)).filter(Boolean).slice(0, 24) }; if (!r.naam || r.opties.length < 2) return false; const i = stand.raden.findIndex(x => x.id === r.id); if (i < 0) stand.raden.push(r); else stand.raden[i] = { ...stand.raden[i], ...r, extra: [], zonder: [] } },
  radweg: b => { stand.raden = stand.raden.filter(r => r.id !== b.id) },
  draai: (b, w) => { const r = alles(w).raden.find(r => r.id === b.id); if (!r?.opties.length) return false; const i = crypto.randomInt(r.opties.length); stand.gedraaid[r.id] = { uit: r.opties[i], op: nu(), wie: w }; return { index: i, uit: r.opties[i] } },
  stappen: (b, w) => {
    const p = w === 'tablet' ? null : w; if (!p) return false
    const lijst = b.dagen && typeof b.dagen === 'object' ? b.dagen : { [dag()]: b.aantal }
    for (const [d, n] of Object.entries(lijst).slice(0, 40)) { const v = Math.round(Number(String(n).replace(/[^\d]/g, ''))); if (isDag(d) && d <= plus(dag(), 1) && v >= 0 && v < 200000) (stand.stappen[p] ??= {})[d] = Math.max(v, stand.stappen[p][d] || 0) }
  },
  rooster: (b, w) => { if (w !== 'm') return false; for (const k of ['vrij', 'bezet']) if (Array.isArray(b[k])) stand[k] = b[k].filter(isDag).slice(0, 70) },
  maaltijden: (b, w) => { if (w !== 'm' || !Array.isArray(b.lijst)) return false; stand.maaltijden = b.lijst.map(o => tekst(o, 60)).filter(Boolean).slice(0, 60) },
  voorraadbij: b => {
    const naam = tekst(b.naam, 80), code = /^\d{6,14}$/.test(b.code || '') ? kern(b.code) : ''; if (!naam) return false
    if (code) { stand.producten[code] = { naam, merk: tekst(b.merk, 30), dagen: isDag(b.houdbaar) ? Math.max(verschil(dag(), b.houdbaar), 0) : stand.producten[code]?.dagen } }
    const houdbaar = isDag(b.houdbaar) ? b.houdbaar : null, aantal = Math.min(Math.max(Math.round(Number(b.aantal)) || 1, 1), 99)
    // Een onbekende code krijgt een naam. Lag hij op meer plekken, dan gaan die ook mee.
    if (code) { const rest = (stand.onbekend || []).filter(x => x.code === code && x.id !== b.onbekend); stand.onbekend = (stand.onbekend || []).filter(x => x.code !== code); for (const x of rest) erin({ naam, code, merk: tekst(b.merk, 30), aantal: x.aantal, plek: x.plek }) }
    const i = b.id ? stand.voorraad.findIndex(x => x.id === b.id) : -1
    if (i < 0) erin({ naam, code, merk: tekst(b.merk, 30), aantal, houdbaar, plek: b.plek }); else stand.voorraad[i] = { ...stand.voorraad[i], naam, code, merk: tekst(b.merk, 30), aantal, houdbaar, plek: opPlek(b.plek) }
  },
  plekbij: b => { const n = tekst(b.naam, 24)?.replace(/^./, c => c.toUpperCase()); if (!n || plekken().length >= 15) return false; if (!plekken().some(p => p.toLowerCase() === n.toLowerCase())) (stand.plekken ||= []).push(n) },
  /// Wat er nog lag, verhuist naar de keukenkast.
  plekweg: b => { if (!(stand.plekken || []).includes(b.naam)) return false; stand.plekken = stand.plekken.filter(p => p !== b.naam); for (const x of [...stand.voorraad, ...(stand.onbekend || [])]) if (x.plek === b.naam) x.plek = 'Keukenkast' },
  onbekendweg: b => { const l = stand.onbekend || [], x = l.find(x => x.id === b.id); if (!x) return false; if (b.een && x.aantal > 1) x.aantal--; else stand.onbekend = l.filter(y => y !== x) },
  voorraadaf: b => { const v = stand.voorraad.find(v => v.id === b.id); if (!v) return false; v.aantal -= b.alles ? v.aantal : 1; if (v.aantal <= 0) stand.voorraad = stand.voorraad.filter(x => x !== v) },
  steam: (b, w) => { if (w !== 'm' || !Array.isArray(b.wens)) return false; stand.steam.wens = b.wens.slice(0, 200).filter(x => Number.isInteger(x?.id) && x.id > 0).map(x => ({ id: x.id, naam: tekst(x.naam, 80) })) },
  koken: b => { const l = v => Array.isArray(v) ? v.slice(0, 60).map(x => tekst(x, 1200)).filter(Boolean) : []; const k = { naam: tekst(b.naam, 120), stappen: l(b.stappen), nodig: l(b.nodig), stap: 0, op: nu() }; if (!k.naam || !k.stappen.length) return false; stand.koken = k },
  kookstap: b => { if (!stand.koken) return false; stand.koken.stap = Math.min(Math.max(Math.round(Number(b.stap)) || 0, 0), stand.koken.stappen.length - 1); stand.koken.op = nu() },
  kookklaar: () => { stand.koken = null },
  deurtelefoon: (b, w) => deurTelefoon(b, w), galg: (b, w) => galgActie(b, w), yahtzee: (b, w) => yahtzeeActie(b, w), schets: (b, w) => schetsActie(b, w), dertig: (b, w) => dertigActie(b, w), koelkastweg: () => { stand.koelkast = null },
  koelkastuit: (b, w) => { if (w !== 'm') return false; const r = koelLees(b); if (!r.zie.length && !r.gerechten.length) return false; stand.koelkast = { ...r, op: nu(), van: w } },
  picnicklaar: (b, w) => { if (w !== 'm') return false; stand.picnicbesteld = null },
  bedien: (b, w) => bedien(b, w), picnic: (b, w) => w === 'tablet' ? false : b.kijk ? void vraagPicnic() : naarPicnic(b, w),
  taak: (b, w) => {
    const t = tekst(b.tekst, 200); if (!t) return 'Schrijf op wat er moet gebeuren.'
    const l = (stand.taken ||= []), nieuw = { tekst: t, voor: ['m', 'a'].includes(b.voor) ? b.voor : '', op: isDag(b.op) ? b.op : '' }, oud = l.find(x => x.id === b.id)
    if (oud) Object.assign(oud, nieuw); else if (l.filter(x => !x.af).length >= 200) return 'Tweehonderd taken is wel genoeg. Doe er eerst een paar.'; else { l.push({ id: id(), ...nieuw, van: w, sinds: nu(), af: 0 }); if (nieuw.voor !== 'a') seintje(w, nieuw.voor === 'm' ? `${naam(w)} heeft iets voor je` : `${naam(w)} zette iets op jullie lijstje`, t) }
  },
  taakaf: (b, w) => { const t = (stand.taken || []).find(x => x.id === b.id); if (!t) return false; t.af = b.af === false ? 0 : nu(); t.door = w; stand.taken = stand.taken.filter(x => !x.af || nu() - x.af < 30 * 864e5) },
  taakweg: b => { stand.taken = (stand.taken || []).filter(x => x.id !== b.id) },
  briefje: (b, w) => { const t = tekst(b.tekst, 300); if (!t) return false; seintje(w, `Briefje van ${naam(w)}`, t); stand.briefjes.unshift({ id: id(), tekst: t, wie: w, op: nu() }); stand.briefjes = stand.briefjes.slice(0, 20) },
  briefjeweg: b => { stand.briefjes = stand.briefjes.filter(x => x.id !== b.id) },
  spel: (b, w) => { if (w === 'tablet') return false; spelActie(b, w) },
  pin: (b, w) => { if (w !== 'm' || !/^\d{8,12}$/.test(b.pin || '')) return 'De pincode moet minstens 8 cijfers hebben, want de site is straks ook van buiten te bereiken.'; inst.pin = tekenaar('pin:' + b.pin); inst.pinversie = (inst.pinversie || 1) + 1; fs.writeFileSync(path.join(MAP, 'instellingen.json'), JSON.stringify(inst, null, 1), { mode: 0o600 }) },
}

const soorten = { '.html': 'text/html; charset=utf-8', '.js': 'text/javascript; charset=utf-8', '.mjs': 'text/javascript; charset=utf-8', '.json': 'application/json; charset=utf-8', '.css': 'text/css; charset=utf-8', '.png': 'image/png', '.webmanifest': 'application/manifest+json', '.svg': 'image/svg+xml', '.wasm': 'application/wasm', '.txt': 'text/plain; charset=utf-8' }
const stuur = (res, code, body, type = 'application/json') => { res.writeHead(code, { 'Content-Type': type, 'Cache-Control': 'no-store', 'X-Content-Type-Options': 'nosniff', 'Referrer-Policy': 'no-referrer' }); res.end(type === 'application/json' ? JSON.stringify(body) : body) }
async function lees(req) { let n = 0; const d = []; for await (const c of req) { n += c.length; if (n > 200000) throw new Error('te groot'); d.push(c) } const t = Buffer.concat(d).toString(); return t ? JSON.parse(t) : {} }

const BINNEN = ['/open', '/api/link', '/api/kopie', '/api/dagboek', '/api/koppel']
/// Na een paar foute pogingen even op slot, steeds langer. Van buiten geldt er ook een grens voor iedereen samen.
function opSlot(sleutel, buiten) { return (fouten.get(sleutel)?.tot || 0) > nu() || (buiten && (fouten.get('allen')?.tot || 0) > nu()) }
function fout(sleutel, grens, buiten) {
  const f = fouten.get(sleutel) || { n: 0, tot: 0, keer: 0 }
  f.n++; if (f.n >= grens) { f.n = 0; f.keer = (f.keer || 0) + 1; f.tot = nu() + Math.min(15 * 2 ** (f.keer - 1), 24 * 60) * 60e3 }
  fouten.set(sleutel, f)
  if (buiten) { const a = fouten.get('allen') || { n: 0, tot: 0, sinds: nu() }; if (nu() - a.sinds > 36e5) { a.n = 0; a.sinds = nu() } if (++a.n >= 30) { a.n = 0; a.tot = nu() + 36e5; console.log('Inloggen van buiten staat een uur op slot: te veel foute pogingen.') } fouten.set('allen', a) }
  if (fouten.size > 5000) for (const k of [...fouten.keys()].slice(0, 1000)) if (k !== 'allen') fouten.delete(k)
}
const afhandelen = buiten => async (req, res) => {
  try {
    const u = new URL(req.url, 'http://x'), p = u.pathname, w = wie(req, buiten), ip = (buiten && String(req.headers['cf-connecting-ip'] || '').slice(0, 45)) || req.socket.remoteAddress
    res.buiten = buiten
    // Van buiten altijd over de beveiligde verbinding.
    if (buiten && (req.headers['x-forwarded-proto'] === 'http' || /"scheme":"http"/.test(req.headers['cf-visitor'] || '')) && /^[a-z0-9.-]+$/i.test(req.headers.host || '')) { res.writeHead(301, { Location: `https://${req.headers.host}${p.replace(/^\/+/, '/')}` }); return res.end() }
    if (buiten) { res.setHeader('Strict-Transport-Security', 'max-age=31536000'); res.setHeader('X-Robots-Tag', 'noindex, nofollow'); if (BINNEN.includes(p)) return stuur(res, 404, { fout: 'Onbekend.' }) }
    // Achtergrondmuziek voor het moordspel. Eén stukje dat naadloos doorloopt, als één lang bestand voor de JBL Bar.
    const lied = !buiten && p.match(/^\/geluid\/([a-z]{3,12}(?:-[a-z]{3,12})?)\.mp3$/)?.[1]
    if (lied) {
      const f = path.join(HIER, 'geluid', lied + '.mp3'); if (!fs.existsSync(f)) return stuur(res, 404, { fout: 'Onbekend.' })
      const kop = lied.includes('-') ? fs.readFileSync(f) : Buffer.alloc(0), stuk = lied.includes('-') ? fs.readFileSync(path.join(HIER, 'geluid', lied.split('-')[0] + '.mp3')) : fs.readFileSync(f), heel = kop.length + stuk.length * 60, m = /^bytes=(\d+)-(\d*)$/.exec(req.headers.range || ''), van = m ? Number(m[1]) : 0, tot = m?.[2] ? Math.min(Number(m[2]), heel - 1) : heel - 1
      if (van > tot) { res.writeHead(416, { 'Content-Range': `bytes */${heel}` }); return res.end() }
      res.writeHead(m ? 206 : 200, { 'Content-Type': 'audio/mpeg', 'Content-Length': tot - van + 1, 'Accept-Ranges': 'bytes', 'Cache-Control': 'no-store', ...(m ? { 'Content-Range': `bytes ${van}-${tot}/${heel}` } : {}) })
      if (req.method === 'HEAD') return res.end()
      let i = van; const door = () => { while (i <= tot) { const bron = i < kop.length ? kop : stuk, a = i < kop.length ? i : (i - kop.length) % stuk.length, b = bron.subarray(a, Math.min(a + 65536, bron.length, a + tot - i + 1)); i += b.length; if (!res.write(b)) return res.once('drain', door) } res.end() }
      return door()
    }
    if (p === '/api/ingang') return stuur(res, 200, { extra: !!inst.extra })
    if (!buiten && p.startsWith('/koelkast/')) { const f = koelfoto && nu() - koelfoto.op < 5 * 60e3 && gelijk(p, `/koelkast/${koelfoto.code}.jpg`) ? koelfoto.beeld : null; if (!f) return stuur(res, 404, {}); res.writeHead(200, { 'Content-Type': 'image/jpeg', 'Cache-Control': 'no-store', 'Content-Length': f.length }); return res.end(f) }
    if (p === '/gezond') return stuur(res, 200, { ok: true })
    // Een andere website mag hier niets versturen.
    if (req.method === 'POST' && req.headers.origin && new URL(req.headers.origin).host !== req.headers.host) return stuur(res, 403, { fout: 'Niet toegestaan' })

    if (p === '/api/inloggen' && req.method === 'POST') {
      if (opSlot(ip, buiten)) return stuur(res, 429, { fout: 'Te vaak geprobeerd. Wacht een kwartier.' })
      const b = await lees(req)
      const pinGoed = inst.pin && gelijk(inst.pin, tekenaar('pin:' + b.pin)), extraGoed = !inst.extra || klopt(b.extra, inst.extra)
      if (pinGoed && extraGoed) { fouten.delete(ip); binnenlaten(res); return stuur(res, 200, { ok: true }) }
      fout(ip, 6, buiten)
      return stuur(res, 401, { fout: !inst.pin ? 'Er is nog geen pincode ingesteld in HomeHub.' : inst.extra ? 'De pincode of het wachtwoord klopt niet.' : 'Deze pincode klopt niet.', extra: !!inst.extra })
    }
    // Vanuit HomeHub en op de tablet: een link die maar kort werkt.
    if (p === '/open') {
      const [rol, tot, t] = (u.searchParams.get('k') || '').split('.')
      if (['m', 'tablet'].includes(rol) && gelijk(t || '', tekenaar(`open.${rol}.${tot}`)) && (tot === '0' || Number(tot) > nu())) { const v = `${rol}.${versieVan(rol)}`; zetKoek(res, 'samen', `${v}.${tekenaar(v)}`, 400); res.writeHead(302, { Location: rol === 'tablet' ? `/?tablet=1&s=${v}.${tekenaar(v)}` : /^[a-z]+$/.test(u.searchParams.get('plek') || '') ? '/?plek=' + u.searchParams.get('plek') + (/^[a-z]+$/.test(u.searchParams.get('spel') || '') ? '&spel=' + u.searchParams.get('spel') : '') : '/' }); return res.end() }
      return stuur(res, 403, 'Deze link werkt niet meer.', 'text/plain; charset=utf-8')
    }
    if (p === '/api/link' && w === 'm') { const rol = u.searchParams.get('rol') === 'tablet' ? 'tablet' : 'm', tot = rol === 'tablet' ? 0 : nu() + 120e3; return stuur(res, 200, { pad: `/open?k=${rol}.${tot}.${tekenaar(`open.${rol}.${tot}`)}` }) }

    // Het moordspel: gasten doen mee met alleen de code.
    if (p.startsWith('/api/spel')) {
      const s = stand.spel, sp = koek(req, 'speler')
      const [pid, pt] = (sp || '').split('.'), speler = pid && gelijk(pt || '', tekenaar('speler:' + pid)) ? pid : null
      const hoortErbij = s && (w === 'm' || w === 'a' || s.spelers.some(x => x.id === speler))
      if (p === '/api/spel/meedoen' && req.method === 'POST') {
        const b = await lees(req)
        if (opSlot('s' + ip, buiten)) return stuur(res, 429, { fout: 'Te vaak geprobeerd. Wacht even.' })
        if (!s || (!w && String(b.code) !== s.code)) { fout('s' + ip, 10, buiten); return stuur(res, 404, { fout: s ? 'Deze code klopt niet.' : 'Er is nu geen spel.' }) }
        if (s.fase !== 'lobby' || s.spelers.length >= 8) return stuur(res, 409, { fout: s.fase !== 'lobby' ? 'Het spel is al begonnen.' : 'Het spel is vol.' })
        const n = tekst(b.naam, 20); if (!n) return stuur(res, 400, { fout: 'Vul je naam in.' })
        const nieuw = id(); s.spelers.push({ id: nieuw, naam: n, kaarten: [], gehoord: [], opdracht: '', gelukt: false, vermoeden: null }); zetKoek(res, 'speler', `${nieuw}.${tekenaar('speler:' + nieuw)}`, 1); bewaar(); return stuur(res, 200, spelVoor(nieuw, !!w))
      }
      if (/^\/api\/spel\/(stem|hoor|vermoeden|opdracht)$/.test(p) && req.method === 'POST') return spelKeuze(p.split('/')[3], await lees(req), speler) ? stuur(res, 200, spelVoor(speler, w === 'm' || w === 'a')) : stuur(res, 400, { fout: 'Dat kan nu niet.' })
      if (p === '/api/spel') return stuur(res, 200, hoortErbij ? spelVoor(speler, w === 'm' || w === 'a') : { geen: true, bezig: !!s, zaken: w ? zaken.map(z => ({ id: z.id, titel: z.titel, gespeeld: stand.uitslagen.some(u => u.zaak === z.id) })) : undefined, ranglijst: w ? ranglijst() : undefined })
    }

    if (p.startsWith('/api/')) {
      if (!w) return stuur(res, 401, { fout: 'Log eerst in.' })
      if (p.startsWith('/api/deur/')) return w === 'm' || w === 'a' ? await deur(req, res, p, w, ip, buiten) : stuur(res, 404, { fout: 'Onbekend.' })
      if (p === '/api/extra' && req.method === 'POST') return await extraWachtwoord(req, res, w, ip, buiten)
      if (p === '/api/schets') return w === 'tablet' ? stuur(res, 404, { fout: 'Onbekend.' }) : req.method === 'POST' ? stuur(res, schetsLijn(await lees(req), w) ? 200 : 400, {}) : stuur(res, 200, { nr: stand.schets?.nr || 0, lijnen: schetsblad.nr === stand.schets?.nr ? schetsblad.lijnen : [] })
      if (p === '/api/golf' && req.method === 'POST') return stuur(res, golfWijzer(await lees(req), w) ? 200 : 400, {})
      if (p === '/api/kat/foto' || p === '/api/kat/polis') return w === 'tablet' ? stuur(res, 404, { fout: 'Onbekend.' }) : await katPad(req, res, p, u, w)
      if (p === '/api/koelkast' && req.method === 'POST') return w === 'tablet' ? stuur(res, 404, { fout: 'Onbekend.' }) : await koelkast(req, res, w)
      if ((p === '/api/label/voorbeeld' || p === '/api/label/print') && req.method === 'POST') return await label(req, res, p, u, w)
      if (['/api/recepten', '/api/recept', '/api/recept/foto', '/api/recept/nieuwefoto', '/api/recept/bewaar', '/api/recept/soort', '/api/koppel'].includes(p)) return w === 'tablet' ? stuur(res, 404, { fout: 'Onbekend.' }) : await recepten(req, res, p, u, w, buiten)
      if (p === '/api/alles') { if (u.searchParams.has('vers') || !huis) vraagHuis(); await laadFilms(); if (stand.quiz?.soort !== 'muziek' && !quizfilmlijst.length && inst.jellyfin) laadQuizfilms(); return stuur(res, 200, alles(w)) }
      if (p === '/api/live') { res.writeHead(200, { 'Content-Type': 'text/event-stream', 'Cache-Control': 'no-store', Connection: 'keep-alive' }); res.write('retry: 4000\n\n'); luisteraars.add(res); const slag = setInterval(() => res.write(': \n\n'), 25000); req.on('close', () => { luisteraars.delete(res); clearInterval(slag) }); return }
      if (p === '/api/scan' && req.method === 'POST') { if (w === 'tablet') return stuur(res, 404, { fout: 'Onbekend.' }); if (!mag('scan' + w, 600, 36e5)) return stuur(res, 429, { fout: 'Dat waren er heel veel. Wacht even.' }); const r = await scan(await lees(req)); return r ? stuur(res, 200, r) : stuur(res, 400, { fout: 'Dit is geen streepjescode van een product.' }) }
      if (p === '/api/product') { const c = u.searchParams.get('code') || ''; return /^\d{6,14}$/.test(c) ? stuur(res, 200, await product(c)) : stuur(res, 400, { fout: 'Dit is geen streepjescode van een product.' }) }
      if (p === '/api/kopie' && req.method === 'POST') {
        // De versleutelde reservekopie van de app als hij te groot is voor de berichtendienst. Hier is hij niet te lezen.
        if (!gelijk(req.headers.authorization || '', 'Bearer ' + inst.appsleutel)) return stuur(res, 404, { fout: 'Onbekend.' })
        const nr = Number(u.searchParams.get('id')), stukken = []; let n = 0
        if (!(nr > 1.6e9 && nr < nu() / 1000 + 86400)) return stuur(res, 400, { fout: 'Onbekend tijdstip.' })
        for await (const c of req) { n += c.length; if (n > 4e6) { req.destroy(); return } stukken.push(c) }
        const f = path.join(MAP, 'app-kopie.json'); fs.writeFileSync(f + '.nieuw', JSON.stringify({ id: nr, d: Buffer.concat(stukken).toString('base64') }), { mode: 0o600 }); fs.renameSync(f + '.nieuw', f)
        return stuur(res, 200, { ok: true })
      }
      if (p === '/api/dagboek') {
        // Alleen met de sleutel van de app, niet met een browserkoekje.
        if (!gelijk(req.headers.authorization || '', 'Bearer ' + inst.appsleutel)) return stuur(res, 404, { fout: 'Onbekend.' })
        if (req.method === 'POST') { const b = await lees(req); if (b.wis === 'alles') { boek = []; boekSchrijf() } else if (b.wis && Number(b.wis.van)) { boek = boek.filter(x => x.op < Number(b.wis.van) || x.op >= Number(b.wis.tot)); boekSchrijf() } else if (Array.isArray(b.punten)) boekBij(b.punten); return stuur(res, 200, { ok: true, aantal: boek.length }) }
        const van = Number(u.searchParams.get('van')) || 0, tot = Number(u.searchParams.get('tot')) || 9e15
        return stuur(res, 200, { punten: boek.filter(x => x.op >= van && x.op < tot), aantal: boek.length, eerste: boek[0]?.op || null })
      }
      if (p === '/api/verras') return stuur(res, 200, verras(dag(), await laadWeer(), stand))
      if (p === '/api/poster') {
        // Bij de filmquiz vraagt de site om 'de poster van deze vraag', zodat de naam niet te zien is.
        const q = u.searchParams.has('quiz') && stand.quiz?.vraag?.beeld, f = q ? [...quizfilmlijst.map(x => ({ ...x, thuis: true })), ...films].find(f => f.id === q) : [...films, ...stand.matches.map(m => m.film), ...quizfilmlijst.map(x => ({ ...x, thuis: true }))].find(f => f.id === u.searchParams.get('id'))
        if (!f) return stuur(res, 404, {})
        const r = f.thuis ? await jelly(`/Items/${f.id.slice(1)}/Images/Primary?maxWidth=600&quality=85`) : await fetch(`https://image.tmdb.org/t/p/w500${f.poster}`, { signal: AbortSignal.timeout(12000) })
        if (!r.ok) return stuur(res, 404, {})
        res.writeHead(200, { 'Content-Type': r.headers.get('content-type') || 'image/jpeg', 'Cache-Control': q ? 'no-store' : 'private, max-age=604800' }); return res.end(Buffer.from(await r.arrayBuffer()))
      }
      if (p === '/api/doe' && req.method === 'POST') {
        const b = await lees(req), a = Object.hasOwn(acties, b.actie) ? acties[b.actie] : null
        if (!a) return stuur(res, 404, { fout: 'Onbekend.' })
        if (['memory', 'hoger'].includes(b.actie) && b.wat === 'nieuw') await laadMemory()
        const bezig = bezigSpel(b.actie)
        const uit = a(b, w)
        if (typeof uit === 'string') return stuur(res, 400, { fout: uit })
        if (uit === false) return stuur(res, 400, { fout: 'Dat lukt zo niet. Kijk na of alles is ingevuld.' })
        if (bezig && ['m', 'a'].includes(w) && ['stop', 'nieuw', 'weg'].includes(b.wat) && stand[bezig.k] !== bezig.s) (stand.gestopt ||= {})[bezig.id] = { w, op: nu(), nieuw: b.wat === 'nieuw' }
        bewaar(); return stuur(res, 200, { ok: true, ...(typeof uit === 'object' && uit ? uit : {}), alles: b.stil ? undefined : alles(w) })
      }
      return stuur(res, 404, { fout: 'Onbekend.' })
    }
    const bestand = path.join(HIER, 'web', p === '/' || p === '/spel' ? 'index.html' : path.basename(p))
    if (!fs.existsSync(bestand)) return stuur(res, 404, 'Niet gevonden', 'text/plain; charset=utf-8')
    let inhoud = fs.readFileSync(bestand)
    if (/html|webmanifest/.test(bestand)) inhoud = inhoud.toString().replaceAll('{{TITEL}}', inst.titel.replace(/[<>&"]/g, '')).replaceAll('{{KORT}}', (inst.kort || inst.titel).replace(/[<>&"]/g, ''))
    if (bestand.endsWith('.html')) res.setHeader('Content-Security-Policy', "default-src 'self'; img-src 'self' data: blob:; style-src 'self' 'unsafe-inline'; script-src 'self' 'wasm-unsafe-eval'; frame-ancestors " + (inst.tabletvan || "'self'"))
    stuur(res, 200, inhoud, soorten[path.extname(bestand)] || 'application/octet-stream')
  } catch (e) { console.log(req.method, req.url.split('?')[0], e.message); if (!res.headersSent) stuur(res, 500, { fout: 'Er ging iets mis.' }); else res.end() }
}
export const server = http.createServer(afhandelen(false)), buitenserver = http.createServer(afhandelen(true))

/// Home Assistant meldt via ntfy wat het deed, en welke knop je in een melding indrukte.
async function luister() {
  for (;;) {
    try {
      const r = await fetch(inst.ntfy + '/json')
      let rest = ''
      for await (const c of r.body.pipeThrough(new TextDecoderStream())) {
        rest += c; const regels = rest.split('\n'); rest = regels.pop()
        for (const l of regels) { try { const m = JSON.parse(l); if (m.event === 'message') bericht(m.message) } catch { /* geen bericht */ } }
      }
    } catch (e) { console.log('ntfy:', e.message) }
    await new Promise(k => setTimeout(k, 10000))
  }
}
export function bericht(t) {
  const [wat, ...rest] = String(t).split(' '), over = rest.join(' ')
  if (wat === 'huis') huisBij(over)
  else if (wat === 'picnic') picnicBij(over)
  else if (wat === 'deur') deurBij(over)
  else if (wat === 'lied') liedBij(over)
  else if (wat === 'vertaald') vertaaldBij(over)
  else if (wat === 'klaar') klaar(over.trim(), 'm')
  else if (wat === 'morgen' && stand.klusjes.some(k => k.id === over.trim())) { stand.uitstel[over.trim()] = plus(dag(), 1); bewaar() }
  else if (wat === 'daad' && over) { stand.daden.push({ op: nu(), tekst: tekst(over, 120) }); stand.daden = stand.daden.slice(-300); bewaar() }
}
export const toets = { stand: () => stand, zet: s => { stand = { ...leeg(), ...s } }, klusjes, week, inst }

if (!TEST) {
  // Nieuw bedachte medailles die jullie al verdiend hadden, krijg je meteen.
  if (stand.prijzen) { prijzen.uitreiken(stand.prijzen, {}, nu()); bewaar() }
  server.listen(POORT, () => console.log('Samen luistert op', POORT))
  // Alleen bereikbaar voor het verbindingsprogramma op de server zelf, zie samen-buiten.sh.
  buitenserver.listen(POORT + 1, () => console.log('Ingang van buiten luistert op', POORT + 1))
  setInterval(tik, 60e3); { let loopt = false; setInterval(async () => { if (loopt) return; loopt = true; try { await vertaalNieuw() } finally { loopt = false } }, 60e3) } laadFilms(); laadWeer()
  if (inst.ntfy) luister()
  setTimeout(vraagHuis, 3000); setTimeout(vraagPicnic, 6000)
  if (inst.jellyfin) setInterval(kijkJellyfin, 4000)
  for (const s of ['SIGTERM', 'SIGINT']) process.on(s, () => { clearTimeout(wacht); schrijf(); process.exit(0) })
}
