// Memory met jullie eigen filmposters, recepten of katten. Wie een paar vindt, mag nog een keer.
import crypto from 'node:crypto'
const ander = w => w === 'm' ? 'a' : 'm', schud = l => { const a = [...l]; for (let i = a.length - 1; i > 0; i--) { const j = crypto.randomInt(i + 1); [a[i], a[j]] = [a[j], a[i]] } return a }
export const THEMAS = ['films', 'recepten', 'katten']
const KATTEN = [['😺', 'Blij'], ['😹', 'Lachen'], ['😻', 'Verliefd'], ['😼', 'Sluw'], ['😽', 'Kusje'], ['🙀', 'Schrik'], ['😿', 'Verdriet'], ['😾', 'Boos'], ['🐈', 'Loopt'], ['🐈‍⬛', 'Zwart'], ['🐾', 'Pootjes'], ['🐟', 'Vis'], ['🧶', 'Wol'], ['🐭', 'Muis'], ['🥛', 'Melk'], ['📦', 'Doos']]
export function begin(w, b, nr, ctx) {
  const thema = THEMAS.includes(b.thema) ? b.thema : 'katten', paren = [12, 15, 18].includes(Number(b.paren)) ? Number(b.paren) : 12, uniek = l => [...new Map(l.map(x => [x.id, x])).values()]
  let l = thema === 'films' ? uniek(ctx.films()).map(f => ({ id: f.id, t: f.titel })) : thema === 'recepten' ? uniek(ctx.recepten()).map(r => ({ id: r.id, v: r.v, t: r.naam })) : KATTEN.map(([e, t]) => ({ e, t }))
  let echt = thema, n = paren; if (l.length < 8) { l = KATTEN.map(([e, t]) => ({ e, t })); echt = 'katten' } n = Math.min(n, l.length)
  const plaatjes = schud(l).slice(0, n); return { nr, begint: w, beurt: w, thema: echt, plaatjes, kaart: schud([...plaatjes.keys(), ...plaatjes.keys()]), weg: {}, open: [], zet: 0, raak: null, paren: { m: 0, a: 0 }, reeks: { m: 0, a: 0 }, nu: 0, gezien: {}, geheugen: { m: 0, a: 0 }, uit: null }
}
export function zet(s, b, w) {
  if (b.wat !== 'draai') return false
  if (s.beurt !== w) return 'Je bent nog niet aan de beurt.'
  const i = Number(b.i); if (!Number.isInteger(i) || i < 0 || i >= s.kaart.length || s.weg[i]) return false
  if (s.open.length === 2) s.open = []
  if (s.open.includes(i)) return
  s.open.push(i); s.zet++; s.raak = null; if (s.open.length < 2) return
  const [x, y] = s.open
  if (s.kaart[x] === s.kaart[y]) {
    s.weg[x] = s.weg[y] = w; s.paren[w]++; s.nu++; s.reeks[w] = Math.max(s.reeks[w], s.nu); s.raak = true; s.open = []; s.net = [x, y]
    if (s.paren.m + s.paren.a === s.plaatjes.length) { s.uit = s.paren.m === s.paren.a ? 'gelijk' : s.paren.m > s.paren.a ? 'm' : 'a'; s.beurt = null }
  } else { s.raak = false; s.nu = 0; s.net = null; s.beurt = ander(w) }
}
/// Dichte kaarten gaan nooit mee naar de telefoon. Valsspelen kan dus niet.
export const voor = s => ({ ...s, gezien: undefined, kaart: s.kaart.map((k, i) => s.weg[i] || s.open.includes(i) ? k : null), plaatjes: s.plaatjes.map((p, k) => s.kaart.some((x, i) => x === k && (s.weg[i] || s.open.includes(i))) ? p : null) })
export const beurt = (s, w) => s.beurt === w
export const info = s => ({ paren: s.paren, reeks: s.reeks, totaal: s.plaatjes.length, thema: s.thema })
