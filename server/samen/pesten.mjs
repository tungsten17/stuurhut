// Pesten met zijn tweeën. De server schudt en deelt, en je ziet alleen je eigen kaarten.
import crypto from 'node:crypto'
const ander = w => w === 'm' ? 'a' : 'm'
export const soort = k => k[0] === 'j' ? 'j' : k[0], waarde = k => k[0] === 'j' ? 0 : Number(k.slice(1)), PEST = [0, 2, 7, 8, 11, 14]
export const pest = k => PEST.includes(waarde(k))
const alle = [...'shrk'].flatMap(s => Array.from({ length: 13 }, (_, i) => s + (i + 2))).concat(['j1', 'j2'])
export function schud(l) { const k = [...l]; for (let i = k.length - 1; i > 0; i--) { const j = crypto.randomInt(i + 1); [k[i], k[j]] = [k[j], k[i]] } return k }
export function begin(w, nr = 0, stok = schud(alle)) {
  const hand = { m: stok.splice(0, 7), a: stok.splice(0, 7) }, i = stok.findIndex(k => !pest(k)), [eerste] = stok.splice(i, 1)
  return { nr: nr + 1, begint: w, beurt: w, zet: 0, hand, stok, open: [eerste], kleur: soort(eerste), straf: 0, gepakt: null, roep: { m: false, a: false }, vergeten: null, kans: null, laatst: null, pak: { m: 0, a: 0 }, betrapt: { m: 0, a: 0 }, top: { m: 7, a: 7 }, getrokken: { m: 0, a: 0 }, uit: null, op: Date.now() }
}
const boven = s => s.open.at(-1)
export function past(s, k, w) {
  if (s.beurt !== w || !s.hand[w].includes(k) || (s.gepakt && s.gepakt !== k)) return false
  // Eindigen met een pestkaart mag niet.
  if (s.hand[w].length === 1 && pest(k)) return false
  const v = waarde(k); if (s.straf) return v === 2 || v === 0
  return v === 0 || v === 11 || soort(k) === s.kleur || (waarde(boven(s)) !== 0 && v === waarde(boven(s)))
}
function trek(s, w, n) {
  const uit = []
  while (uit.length < n) { if (!s.stok.length) { if (s.open.length < 2) break; const top = s.open.pop(); s.stok = schud(s.open); s.open = [top] } uit.push(s.stok.pop()) }
  s.hand[w].push(...uit); s.top[w] = Math.max(s.top[w], s.hand[w].length); s.getrokken[w] += uit.length; s.roep[w] = false; if (s.vergeten === w) s.vergeten = null; return uit
}
export function zet(s, b, w) {
  if (!s || s.uit || b.nr !== s.nr) return
  const o = ander(w)
  if (b.wat === 'roep') { if (s.hand[w].length > 2 || s.roep[w]) return; s.roep[w] = true; if (s.vergeten === w) s.vergeten = null; s.geluid = { nr: (s.geluid?.nr || 0) + 1, wat: 'roep', w }; return }
  if (b.wat === 'betrap') {
    // Alleen zolang je zelf nog niets gedaan hebt. Vals alarm kost een kaart.
    if (s.kans !== w || s.hand[o].length !== 1) return 'Daar is het nu te laat voor.'
    s.kans = null; s.zet++; if (s.vergeten === o) { trek(s, o, 2); s.betrapt[w]++; s.laatst = { w, wat: 'betrapt', n: 2 } } else { trek(s, w, 1); s.laatst = { w, wat: 'vals', n: 1 } } return
  }
  if (s.beurt !== w) return 'Je bent nog niet aan de beurt.'
  if (b.zet !== s.zet) return
  const klaar = () => { s.zet++; if (s.kans === w) s.kans = null; if (s.vergeten === o) s.vergeten = null }
  if (b.wat === 'leg') {
    const k = String(b.kaart); if (!s.hand[w].includes(k)) return false
    if (!past(s, k, w)) return s.hand[w].length === 1 && pest(k) ? 'Je mag niet eindigen met een pestkaart.' : s.straf ? `Leg een 2 of een joker, of pak er ${s.straf}.` : 'Die kaart past er niet op.'
    const v = waarde(k), kiest = v === 0 || v === 11; if (kiest && !'shrk'.includes(b.kleur || '?')) return 'Kies een kleur.'
    klaar(); s.hand[w] = s.hand[w].filter(x => x !== k); s.open.push(k); s.kleur = kiest ? b.kleur : soort(k); s.gepakt = null; s.laatst = { w, wat: 'legt', kaart: k, ...(kiest ? { kleur: b.kleur } : {}) }
    if (!s.hand[w].length) { s.uit = w; s.beurt = null; return }
    if (v === 2) s.straf += 2; if (v === 0) s.straf += 5
    if (s.hand[w].length === 1) { s.kans = o; if (!s.roep[w]) s.vergeten = w }
    if (![7, 8, 14].includes(v)) s.beurt = o
    return
  }
  if (b.wat === 'pak') {
    if (s.gepakt) return
    klaar()
    if (s.straf) { const n = trek(s, w, s.straf).length; s.pak[o] = Math.max(s.pak[o], n); s.straf = 0; s.laatst = { w, wat: 'straf', n }; s.beurt = o; return }
    const [k] = trek(s, w, 1); s.laatst = { w, wat: 'pakt', n: k ? 1 : 0 }; if (k && past(s, k, w)) s.gepakt = k; else s.beurt = o
    return
  }
  if (b.wat === 'pas') { if (!s.gepakt) return 'Pak eerst een kaart.'; klaar(); s.gepakt = null; s.beurt = o; s.laatst = { w, wat: 'past' }; return }
  return false
}
/// Wat jij mag zien: je eigen hand, en van de ander alleen hoeveel. Of de ander iets vergat, moet je zelf opletten.
export function voor(s, w) {
  if (!s) return null
  const ik = ['m', 'a'].includes(w)
  return { nr: s.nr, zet: s.zet, beurt: s.beurt, hand: ik ? s.hand[w] : [], mag: ik && !s.uit ? s.hand[w].filter(k => past(s, k, w)) : [], aantal: { m: s.hand.m.length, a: s.hand.a.length }, over: s.uit ? s.hand : null, top: boven(s), kleur: s.kleur, straf: s.straf, gepakt: s.beurt === w ? s.gepakt : null, stok: s.stok.length, roep: s.roep, geluid: s.geluid || null, kans: s.kans === w, laatst: s.laatst, uit: s.uit }
}
