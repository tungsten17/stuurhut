// Cijferstenen: leg groepjes en rijtjes, en bouw verder op wat er ligt. De server kijkt elke beurt de hele tafel na.
import crypto from 'node:crypto'
import { rummiset, handwaarde } from './web/gedeeld.mjs'
const ander = w => w === 'm' ? 'a' : 'm', schud = l => { const a = [...l]; for (let i = a.length - 1; i > 0; i--) { const j = crypto.randomInt(i + 1); [a[i], a[j]] = [a[j], a[i]] } return a }
export const stenen = [...'rbgz'].flatMap(k => Array.from({ length: 13 }, (_, i) => [`${k}${i + 1}a`, `${k}${i + 1}b`]).flat()).concat('j1', 'j2')
export function begin(w, b, nr) { const p = schud(stenen); return { nr, begint: w, beurt: w, hand: { m: p.splice(0, 14), a: p.splice(0, 14) }, pot: p, tafel: [], open: { m: false, a: false }, beurtnr: 0, passen: 0, laatst: null, top: { m: 0, a: 0 }, beurten: { m: 0, a: 0 }, gepakt: { m: 0, a: 0 }, uit: null } }
function klaar(s) { const m = handwaarde(s.hand.m), a = handwaarde(s.hand.a); s.uit = !s.hand.m.length ? 'm' : !s.hand.a.length ? 'a' : m === a ? 'gelijk' : m < a ? 'm' : 'a'; s.beurt = null }
export function zet(s, b, w) {
  if (!['leg', 'pak'].includes(b.wat)) return false
  if (s.beurt !== w) return 'Je bent nog niet aan de beurt.'
  if (b.beurtnr !== s.beurtnr) return
  if (b.wat === 'pak') {
    const t = s.pot.shift(); if (t) { s.hand[w].push(t); s.gepakt[w]++; s.passen = 0 } else s.passen++
    s.laatst = { w, wat: t ? 'pak' : 'pas', nieuw: [], ...(t ? { steen: t } : {}) }; s.beurtnr++; s.beurten[w]++; if (s.passen >= 2) return klaar(s); s.beurt = ander(w); return
  }
  if (!Array.isArray(b.tafel) || b.tafel.length > 40 || !b.tafel.every(x => Array.isArray(x) && x.every(t => typeof t === 'string'))) return false
  const nieuwe = b.tafel.filter(x => x.length), plat = nieuwe.flat(), oud = s.tafel.flat(); if (new Set(plat).size !== plat.length) return false
  const erbij = plat.filter(t => !oud.includes(t)); if (!oud.every(t => plat.includes(t))) return 'Stenen die al op tafel lagen, moeten op tafel blijven.'
  if (!erbij.every(t => s.hand[w].includes(t))) return false
  if (!erbij.length) return 'Leg minstens één steen uit je hand, of pak er een.'
  const sets = nieuwe.map(rummiset); if (sets.some(x => !x)) return 'Er ligt nog een rijtje of groepje dat niet klopt.'
  if (!s.open[w]) {
    const eigen = sets.filter(x => x.l.every(t => erbij.includes(t))), rest = sets.filter(x => !x.l.every(t => erbij.includes(t))), zelfde = x => s.tafel.some(y => y.length === x.length && y.every(t => x.includes(t)))
    if (!rest.every(x => zelfde(x.l))) return 'Je eerste keer leg je alleen eigen stenen, los van de rest.'
    const n = eigen.reduce((q, x) => q + x.waarde, 0); if (n < 30) return `Je eerste keer moet samen 30 of meer zijn. Dit is ${n}.`
    s.open[w] = true
  }
  s.tafel = sets.map(x => x.l); s.hand[w] = s.hand[w].filter(t => !erbij.includes(t)); s.top[w] = Math.max(s.top[w], erbij.length); s.laatst = { w, wat: 'leg', n: erbij.length, nieuw: erbij }; s.beurtnr++; s.beurten[w]++; s.passen = 0
  if (!s.hand[w].length) return klaar(s); s.beurt = ander(w)
}
export const voor = (s, w) => { const o = ander(w); return { ...s, pot: s.pot.length, hand: s.hand[w] || [], aantal: { m: s.hand.m.length, a: s.hand.a.length }, laatst: s.laatst && (s.laatst.w === w ? s.laatst : { ...s.laatst, steen: undefined }), over: s.uit ? s.hand : null, rest: s.uit ? { m: handwaarde(s.hand.m), a: handwaarde(s.hand.a) } : null } }
export const beurt = (s, w) => s.beurt === w
export const info = s => ({ over: { m: s.hand.m.length, a: s.hand.a.length }, top: s.top, beurten: s.beurten, gepakt: s.gepakt, joker: { m: s.hand.m.filter(t => t[0] === 'j').length, a: s.hand.a.filter(t => t[0] === 'j').length } })
