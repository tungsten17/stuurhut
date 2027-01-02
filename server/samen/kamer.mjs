// De ontsnappingskamer. Jullie zien allebei een ander stuk van elke puzzel. Praten dus.
import crypto from 'node:crypto'
import { plat } from './galgje.mjs'
const r = n => crypto.randomInt(n), kies = l => l[r(l.length)], schud = l => { const a = [...l]; for (let i = a.length - 1; i > 0; i--) { const j = r(i + 1); [a[i], a[j]] = [a[j], a[i]] } return a }
export const KAMERS = {
  museum: { n: 'Het gesloten museum', e: '🏛️', in: 'Jullie bleven te lang bij de koffiehoek. De deuren zijn dicht, het alarm gaat over een half uur aan en de bewaker heeft alleen een kat achtergelaten.', uit: 'De draaideur zwaait open. De kat blijft. Die woont hier blijkbaar.', plekken: ['De vitrine', 'De kluisdeur', 'Het schilderij dat scheef hangt', 'De garderobe', 'De Egyptische zaal', 'De nooduitgang'] },
  trein: { n: 'De nachttrein', e: '🚂', in: 'Jullie worden wakker in een trein zonder machinist. Over een half uur houdt het spoor op. De conducteur is een spinnende kat met een pet.', uit: 'De trein remt en staat stil op een perron. Spoor 2, natuurlijk.', plekken: ['De slaapwagon', 'De restauratiewagen', 'De postwagon', 'De koffer op het rek', 'De deur van de locomotief', 'De rem'] },
  kasteel: { n: 'Het kattenkasteel', e: '🏰', in: 'Een kasteel vol katten, en de ophaalbrug is omhoog. Om middernacht krijgen ze honger. Jullie hebben geen blikjes bij je.', uit: 'De brug zakt. Honderd katten kijken jullie na, licht teleurgesteld.', plekken: ['De torenkamer', 'De keuken', 'De bibliotheek', 'De troonzaal', 'De kelder', 'De ophaalbrug'] },
  duikboot: { n: 'De onderzeeër', e: '🌊', in: 'De onderzeeër ligt op de bodem en de lucht raakt op. Aan het periscoop hangt een briefje: niet aanzitten. Dat is vast al gebeurd.', uit: 'Jullie schieten naar boven. Zon, lucht en een verbaasde meeuw.', plekken: ['De machinekamer', 'De radiohut', 'De kombuis', 'Het torpedoluik', 'De stuurhut', 'De ballasttank'] },
}
export const DUUR = 30 * 60e3, STAPPEN = 6
const SYM = [...'☾★☂♞⚓♫❄✿☎✂⚑☯♣⌛✈☕'], WOORDEN = ['sleutel', 'kompas', 'lantaarn', 'schaduw', 'spiegel', 'ketting', 'brievenbus', 'kandelaar', 'geheim', 'zolder', 'masker', 'perkament', 'medaillon', 'horloge', 'koffer', 'vuurtoren', 'kattenluik', 'trapleuning'], ABC = 'abcdefghijklmnopqrstuvwxyz', KATTEN = ['Snor', 'Pluis', 'Moos', 'Ties', 'Vlek', 'Bolle']
const CIJFER = ['111101101101111', '010110010010111', '111001111100111', '111001111001111', '101101111001001', '111100111001111', '111100111101111', '111001010010010', '111101111101111', '111101111001111']
const perm = l => l.length < 2 ? [l] : l.flatMap((x, i) => perm([...l.slice(0, i), ...l.slice(i + 1)]).map(p => [x, ...p]))
/// Elke puzzel geeft twee helften, het antwoord en twee hulpregels.
export const PUZZELS = {
  symbolen() { const s = schud(SYM).slice(0, 9), c = s.map(() => String(r(10))), i = schud([...s.keys()]).slice(0, 4); return { t: 'Vier tekens op het slot', een: [{ k: 'groot', t: i.map(x => s[x]) }, { k: 'tekst', t: 'Het slot wil vier cijfers.' }], twee: [{ k: 'tekst', t: 'Een vergeeld briefje met tekens en cijfers.' }, { k: 'tabel', l: s.map((x, j) => [x, c[j]]) }], antw: i.map(x => c[x]).join(''), soort: 'cijfers', lang: 4, hulp: ['De een noemt de tekens, de ander zoekt ze op.', `Het eerste cijfer is ${c[i[0]]}.`] } },
  schuif() { const w = kies(WOORDEN), n = 2 + r(8), o = [...w].map(x => ABC[(ABC.indexOf(x) + n) % 26]).join(''); return { t: 'Geheimschrift op de muur', een: [{ k: 'groot', t: [...o.toUpperCase()] }, { k: 'tekst', t: 'Iemand heeft elke letter een paar plekken opgeschoven.' }], twee: [{ k: 'tekst', t: `Op de schijf staat: A werd ${ABC[n].toUpperCase()}.` }, { k: 'tabel', l: [...ABC].map((x, i) => [ABC[(i + n) % 26].toUpperCase(), x.toUpperCase()]), kop: ['Op de muur', 'Echt'] }], antw: w, soort: 'woord', lang: w.length, hulp: ['Lees de letters op de muur voor. De ander heeft de tabel.', `Het begint met ${w.slice(0, 2).toUpperCase()}.`] } },
  klokken() { const k = schud([['rode', '#d8332a'], ['blauwe', '#2f6fed'], ['groene', '#2c8a57'], ['gele', '#e0a100']]), u = k.map(() => 1 + r(12)), [a, b, c, e] = k.map((x, i) => i), som = u[a] * u[b] + u[c]; return { t: 'Vier klokken, allemaal stil', een: [{ k: 'klokken', l: k.map((x, i) => ({ kleur: x[1], naam: x[0], uur: u[i] })) }], twee: [{ k: 'tekst', t: `Gegraveerd in het hout: doe de ${k[a][0]} keer de ${k[b][0]}. Tel daar de ${k[c][0]} bij op. De ${k[e][0]} liegt altijd.` }], antw: String(som), soort: 'cijfers', lang: String(som).length, hulp: ['Het gaat om hele uren.', `De ${k[a][0]} staat op ${u[a]} en de ${k[b][0]} op ${u[b]}.`] } },
  helften() { const w = kies(WOORDEN), f = d => [...w.toUpperCase()].map((x, i) => i % 2 === d ? x : '·'); return { t: 'Een gescheurd kaartje', een: [{ k: 'groot', t: f(0) }, { k: 'tekst', t: 'De helft van de letters is weg.' }], twee: [{ k: 'groot', t: f(1) }, { k: 'tekst', t: 'De helft van de letters is weg. De andere helft dan jij denkt.' }], antw: w, soort: 'woord', lang: w.length, hulp: ['Noem om de beurt een letter.', `De laatste letter is ${w.at(-1).toUpperCase()}.`] } },
  pixels() { const a = r(10), b = r(10), vol = x => [...CIJFER[x]], deel = x => vol(x).map(v => v === '1' ? r(2) : 2), da = deel(a), db = deel(b), f = d => [da, db].map(l => l.map(v => v === d)); return { t: 'Twee halve lichtkranten', een: [{ k: 'pixels', l: f(0) }, { k: 'tekst', t: 'De helft van de lampjes doet het niet.' }], twee: [{ k: 'pixels', l: f(1) }, { k: 'tekst', t: 'Hier branden juist de andere lampjes.' }], antw: `${a}${b}`, soort: 'cijfers', lang: 2, hulp: ['Leg de twee plaatjes in gedachten op elkaar. Tel rijen en kolommen.', `Het eerste cijfer is ${a}.`] } },
  som() { const [a, b, c] = schud([1, 2, 3, 4, 5, 6, 7, 8, 9]), [x, y, z] = schud(['🧀', '🐟', '🧶', '🥛', '🐭', '🦴']); return { t: 'De weegschaal', een: [{ k: 'sommen', l: [`${x} + ${x} = ${a * 2}`, `${y} × ${z} = ${b * c}`] }, { k: 'tekst', t: `Het slot wil drie cijfers: ${x} ${y} ${z}` }], twee: [{ k: 'sommen', l: [`${x} + ${y} = ${a + b}`, `${z} + ${z} + ${x} = ${c * 2 + a}`] }], antw: `${a}${b}${c}`, soort: 'cijfers', lang: 3, hulp: [`Begin met ${x}.`, `${x} is ${a}.`] } },
  planken() {
    const kat = schud(KATTEN).slice(0, 4), cijfer = kat.map(() => 1 + r(9)), plek = schud(kat), P = ['bovenste', 'tweede', 'derde', 'onderste'], feiten = []
    for (const a of kat) { const i = plek.indexOf(a); for (const b of kat) if (a !== b) { const j = plek.indexOf(b); if (i < j) feiten.push([`${a} ligt ergens boven ${b}.`, p => p.indexOf(a) < p.indexOf(b)]); if (Math.abs(i - j) > 1 && a < b) feiten.push([`${a} en ${b} liggen niet naast elkaar.`, p => Math.abs(p.indexOf(a) - p.indexOf(b)) > 1]) } for (let k = 0; k < 4; k++) if (k !== i) feiten.push([`${a} ligt niet op de ${P[k]} plank.`, p => p[k] !== a]) }
    let over = perm(kat), nodig = []; for (const f of schud(feiten)) { const n = over.filter(f[1]); if (n.length < over.length) { nodig.push(f); over = n } if (over.length === 1) break }
    for (const f of [...nodig]) if (perm(kat).filter(p => nodig.every(g => g === f || g[1](p))).length === 1) nodig = nodig.filter(g => g !== f)
    const helft = Math.ceil(nodig.length / 2), antw = plek.map(k => cijfer[kat.indexOf(k)]).join('')
    return { t: 'Vier katten op vier planken', een: [{ k: 'tekst', t: 'De katten hebben elk een cijfer op hun penning.' }, { k: 'tabel', l: kat.map((k, i) => [k, String(cijfer[i])]) }, { k: 'lijst', l: nodig.slice(0, helft).map(f => f[0]) }], twee: [{ k: 'tekst', t: 'Het slot wil de cijfers van boven naar beneden.' }, { k: 'lijst', l: nodig.slice(helft).map(f => f[0]) }], antw, soort: 'cijfers', lang: 4, hulp: [`${plek[0]} ligt bovenaan.`, `${plek[3]} ligt onderaan.`] }
  },
  doolhof() {
    const N = 6, open = Array.from({ length: N * N }, () => []), gezien = new Set([0]), stapel = [0]
    while (stapel.length) { const c = stapel.at(-1), x = c % N, y = Math.floor(c / N), l = [x && c - 1, x < N - 1 && c + 1, y && c - N, y < N - 1 && c + N].filter((v, i) => v !== false && !(v === 0 && ((i === 0 && !x) || (i === 2 && !y))) && !gezien.has(v)); if (!l.length) { stapel.pop(); continue } const n = kies(l); open[c].push(n); open[n].push(c); gezien.add(n); stapel.push(n) }
    return { t: 'In het donker', een: [{ k: 'doolhof', n: N, open, doel: N * N - 1 }, { k: 'tekst', t: 'Jij hebt de plattegrond. De ander loopt, maar ziet geen muren.' }], twee: [{ k: 'loop', n: N, doel: N * N - 1 }, { k: 'tekst', t: 'Het is hier pikdonker. Loop naar de vlag. Bij een muur begin je opnieuw.' }], antw: null, open, soort: 'loop', lang: 0, hulp: ['Loop een paar stappen tegelijk en zeg steeds waar je staat.', 'Alle muren zijn even aan. Kijk goed.'] }
  },
}
export function begin(w, b, nr) { const kamer = KAMERS[b.kamer] ? b.kamer : kies(Object.keys(KAMERS)), soorten = schud(Object.keys(PUZZELS)).slice(0, STAPPEN); return { nr, begint: w, kamer, fase: 'klaar', stap: 0, stappen: soorten.map((t, i) => ({ soort_: t, plek: KAMERS[kamer].plekken[i], hulp_: 0, ...(({ een, twee, ...x }) => ({ ...x, blok1: een, blok2: twee }))(PUZZELS[t]()), een: r(2) ? 'm' : 'a' })), pos: 0, op: null, straf: 0, fouten: 0, hints: 0, mis: null, botsing: 0, uit: null } }
const ms = (s, nu) => s.op ? nu - s.op + s.straf : 0
export function tik(s, nu = Date.now()) { if (s.fase !== 'bezig' || s.uit || ms(s, nu) < DUUR) return false; s.uit = 'verloren'; s.duur = DUUR; s.fase = 'einde'; return true }
function door(s, nu) { s.stap++; s.pos = 0; s.mis = null; s.botsing = 0; if (s.stap >= s.stappen.length) { s.duur = ms(s, nu); s.uit = 'samen'; s.fase = 'einde' } }
export function zet(s, b, w, ctx) {
  const nu = ctx.nu(); if (b.wat === 'start') { if (s.fase === 'klaar') { s.fase = 'bezig'; s.op = nu } return }
  if (!['antw', 'hint', 'loop'].includes(b.wat)) return false
  if (tik(s, nu) || s.fase !== 'bezig' || Number(b.stap) !== s.stap) return
  const p = s.stappen[s.stap]
  if (b.wat === 'hint') { if (p.hulp_ < 2) { p.hulp_++; s.hints++; s.straf += 60e3 } return }
  if (b.wat === 'loop') {
    if (p.soort !== 'loop' || w === p.een) return false
    const N = 6, d = { l: -1, r: 1, o: -N, b: N }[b.kant], n = s.pos + d; if (!d) return false
    if (p.open[s.pos].includes(n)) { s.pos = n; if (n === N * N - 1) door(s, nu) } else { s.pos = 0; s.botsing++ } return
  }
  const t = plat(ctx.tekst(b.antw, 30) || '').replace(/\s/g, ''); if (!t || !p.antw) return
  if (t === p.antw) return door(s, nu); s.fouten++; s.straf += 30e3; s.mis = { w, t, n: (s.mis?.n || 0) + 1 }
}
export function voor(s, w, nu = Date.now()) {
  const k = KAMERS[s.kamer], p = s.stappen[s.stap], deel = p && s.fase === 'bezig' && ['m', 'a'].includes(w)
  return { nr: s.nr, kamer: { n: k.n, e: k.e, in: k.in, uit: k.uit }, fase: s.fase, stap: s.stap, stappen: s.stappen.map((x, i) => ({ plek: x.plek, t: i <= s.stap && s.fase !== 'klaar' ? x.t : null })), puzzel: !deel ? null : { t: p.t, plek: p.plek, soort: p.soort, lang: p.lang, blokken: w === p.een ? p.blok1 : p.blok2, hulp: p.hulp.slice(0, p.hulp_), loper: p.soort === 'loop' && w !== p.een, muren: p.soort === 'loop' && p.hulp_ > 1 ? p.open : null }, pos: s.pos, botsing: s.botsing, tijd: s.fase === 'einde' ? s.duur : ms(s, nu), max: DUUR, fouten: s.fouten, hints: s.hints, mis: s.mis, uit: s.uit }
}
export const beurt = s => !s.uit
export const info = s => ({ min: Math.round((s.duur || 0) / 6e4 * 10) / 10, fouten: s.fouten, hints: s.hints, kamer: s.kamer })
