// Vier op een rij, zeven breed en zes hoog. In de gemene variant heb je één bom: die haalt de bovenste schijf uit een kolom.
const ander = w => w === 'm' ? 'a' : 'm', W = 7, H = 6
export const begin = (w, b, nr) => ({ nr, begint: w, beurt: w, gemeen: b.gemeen === true, bord: Array(W * H).fill(null), bom: { m: 1, a: 1 }, zetten: { m: 0, a: 0 }, laatst: null, lijn: null, richting: null, uit: null })
/// Zoekt vier op een rij vanaf een vakje. Vakje 0 is linksboven.
function lijn(bord, c) {
  const x = c % W, y = Math.floor(c / W), wie = bord[c]
  for (const [n, dx, dy] of [['plat', 1, 0], ['recht', 0, 1], ['schuin', 1, 1], ['schuin', 1, -1]]) {
    const rij = [c]; for (const r of [1, -1]) for (let i = 1; i < 7; i++) { const a = x + dx * i * r, b = y + dy * i * r; if (a < 0 || a >= W || b < 0 || b >= H || bord[b * W + a] !== wie) break; rij.push(b * W + a) }
    if (rij.length >= 4) return [n, rij]
  }
  return null
}
const top = (bord, k) => { for (let y = 0; y < H; y++) if (bord[y * W + k]) return y; return H }
export function zet(s, b, w) {
  if (!['zet', 'bom'].includes(b.wat)) return false
  if (s.beurt !== w) return 'Je bent nog niet aan de beurt.'
  const k = Number(b.kolom); if (!Number.isInteger(k) || k < 0 || k >= W) return false
  const t = top(s.bord, k)
  if (b.wat === 'bom') {
    if (!s.gemeen || !s.bom[w]) return 'Je bom is op.'
    if (t === H) return 'Hier ligt nog niets om op te blazen.'
    s.bord[t * W + k] = null; s.bom[w]--; s.laatst = { w, bom: true, vak: t * W + k }; s.beurt = ander(w); return
  }
  if (t === 0) return 'Die kolom is vol.'
  const c = (t - 1) * W + k; s.bord[c] = w; s.zetten[w]++; s.laatst = { w, vak: c }
  const l = lijn(s.bord, c); if (l) { s.richting = l[0]; s.lijn = l[1]; s.uit = w } else if (s.bord.every(Boolean)) s.uit = 'gelijk'
  s.beurt = s.uit ? null : ander(w)
}
export const voor = s => s, beurt = (s, w) => s.beurt === w
export const info = s => ({ zetten: s.zetten, richting: s.richting, lang: s.lijn?.length || 0, gemeen: s.gemeen, bom: s.bom, vol: s.bord.filter(Boolean).length })
