// Spelregels die de site en de server allebei gebruiken. Zo zie je meteen of iets mag.
/// Cijferstenen: kleur, getal en a of b. Jokers heten j1 en j2.
export const kleur = t => t[0] === 'j' ? null : t[0], getal = t => t[0] === 'j' ? 0 : parseInt(t.slice(1), 10)
/// Is dit een goede set? Dan krijg je hem op volgorde terug, met wat hij waard is.
export function rummiset(l) {
  const j = l.filter(t => t[0] === 'j'), e = l.filter(t => t[0] !== 'j'); if (l.length < 3 || !e.length || new Set(l).size !== l.length) return null
  const g = getal(e[0]); if (l.length <= 4 && e.every(t => getal(t) === g) && new Set(e.map(kleur)).size === e.length) return { soort: 'groep', l: [...e].sort(), waarde: g * l.length, ...(j.length ? { l: [...e, ...j] } : {}) }
  if (l.length > 13 || !e.every(t => kleur(t) === kleur(e[0])) || new Set(e.map(getal)).size !== e.length) return null
  const s = [...e].sort((a, b) => getal(a) - getal(b)), over = [...j], uit = [s[0]]
  for (let i = 1; i < s.length; i++) { for (let n = getal(s[i - 1]) + 1; n < getal(s[i]); n++) { if (!over.length) return null; uit.push(over.pop()) } uit.push(s[i]) }
  let laag = getal(s[0]), hoog = getal(s.at(-1)); while (over.length) { if (hoog < 13) { uit.push(over.pop()); hoog++ } else if (laag > 1) { uit.unshift(over.pop()); laag-- } else return null }
  return { soort: 'rij', l: uit, waarde: (laag + hoog) * (hoog - laag + 1) / 2 }
}
export const handwaarde = l => l.reduce((n, t) => n + (t[0] === 'j' ? 30 : getal(t)), 0)

/// Woordleggen: elf bij elf.
export const L = 11, MID = 60, WAARD = { a: 1, b: 3, c: 5, d: 2, e: 1, f: 4, g: 3, h: 4, i: 1, j: 4, k: 3, l: 3, m: 3, n: 1, o: 1, p: 3, r: 2, s: 2, t: 2, u: 4, v: 4, w: 5, z: 4, x: 8, y: 8, q: 10 }
const kwart = { 0: '3w', 3: '2l', 5: '3w', 12: '2w', 16: '3l', 24: '2w', 33: '2l', 36: '3l', 48: '2l', 55: '3w', 58: '2l' }
/// Het bord is aan alle kanten gespiegeld.
export const BONUS = (() => { const b = Array(L * L).fill(''); for (let y = 0; y < L; y++) for (let x = 0; x < L; x++) { const a = Math.min(x, L - 1 - x), c = Math.min(y, L - 1 - y); b[y * L + x] = kwart[c * L + a] ?? kwart[a * L + c] ?? '' } b[MID] = '2w'; return b })()
/// bord: per vakje null of { l, b } (b is een blanco). leg: [{ i, l, b }]. Geeft de woorden met punten, of een tekst als het niet mag.
export function woordzet(bord, leg) {
  if (!leg.length) return 'Leg eerst letters neer.'
  const v = new Set(leg.map(x => x.i)); if (v.size !== leg.length || leg.some(x => x.i < 0 || x.i >= L * L || bord[x.i])) return 'Daar ligt al iets.'
  const rij = new Set(leg.map(x => Math.floor(x.i / L))), kol = new Set(leg.map(x => x.i % L)); if (rij.size > 1 && kol.size > 1) return 'Leg je letters in één rechte lijn.'
  const nu = [...bord]; for (const x of leg) nu[x.i] = { l: x.l, b: !!x.b, nieuw: true }
  const buur = (i, d) => { const x = i % L + d[0], y = Math.floor(i / L) + d[1]; return x < 0 || y < 0 || x >= L || y >= L ? null : y * L + x }
  const woord = (i, d) => { let s = i, n; while ((n = buur(s, [-d[0], -d[1]])) !== null && nu[n]) s = n; const l = [s]; while ((n = buur(l.at(-1), d)) !== null && nu[n]) l.push(n); return l }
  const hoofd = rij.size === 1 && (leg.length > 1 || woord(leg[0].i, [1, 0]).length > 1) ? [1, 0] : [0, 1], dwars = hoofd[0] ? [0, 1] : [1, 0], lijn = woord(leg[0].i, hoofd)
  if (!leg.every(x => lijn.includes(x.i))) return 'Er zit een gat in je woord.'
  const leeg = bord.every(x => !x); if (leeg ? !v.has(MID) : ![lijn, ...leg.map(x => woord(x.i, dwars))].some(l => l.some(i => !v.has(i)))) return leeg ? 'Het eerste woord gaat over het midden.' : 'Je woord moet vastzitten aan wat er al ligt.'
  const lijnen = [lijn, ...leg.map(x => woord(x.i, dwars))].filter(l => l.length > 1); if (!lijnen.length) return 'Een woord heeft minstens twee letters.'
  const woorden = lijnen.map(l => { let p = 0, keer = 1; for (const i of l) { const t = nu[i], w = t.b ? 0 : WAARD[t.l], bon = t.nieuw ? BONUS[i] : ''; p += w * (bon === '2l' ? 2 : bon === '3l' ? 3 : 1); keer *= bon === '2w' ? 2 : bon === '3w' ? 3 : 1 } return { w: l.map(i => nu[i].l).join(''), p: p * keer } })
  const alles = leg.length === 7 ? 30 : 0; return { woorden, alles, punten: woorden.reduce((n, x) => n + x.p, 0) + alles }
}
