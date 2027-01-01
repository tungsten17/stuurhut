// Boter, kaas en eieren. In de gemene variant heb je er nooit meer dan drie: je oudste verdwijnt bij de vierde.
const LIJNEN = [[0, 1, 2], [3, 4, 5], [6, 7, 8], [0, 3, 6], [1, 4, 7], [2, 5, 8], [0, 4, 8], [2, 4, 6]], ander = w => w === 'm' ? 'a' : 'm'
export const begin = (w, gemeen, nr = 0) => ({ nr: nr + 1, begint: w, beurt: w, gemeen: gemeen === true, bord: Array(9).fill(null), zetten: { m: [], a: [] }, lijn: null, uit: null, op: Date.now() })
export function zet(s, b, w) {
  if (!s || s.uit || b.nr !== s.nr) return
  if (b.wat !== 'zet') return false
  if (s.beurt !== w) return 'Je bent nog niet aan de beurt.'
  const v = Number(b.vak); if (!(Number.isInteger(v) && v >= 0 && v < 9)) return false
  if (s.bord[v]) return 'Dat vakje is al bezet.'
  const l = s.zetten[w]; if (s.gemeen && l.length >= 3) s.bord[l.shift()] = null
  s.bord[v] = w; l.push(v); const rij = LIJNEN.find(r => r.every(c => s.bord[c] === w))
  if (rij) { s.lijn = rij; s.uit = w; s.beurt = null } else if (s.bord.every(Boolean) || s.zetten.m.length + s.zetten.a.length > 200) { s.uit = 'gelijk'; s.beurt = null } else s.beurt = ander(w)
}
export const voor = s => s ? { ...s, weg: s.gemeen && s.beurt && s.zetten[s.beurt].length >= 3 ? s.zetten[s.beurt][0] : null } : null
