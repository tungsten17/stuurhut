// Blufdobbelen. Vijf stenen elk, onder je beker. Bied hoger of roep dat de ander liegt. Enen zijn joker.
import crypto from 'node:crypto'
const ander = w => w === 'm' ? 'a' : 'm'
const gooi = (s, rol) => { s.dob = { m: [], a: [] }; for (const w of ['m', 'a']) s.dob[w] = Array.from({ length: s.aantal[w] }, () => rol(6) + 1).sort(); s.bod = null; s.fase = 'bied'; s.ronde++; s.boden = [] }
export function begin(w, b, nr, ctx, rol = n => crypto.randomInt(n)) { const s = { nr, begint: w, beurt: w, aantal: { m: 5, a: 5 }, ronde: 0, laatst: null, betrapt: { m: 0, a: 0 }, precies: { m: 0, a: 0 }, gelogen: { m: 0, a: 0 }, uit: null }; gooi(s, rol); return s }
export const tel = (dob, o) => [...dob.m, ...dob.a].filter(x => x === o || (o !== 1 && x === 1)).length
export const hoger = (a, b) => !b || a.n > b.n || (a.n === b.n && a.o > b.o)
export function zet(s, b, w, ctx, rol = n => crypto.randomInt(n)) {
  if (b.wat === 'verder') { if (s.fase !== 'toon' || b.ronde !== s.ronde) return; gooi(s, rol); return }
  if (s.fase !== 'bied' || b.ronde !== s.ronde) return
  if (s.beurt !== w) return 'Je bent nog niet aan de beurt.'
  const samen = s.aantal.m + s.aantal.a
  if (b.wat === 'bied') {
    const n = Number(b.n), o = Number(b.o); if (!Number.isInteger(n) || !Number.isInteger(o) || n < 1 || n > samen || o < 1 || o > 6) return false
    if (!hoger({ n, o }, s.bod)) return 'Je moet hoger bieden: meer stenen, of evenveel met meer ogen.'
    s.bod = { n, o, w }; s.boden.push(s.bod); s.beurt = ander(w); return
  }
  if (!['lieg', 'precies'].includes(b.wat)) return false
  if (!s.bod) return 'Er is nog niets geboden.'
  const t = tel(s.dob, s.bod.o), bieder = s.bod.w; let verliezer = null, krijgt = null
  if (t < s.bod.n) s.gelogen[bieder]++
  if (b.wat === 'lieg') { verliezer = t < s.bod.n ? bieder : w; if (verliezer === bieder) s.betrapt[w]++ }
  else if (t === s.bod.n) { krijgt = w; s.precies[w]++ } else verliezer = w
  if (verliezer) s.aantal[verliezer]--; if (krijgt) s.aantal[krijgt] = Math.min(s.aantal[krijgt] + 1, 5)
  s.laatst = { wat: b.wat, w, bod: s.bod, tel: t, verliezer, krijgt }; s.fase = 'toon'; s.beurt = verliezer || w
  if (verliezer && !s.aantal[verliezer]) { s.uit = ander(verliezer); s.beurt = null }
}
export const voor = (s, w) => ({ ...s, dob: s.fase === 'toon' ? s.dob : { m: w === 'm' ? s.dob.m : null, a: w === 'a' ? s.dob.a : null } })
export const beurt = (s, w) => s.fase === 'toon' ? !s.uit && s.beurt === w : s.beurt === w
export const info = s => ({ over: s.aantal, betrapt: s.betrapt, precies: s.precies, gelogen: s.gelogen, rondes: s.ronde })
