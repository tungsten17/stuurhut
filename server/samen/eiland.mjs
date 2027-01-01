// Eilandbouwers: gooi grondstoffen bij elkaar en bouw wegen, dorpen, steden en ridders. Kaart en opmaak zijn eigen werk.
import crypto from 'node:crypto'
export const BEURTEN = 10
export const STOF = ['hout', 'klei', 'wol', 'graan', 'erts', 'goud']
export const KOST = { weg: [0, 1], dorp: [0, 1, 2, 3], stad: [4, 4, 4, 3, 3], ridder: [4, 2, 3] }
const DORP = [3, 4, 5, 7, 9, 11], STAD = [7, 12, 20, 30], DORPWEG = [1, 3, 5, 7, 9, 11], STADWEG = [2, 5, 8, 12], RIDDER = [4, 3, 2, 0, 1, 5]
const ander = w => w === 'm' ? 'a' : 'm', leeg = () => ({ weg: 0, dorp: 0, stad: 0, ridder: 0, ingezet: [], straf: 0, beurten: 0 })
const som = (l, n) => l.slice(0, n).reduce((a, b) => a + b, 0)
export const punten = x => x.weg + som(DORP, x.dorp) + som(STAD, x.stad) + x.ridder * (x.ridder + 1) / 2 - x.straf
function beurt(s, w) { Object.assign(s, { beurt: w, worp: 0, stenen: Array(6).fill(null), vast: Array(6).fill(false), op: Array(6).fill(false), gebouwd: 0 }) }
export function begin(w, nr = 0) { const s = { nr: nr + 1, begint: w, per: { m: leeg(), a: leeg() }, laatst: null, uit: null, sinds: Date.now() }; beurt(s, w); return s }
/// Waarom iets nog niet kan, of niets als het mag.
export function kan(s, wat) {
  const x = s.per[s.beurt]; if (!s.worp) return 'Gooi eerst.'
  if (wat === 'weg' && x.weg >= 15) return 'Je wegen zijn op.'
  if (wat === 'dorp' && (x.dorp >= 6 || x.weg < DORPWEG[x.dorp])) return x.dorp >= 6 ? 'Je hebt alle dorpen.' : `Daar hoort eerst weg ${DORPWEG[x.dorp]} bij.`
  if (wat === 'stad' && (x.stad >= 4 || x.weg < STADWEG[x.stad])) return x.stad >= 4 ? 'Je hebt alle steden.' : `Daar hoort eerst weg ${STADWEG[x.stad]} bij.`
  if (wat === 'ridder' && x.ridder >= 6) return 'Je hebt alle ridders.'
  const over = s.stenen.map((v, i) => s.op[i] ? -1 : v); for (const k of KOST[wat]) { const i = over.indexOf(k); if (i < 0) return `Je mist ${STOF[k]}.`; over[i] = -1 }
  return null
}
export function zet(s, b, w, gooi = () => crypto.randomInt(6)) {
  if (!s || s.uit || b.nr !== s.nr) return
  if (s.beurt !== w) return 'Je bent nog niet aan de beurt.'
  const x = s.per[w], heel = Array.isArray(b.alle) && b.alle.length === 6 ? b.alle.map(v => v === true) : null, i = Number(b.steen), n = Number(b.naar)
  if (b.wat === 'vast') { if (b.worp === s.worp && heel && s.worp && s.worp < 3 && !s.gebouwd) s.vast = heel; return }
  if (b.wat === 'gooi') {
    if (b.worp !== s.worp) return; if (s.worp >= 3) return 'Je hebt al drie keer gegooid.'; if (s.gebouwd) return 'Je bent al aan het bouwen.'
    if (heel && s.worp) s.vast = heel; if (s.worp && s.vast.every(Boolean)) return 'Laat eerst een steen los.'
    s.stenen = s.stenen.map((v, j) => s.worp && s.vast[j] ? v : gooi()); s.worp++; if (s.worp === 3) s.vast = Array(6).fill(false); return
  }
  if (!s.worp) return 'Gooi eerst.'
  if (b.wat === 'goud') { const g = s.stenen.map((v, j) => v === 5 && !s.op[j] ? j : -1).filter(j => j >= 0); if (g.length < 2) return 'Daar heb je twee goud voor nodig.'; if (!(n >= 0 && n < 5)) return false; s.stenen[g[0]] = n; s.op[g[1]] = true; s.gebouwd ||= .5; return }
  if (b.wat === 'ridder') { const r = Number(b.ridder), stof = RIDDER[r - 1]; if (!(r >= 1 && r <= x.ridder) || x.ingezet.includes(r)) return 'Die ridder is al op pad geweest.'; if (!(i >= 0 && i < 6) || s.op[i]) return 'Kies een steen.'; s.stenen[i] = stof === 5 ? (n >= 0 && n < 5 ? n : 0) : stof; x.ingezet.push(r); s.gebouwd ||= .5; return }
  if (b.wat === 'bouw') {
    if (!Object.hasOwn(KOST, b.soort)) return false; const nee = kan(s, b.soort); if (nee) return nee
    for (const k of KOST[b.soort]) s.op[s.stenen.findIndex((v, j) => v === k && !s.op[j])] = true
    x[b.soort]++; s.gebouwd = Math.floor(s.gebouwd) + 1; s.bouwsel = b.soort; return
  }
  if (b.wat === 'klaar') {
    const n_ = Math.floor(s.gebouwd); if (!n_) x.straf += 2; x.beurten++; s.laatst = { w, n: n_ }
    if (s.per.m.beurten >= BEURTEN && s.per.a.beurten >= BEURTEN) { const m = punten(s.per.m), a = punten(s.per.a); s.uit = m === a ? 'gelijk' : m > a ? 'm' : 'a'; s.beurt = null } else beurt(s, ander(w)); return
  }
  return false
}
export const voor = s => s ? { ...s, beurten: BEURTEN, punten: { m: punten(s.per.m), a: punten(s.per.a) }, kan: s.beurt ? Object.fromEntries(Object.keys(KOST).map(k => [k, kan(s, k)])) : {}, dorpweg: DORPWEG, stadweg: STADWEG, dorp: DORP, stad: STAD, ridders: RIDDER } : null
