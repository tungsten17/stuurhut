// Zeeslag: tien bij tien, vijf boten. De server weet waar ze liggen en vertelt dat niet door.
import crypto from 'node:crypto'
export const MAAT = 10, BOTEN = [5, 4, 3, 3, 2]
const ander = w => w === 'm' ? 'a' : 'm'
export const vakken = b => Array.from({ length: b.n }, (_, i) => b.v ? (b.y + i) * MAAT + b.x : b.y * MAAT + b.x + i)
const past = b => b.x >= 0 && b.y >= 0 && (b.v ? b.x < MAAT && b.y + b.n <= MAAT : b.y < MAAT && b.x + b.n <= MAAT)
const vrij = (b, rest) => { const bezet = new Set(rest.flatMap(vakken)); return vakken(b).every(c => !bezet.has(c)) }
const raaktBuur = (b, rest) => { const bezet = new Set(rest.flatMap(vakken)); return vakken(b).some(c => { const x = c % MAAT, y = Math.floor(c / MAAT); for (let i = -1; i <= 1; i++) for (let j = -1; j <= 1; j++) if (x + i >= 0 && x + i < MAAT && bezet.has((y + j) * MAAT + x + i)) return true; return false }) }
export function schud() {
  for (;;) {
    const uit = []
    for (const n of BOTEN) for (let i = 0; i < 200; i++) { const b = { n, x: crypto.randomInt(MAAT), y: crypto.randomInt(MAAT), v: crypto.randomInt(2) === 1 }; if (past(b) && !raaktBuur(b, uit)) { uit.push(b); break } }
    if (uit.length === BOTEN.length) return uit
  }
}
export const begin = w => ({ fase: 'zetten', eerst: w, beurt: null, boten: { m: schud(), a: schud() }, klaar: { m: false, a: false }, schoten: { m: [], a: [] }, laatst: null, uit: null })
/// schoten.m zijn de schoten van m, dus op de boten van a.
const gezonken = (s, w) => s.boten[w].filter(b => vakken(b).every(c => s.schoten[ander(w)].includes(c)))
export function zet(s, b, w) {
  if (!s) return false
  if (['schud', 'leg', 'klaar'].includes(b.wat)) {
    if (s.fase !== 'zetten' || s.klaar[w]) return b.wat === 'klaar' ? undefined : 'Je boten liggen al vast.'
    if (b.wat === 'schud') { s.boten[w] = schud(); return }
    if (b.wat === 'klaar') { s.klaar[w] = true; if (s.klaar.m && s.klaar.a) { s.fase = 'schieten'; s.beurt = s.eerst } return }
    const i = Number(b.i), oud = s.boten[w][i]; if (!oud) return false
    const v = b.v === true, nieuw = { n: oud.n, v, x: Math.min(Math.max(Math.round(Number(b.x)) || 0, 0), v ? MAAT - 1 : MAAT - oud.n), y: Math.min(Math.max(Math.round(Number(b.y)) || 0, 0), v ? MAAT - oud.n : MAAT - 1) }
    if (!vrij(nieuw, s.boten[w].filter((_, j) => j !== i))) return 'Daar ligt al een boot.'
    s.boten[w][i] = nieuw; return
  }
  if (b.wat === 'schiet') {
    const c = Number(b.vak); if (s.fase !== 'schieten' || !(Number.isInteger(c) && c >= 0 && c < MAAT * MAAT)) return false
    if (s.schoten[w].includes(c)) return
    if (s.beurt !== w) return 'Je bent nog niet aan de beurt.'
    const boot = s.boten[ander(w)].find(x => vakken(x).includes(c)); s.schoten[w].push(c)
    const weg = boot && vakken(boot).every(x => s.schoten[w].includes(x)); s.laatst = { w, vak: c, raak: !!boot, zonk: weg ? boot.n : 0 }
    if (weg && gezonken(s, ander(w)).length === BOTEN.length) { s.uit = w; s.fase = 'einde'; s.beurt = null } else if (!boot) s.beurt = ander(w)
    return
  }
  return false
}
export function voor(s, w) {
  if (!s) return null
  const o = ander(w), einde = s.fase === 'einde', raak = (van, op) => { const b = new Set(s.boten[op].flatMap(vakken)); return s.schoten[van].map(c => ({ c, raak: b.has(c) })) }
  return { fase: s.fase, beurt: s.beurt, klaar: s.klaar, uit: s.uit, laatst: s.laatst, nr: s.schoten.m.length + s.schoten.a.length, gezonken: { [w]: gezonken(s, w), [o]: gezonken(s, o) }, boten: s.boten[w], mijn: raak(w, o), hun: raak(o, w), weg: einde ? s.boten[o] : gezonken(s, o), over: { [w]: BOTEN.length - gezonken(s, w).length, [o]: BOTEN.length - gezonken(s, o).length } }
}
