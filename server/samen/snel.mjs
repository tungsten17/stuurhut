// Wie is sneller? Tien proefjes van een paar seconden, tegelijk op allebei de telefoons.
import crypto from 'node:crypto'
const r = n => crypto.randomInt(n), kies = l => l[r(l.length)], schud = l => { const a = [...l]; for (let i = a.length - 1; i > 0; i--) { const j = r(i + 1); [a[i], a[j]] = [a[j], a[i]] } return a }
const KLEUR = ['rood', 'blauw', 'groen', 'geel'], opties = (g, n = 9) => { const l = new Set([g]); while (l.size < 4) { const x = g + r(n * 2 + 1) - n; if (x > 0) l.add(x) } return schud([...l]) }
const PAREN = [['😺', '😸'], ['🍎', '🍅'], ['🌕', '🌝'], ['🐈', '🐕'], ['🔒', '🔓'], ['🙂', '🙃'], ['🍋', '🍐'], ['🚗', '🚙'], ['🕐', '🕑'], ['🐭', '🐹']]
export const PROEVEN = {
  reactie: () => ({ t: 'Wacht op groen', wacht: 1500 + r(3500) }), reken: () => { const keer = r(2), a = 3 + r(7), b = 3 + r(7), c = 12 + r(40), e = 11 + r(40), g = keer ? a * b : c + e; return { t: 'Reken uit', groot: keer ? `${a} × ${b}` : `${c} + ${e}`, opties: opties(g), goed: g } },
  kleur: () => { const [w, i] = schud(KLEUR); return { t: 'Welke kleur heeft de inkt?', groot: w.toUpperCase(), inkt: i, opties: schud(KLEUR), goed: i } }, tel: () => { const n = 4 + r(7), m = 5 + r(8); return { t: 'Hoeveel katten?', veld: schud([...Array(n).fill('🐈'), ...Array(m).fill(0).map(() => kies(['🐕', '🐇', '🦊', '🐿️']))]), opties: opties(n, 3), goed: n } },
  anders: () => { const [a, b] = schud(kies(PAREN)), i = r(25); return { t: 'Tik op de vreemde eend', rooster: Array.from({ length: 25 }, (_, j) => j === i ? b : a), goed: i } }, volgorde: () => ({ t: 'Tik van 1 tot en met 9', nummers: schud([1, 2, 3, 4, 5, 6, 7, 8, 9]) }),
  grootste: () => { const l = new Set(); const b = 100 + r(800); while (l.size < 6) l.add(b + r(90)); const k = schud([...l]); return { t: 'Tik op het grootste getal', opties: k, goed: Math.max(...k) } }, pijl: () => { const l = ['⬆️', '⬇️', '⬅️', '➡️'], i = r(4); return { t: 'Tik de andere kant op', groot: l[i], opties: l, goed: l[[1, 0, 3, 2][i]] } },
  tik: () => ({ t: 'Tik twintig keer', keer: 20 }), onthoud: () => { const g = String(10000 + r(90000)), l = new Set([g]); while (l.size < 4) { const a = [...g], i = r(4); if (r(2)) [a[i], a[i + 1]] = [a[i + 1], a[i]]; else a[i] = String((Number(a[i]) + 1 + r(8)) % 10 || 1); l.add(a.join('')) } return { t: 'Onthoud dit getal', toon: g, opties: schud([...l]), goed: g } },
}
export const begin = (w, b, nr) => ({ nr, begint: w, rondes: schud(Object.keys(PROEVEN)).map(soort => ({ soort, ...PROEVEN[soort]() })), i: 0, fase: 'wacht', klaar: {}, start: null, in: {}, punten: { m: 0, a: 0 }, log: [], record: { m: null, a: null }, uit: null })
export const UITERLIJK = 20e3
function sluit(s) {
  const { m, a } = s.in, t = x => x?.ok ? x.ms : Infinity, wie = t(m) === t(a) ? null : t(m) < t(a) ? 'm' : 'a'; if (wie) s.punten[wie]++
  s.log.push({ soort: s.rondes[s.i].soort, t: s.rondes[s.i].t, m: m || null, a: a || null, wie }); s.i++; s.in = {}; s.klaar = {}; s.start = null; s.fase = 'wacht'
  if (s.i >= s.rondes.length) { s.uit = s.punten.m === s.punten.a ? 'gelijk' : s.punten.m > s.punten.a ? 'm' : 'a'; s.fase = 'einde' }
}
export function tik(s, nu = Date.now()) { if (s.fase !== 'bezig' || nu < s.start + UITERLIJK) return false; sluit(s); return true }
export function zet(s, b, w, ctx) {
  const nu = ctx.nu(); if (Number(b.i) !== s.i) return
  if (b.wat === 'klaar') { if (s.fase !== 'wacht') return; s.klaar[w] = true; if (s.klaar.m && s.klaar.a) { s.fase = 'bezig'; s.start = nu + 3500; s.in = {} } return }
  if (b.wat !== 'af') return false
  if (tik(s, nu) || s.fase !== 'bezig' || s.in[w] || nu < s.start) return
  const t = Math.round(Number(b.ms)); if (!Number.isFinite(t) || t < 0) return false
  // Langer dan er echt verstreken is, of sneller dan een mens, kan niet.
  const ms = Math.min(Math.max(t, 90), UITERLIJK); s.in[w] = { ok: b.ok === true, ms }; if (b.ok === true && s.rondes[s.i].soort === 'reactie') s.record[w] = ms; if (s.in.m && s.in.a) sluit(s)
}
export const voor = (s, w, nu = Date.now()) => ({ nr: s.nr, uit: s.uit, fase: s.fase, i: s.i, n: s.rondes.length, klaar: s.klaar, punten: s.punten, log: s.log, in: { m: !!s.in.m, a: !!s.in.a }, proef: s.fase === 'bezig' ? s.rondes[s.i] : null, over: s.start ? s.start - nu : null })
export const beurt = (s, w) => !s.uit && (s.fase === 'wacht' ? !s.klaar[w] : !s.in[w])
export const info = s => ({ score: s.punten, reactie: s.record, goed: { m: s.log.filter(x => x.m?.ok).length, a: s.log.filter(x => x.a?.ok).length } })
