// Woordleggen: letters op een bord van elf bij elf. De woordenlijst is die van OpenTaal.
import crypto from 'node:crypto'
import fs from 'node:fs'
import path from 'node:path'
import zlib from 'node:zlib'
import { fileURLToPath } from 'node:url'
import { woordzet, L, WAARD } from './web/gedeeld.mjs'
const ander = w => w === 'm' ? 'a' : 'm', schud = l => { const a = [...l]; for (let i = a.length - 1; i > 0; i--) { const j = crypto.randomInt(i + 1); [a[i], a[j]] = [a[j], a[i]] } return a }
export const ZAK = Object.entries({ e: 11, n: 6, a: 5, o: 4, i: 4, d: 3, t: 3, r: 3, s: 3, g: 2, k: 2, l: 2, m: 2, u: 2, b: 1, p: 1, v: 1, h: 1, z: 1, w: 1, j: 2, c: 1, f: 1, '?': 2 }).flatMap(([l, n]) => Array(n).fill(l))
const TWEE = 'ad af ah ai al ar as au bi de do ei el en er es ex fa ga ge go ha he ho hu id ik in is ja je ka la li ma me mi na nu of oh om op os pa pi po pu ra re si so te ti tu uf ui uk uw va we wo ze zo'.split(' ')
let lijst = null
export function bestaat(w) { lijst ||= new Set([...TWEE, ...zlib.gunzipSync(fs.readFileSync(path.join(path.dirname(fileURLToPath(import.meta.url)), 'woorden.txt.gz'))).toString().split('\n')]); return lijst.has(w) }
const vul = (s, w) => { while (s.hand[w].length < 7 && s.zak.length) s.hand[w].push(s.zak.pop()) }
/// De klok van een beurt, in seconden. Nul is zonder klok. Hij begint te lopen na de eerste zet.
const KLOK = [0, 60, 120, 300]
export function begin(w, b, nr) { const s = { nr, klok: KLOK.includes(b.klok) ? b.klok : 0, tot: null, begint: w, beurt: w, bord: Array(L * L).fill(null), hand: { m: [], a: [] }, zak: schud(ZAK), punten: { m: 0, a: 0 }, beurtnr: 0, niets: 0, laatst: null, beste: { m: null, a: null }, lang: { m: 0, a: 0 }, alles: { m: 0, a: 0 }, log: [], uit: null }; vul(s, 'm'); vul(s, 'a'); return s }
function klaar(s) { const rest = w => s.hand[w].reduce((n, l) => n + (WAARD[l] || 0), 0); s.rest = { m: rest('m'), a: rest('a') }; for (const w of ['m', 'a']) s.punten[w] += (s.hand[w].length ? 0 : s.rest[ander(w)]) - s.rest[w]; s.uit = s.punten.m === s.punten.a ? 'gelijk' : s.punten.m > s.punten.a ? 'm' : 'a'; s.beurt = null }
const straf = (s, w, hoe) => { s.niets++; s.laatst = { w, wat: hoe }; s.beurtnr++; if (s.niets >= 4) return klaar(s); s.beurt = ander(w) }
/// Tijd op: de beurt gaat naar de ander. Een paar tellen speling, want de telefoon legt op het laatst zelf nog een goed woord neer.
export function tik(s, nu = Date.now()) { if (s.uit || !s.klok || !s.tot || nu < s.tot + 2500) return false; straf(s, s.beurt, 'tijd'); s.tot = s.uit ? null : nu + s.klok * 1000; return true }
export function zet(s, b, w, ctx) { const was = s.beurtnr, r = zet_(s, b, w); if (s.klok && s.beurtnr !== was) s.tot = s.uit ? null : (ctx?.nu?.() ?? Date.now()) + s.klok * 1000; return r }
function zet_(s, b, w) {
  if (!['leg', 'ruil', 'pas'].includes(b.wat)) return false
  if (s.beurt !== w) return 'Je bent nog niet aan de beurt.'
  if (b.beurtnr !== s.beurtnr) return
  const door = () => { s.beurtnr++; if (s.niets >= 4 || (!s.hand[w].length && !s.zak.length)) return klaar(s); s.beurt = ander(w) }
  if (b.wat === 'pas') return straf(s, w, 'pas')
  const pak = l => { const h = [...s.hand[w]]; for (const x of l) { const i = h.indexOf(x); if (i < 0) return null; h.splice(i, 1) } return h }
  if (b.wat === 'ruil') { const l = Array.isArray(b.letters) ? b.letters.map(String).slice(0, 7) : [], h = pak(l); if (!l.length || !h) return 'Kies eerst welke letters je wilt ruilen.'; if (s.zak.length < l.length) return 'Er zitten te weinig letters in de zak.'; s.hand[w] = h; vul(s, w); s.zak = schud([...s.zak, ...l]); s.niets++; s.laatst = { w, wat: 'ruil', n: l.length }; return door() }
  const leg = (Array.isArray(b.leg) ? b.leg : []).slice(0, 7).map(x => ({ i: Number(x.i), l: String(x.l || '').toLowerCase(), b: x.b === true })); if (!leg.every(x => Number.isInteger(x.i) && /^[a-z]$/.test(x.l) && WAARD[x.l])) return false
  const h = pak(leg.map(x => x.b ? '?' : x.l)); if (!h) return 'Die letters heb je niet.'
  const r = woordzet(s.bord, leg); if (typeof r === 'string') return r
  const mis = r.woorden.filter(x => !bestaat(x.w)); if (mis.length) return `${mis.map(x => x.w.toUpperCase()).join(' en ')} ${mis.length > 1 ? 'staan' : 'staat'} niet in het woordenboek.`
  for (const x of leg) s.bord[x.i] = { l: x.l, b: x.b, w }; s.hand[w] = h; vul(s, w); s.punten[w] += r.punten; s.niets = 0; if (r.alles) s.alles[w]++
  const top = r.woorden.reduce((a, x) => x.p > a.p ? x : a); if (!s.beste[w] || r.punten > s.beste[w].p) s.beste[w] = { w: top.w, p: r.punten }; s.lang[w] = Math.max(s.lang[w], ...r.woorden.map(x => x.w.length))
  s.laatst = { w, wat: 'leg', woorden: r.woorden, punten: r.punten, vakken: leg.map(x => x.i), alles: !!r.alles }; s.log = [{ w, t: r.woorden.map(x => x.w).join(', '), p: r.punten }, ...s.log].slice(0, 30); door()
}
export const voor = (s, w, nu = Date.now()) => ({ ...s, tot: undefined, over: s.tot ? Math.max(s.tot - nu, 0) : null, zak: s.zak.length, hand: s.hand[w] || [], aantal: { m: s.hand.m.length, a: s.hand.a.length } })
export const beurt = (s, w) => s.beurt === w
export const info = s => ({ score: s.punten, beste: { m: s.beste.m?.p || 0, a: s.beste.a?.p || 0 }, lang: s.lang, alles: s.alles })
