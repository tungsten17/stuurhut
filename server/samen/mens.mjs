// Kat erger je niet. Ieder heeft vier katten (of twee, voor een kort potje). Gooi zes om eruit te mogen, en loop een rondje naar huis.
import crypto from 'node:crypto'
const ander = w => w === 'm' ? 'a' : 'm', START = { m: 0, a: 20 }
/// Een kat staat op -1 (in de mand), 0 tot 39 (onderweg, geteld vanaf je eigen start) of 40 tot 43 (thuis).
export const veld = (w, p) => p >= 0 && p < 40 ? (START[w] + p) % 40 : null
export const begin = (w, b, nr) => { const n = b.kort === true ? 2 : 4; return { nr, begint: w, beurt: w, n, katten: { m: Array(n).fill(-1), a: Array(n).fill(-1) }, fase: 'gooi', dob: null, worp: 0, beurtnr: 0, laatst: null, gepakt: { m: 0, a: 0 }, zes: { m: 0, a: 0 }, zesrij: 0, uit: null } }
export function kan(s, w, dob) { return s.katten[w].map((p, i) => i).filter(i => { const p = s.katten[w][i], naar = p < 0 ? dob === 6 ? 0 : null : p + dob; return naar !== null && naar < 40 + s.n && !s.katten[w].includes(naar) }) }
function volgende(s, nogeens) { s.fase = 'gooi'; s.beurtnr++; if (!nogeens) { s.beurt = ander(s.beurt); s.worp = 0; s.zesrij = 0 } }
export function zet(s, b, w, ctx, rol = n => crypto.randomInt(n)) {
  if (!['gooi', 'loop'].includes(b.wat)) return false
  if (s.beurt !== w) return 'Je bent nog niet aan de beurt.'
  if (b.beurtnr !== s.beurtnr) return
  if (b.wat === 'gooi') {
    if (s.fase !== 'gooi') return
    s.dob = rol(6) + 1; s.worp++; if (s.dob === 6) { s.zesrij++; s.zes[w] = Math.max(s.zes[w], s.zesrij) }
    s.laatst = { w, dob: s.dob }; if (kan(s, w, s.dob).length) { s.fase = 'loop'; s.beurtnr++; return }
    // Niemand onderweg? Dan mag je drie keer proberen.
    s.laatst.niets = true; volgende(s, s.dob === 6 || (!s.katten[w].some(p => p >= 0 && p < 40) && s.worp < 3)); return
  }
  if (s.fase !== 'loop') return
  const i = Number(b.kat); if (!kan(s, w, s.dob).includes(i)) return 'Die kat kan nu niet lopen.'
  const van = s.katten[w][i], naar = van < 0 ? 0 : van + s.dob; s.katten[w][i] = naar; s.laatst = { w, dob: s.dob, kat: i, van, naar }
  const o = ander(w), v = veld(w, naar); if (v !== null) { const j = s.katten[o].findIndex(p => veld(o, p) === v); if (j >= 0) { s.katten[o][j] = -1; s.gepakt[w]++; s.laatst.pakt = j } }
  if (s.katten[w].every(p => p >= 40)) { s.uit = w; s.beurt = null; return }
  volgende(s, s.dob === 6)
}
export const voor = s => ({ ...s, kan: s.fase === 'loop' && s.beurt ? kan(s, s.beurt, s.dob) : [] })
export const beurt = (s, w) => s.beurt === w
export const info = s => ({ gepakt: s.gepakt, zes: s.zes, thuis: { m: s.katten.m.filter(p => p >= 40).length, a: s.katten.a.filter(p => p >= 40).length }, kort: s.n === 2, mand: { m: s.katten.m.filter(p => p < 0).length, a: s.katten.a.filter(p => p < 0).length } })
