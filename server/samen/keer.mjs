// Kruis en kleur: kies een kleur en een getal uit de worp en kruis zoveel vakjes aan. Het bord is eigen werk.
import crypto from 'node:crypto'
export const B = 15, H = 7, MIDDEN = 7, JOKERS = 8
const rijen = ['pggroogprrggggo', 'ppgobbgprrrgooo', 'oooobbggggppppp', 'brbbpbbooopooob', 'rrrpppprrpoobbb', 'gbbgrrrppporrrr', 'gbpgggobbbbbrrg']
export const bord = [...rijen.join('')].map(c => 'gorbp'.indexOf(c))
/// Eén ster per kolom, drie per kleur.
export const sterren = (() => { const tel = [0, 0, 0, 0, 0], uit = [], zoek = x => { if (x === B) return true; for (let i = 0; i < H; i++) { const c = ((i * 3 + x * 2) % H) * B + x; if (tel[bord[c]] < 3) { tel[bord[c]]++; uit.push(c); if (zoek(x + 1)) return true; uit.pop(); tel[bord[c]]-- } } return false }; zoek(0); return uit })()
export const KOLOM = [[5, 3], [3, 2], [3, 2], [3, 2], [2, 1], [2, 1], [2, 1], [1, 0], [2, 1], [2, 1], [2, 1], [3, 2], [3, 2], [3, 2], [5, 3]]
const buren = c => { const x = c % B, y = Math.floor(c / B); return [x && c - 1, x < B - 1 && c + 1, y && c - B, y < H - 1 && c + B].filter(v => v !== false && v !== 0 || (v === 0 && (c === 1 || c === B))) }
const ander = w => w === 'm' ? 'a' : 'm'
export const begin = (w, nr = 0) => ({ nr: nr + 1, worp: 0, beurt: w, fase: 'gooi', dob: null, weg: null, kruis: { m: [], a: [] }, jokers: { m: 0, a: 0 }, kolom: {}, kleur: {}, laatst: null, uit: null, op: Date.now() })
export const aan = s => s.fase === 'tweede' ? ander(s.beurt) : s.beurt
export function mag(kruis, vakken, kleur, aantal) {
  const v = [...new Set(vakken)]; if (v.length !== vakken.length || v.length !== aantal || v.some(c => !(Number.isInteger(c) && c >= 0 && c < B * H) || kruis.includes(c) || bord[c] !== kleur)) return false
  if (!v.some(c => c % B === MIDDEN || buren(c).some(n => kruis.includes(n)))) return false
  const rij = [v[0]]; for (let i = 0; i < rij.length; i++) for (const n of buren(rij[i])) if (v.includes(n) && !rij.includes(n)) rij.push(n)
  return rij.length === v.length
}
const open = s => i => s.fase !== 'tweede' || s.worp <= 3 || !s.weg || !s.weg.includes(i)
export function punten(s, w) {
  const k = s.kruis[w]; let kolommen = 0, kleuren = 0
  for (const [x, e] of Object.entries(s.kolom)) if (e[w]) kolommen += KOLOM[x][e[w] === Math.min(e.m || 1e9, e.a || 1e9) ? 0 : 1]
  for (const e of Object.values(s.kleur)) if (e[w]) kleuren += e[w] === Math.min(e.m || 1e9, e.a || 1e9) ? 5 : 3
  const ster = -2 * sterren.filter(c => !k.includes(c)).length, jokers = JOKERS - s.jokers[w]
  return { kolommen, kleuren, ster, jokers, alles: kolommen + kleuren + ster + jokers }
}
function verder(s) {
  if (s.fase === 'eerste') { s.fase = 'tweede'; return }
  if (['m', 'a'].some(w => Object.values(s.kleur).filter(e => e[w]).length >= 2) || s.worp >= 60) { const m = punten(s, 'm').alles, a = punten(s, 'a').alles; s.uit = m === a ? 'gelijk' : m > a ? 'm' : 'a'; s.fase = 'einde'; return }
  Object.assign(s, { beurt: ander(s.beurt), fase: 'gooi', dob: null, weg: null })
}
export function zet(s, b, w, gooi = n => crypto.randomInt(n)) {
  if (!s || s.uit || b.nr !== s.nr) return
  if (aan(s) !== w) return 'Je bent nog niet aan de beurt.'
  if (b.wat === 'gooi') { if (s.fase !== 'gooi') return; s.worp++; s.dob = [...Array(6)].map(() => gooi(6)); s.fase = 'eerste'; s.weg = null; return }
  if (b.worp !== s.worp || !['eerste', 'tweede'].includes(s.fase)) return
  if (b.wat === 'pas') { s.laatst = { w, pas: true }; if (s.fase === 'eerste') s.weg = null; verder(s); return }
  if (b.wat !== 'kruis') return false
  const ik = Number(b.kleur), ig = Number(b.getal); if (![0, 1, 2].includes(ik) || ![3, 4, 5].includes(ig) || !open(s)(ik) || !open(s)(ig)) return 'Die dobbelsteen is al gebruikt.'
  const vakken = (Array.isArray(b.vakken) ? b.vakken : []).slice(0, 6).map(Number), jk = s.dob[ik] === 5, jg = s.dob[ig] === 5, kost = (jk ? 1 : 0) + (jg ? 1 : 0)
  if (kost > JOKERS - s.jokers[w]) return 'Je hebt geen vraagtekens meer over.'
  if (!vakken.length || vakken.length > 5) return 'Kies eerst je vakjes.'
  const kleur = jk ? bord[vakken[0]] : s.dob[ik], aantal = jg ? vakken.length : s.dob[ig] + 1
  if (!mag(s.kruis[w], vakken, kleur, aantal)) return `Kies ${jg ? '1 tot 5' : `precies ${aantal}`} ${aantal === 1 ? 'vakje' : 'vakjes'} van één kleur die aan elkaar vast zitten, vanaf de middelste rij of naast een kruisje.`
  s.kruis[w].push(...vakken); s.jokers[w] += kost
  for (let x = 0; x < B; x++) if (!s.kolom[x]?.[w] && Array.from({ length: H }, (_, y) => y * B + x).every(c => s.kruis[w].includes(c))) (s.kolom[x] ||= {})[w] = s.worp
  for (let k = 0; k < 5; k++) if (!s.kleur[k]?.[w] && bord.every((v, c) => v !== k || s.kruis[w].includes(c))) (s.kleur[k] ||= {})[w] = s.worp
  s.laatst = { w, vakken }; if (s.fase === 'eerste') s.weg = [ik, ig]; verder(s)
}
export const voor = s => s ? { ...s, aan: s.uit ? null : aan(s), vrij: s.dob ? [0, 1, 2, 3, 4, 5].map(open(s)) : null, stand: { m: punten(s, 'm'), a: punten(s, 'a') } } : null
/// Het bord zelf verandert nooit, dus dat hoeft maar één keer mee.
export const vast = { bord, sterren, kolom: KOLOM }
