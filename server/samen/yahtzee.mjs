// Yahtzee met zijn tweeën. De server gooit en telt, zodat niemand een handje kan helpen.
import crypto from 'node:crypto'
export const VAKKEN = ['een', 'twee', 'drie', 'vier', 'vijf', 'zes', 'drieg', 'vierg', 'full', 'klein', 'groot', 'yahtzee', 'kans']
const BOVEN = VAKKEN.slice(0, 6)
export const vijf = s => s.length === 5 && s.every(x => x === s[0] && x > 0)
const tel = s => s.reduce((n, x) => n + x, 0), meest = s => Math.max(...[1, 2, 3, 4, 5, 6].map(x => s.filter(y => y === x).length))
const reeks = (s, n) => [1, 2, 3, 4, 5, 6].some(v => v + n <= 7 && Array.from({ length: n }, (_, i) => v + i).every(x => s.includes(x)))
/// Yahtzee gegooid terwijl dat vak al vol is: een joker. Die telt in full house en de straten voor het volle aantal.
const joker = (s, blad) => vijf(s) && blad.yahtzee !== undefined
export function punten(vak, s, blad = {}) {
  const b = BOVEN.indexOf(vak); if (b >= 0) return s.filter(x => x === b + 1).length * (b + 1)
  const j = joker(s, blad)
  return { drieg: meest(s) >= 3 ? tel(s) : 0, vierg: meest(s) >= 4 ? tel(s) : 0, full: j || (meest(s) === 3 && new Set(s).size === 2) ? 25 : 0, klein: j || reeks(s, 4) ? 30 : 0, groot: j || reeks(s, 5) ? 40 : 0, yahtzee: vijf(s) ? 50 : 0, kans: tel(s) }[vak]
}
/// Met een joker moet eerst het vak bovenin van dat getal, als dat nog leeg is. Anders onderin, en pas daarna ergens bovenin een nul.
export function mogelijk(s, blad) {
  const leeg = VAKKEN.filter(v => blad[v] === undefined); if (!joker(s, blad)) return leeg
  const eigen = BOVEN[s[0] - 1]; if (leeg.includes(eigen)) return [eigen]
  const onder = leeg.filter(v => !BOVEN.includes(v)); return onder.length ? onder : leeg
}
export function totaal(blad) {
  const boven = BOVEN.reduce((n, v) => n + (blad[v] || 0), 0), bonus = boven >= 63 ? 35 : 0, onder = VAKKEN.slice(6).reduce((n, v) => n + (blad[v] || 0), 0)
  return { boven, bonus, onder, extra: blad.extra || 0, alles: boven + bonus + onder + (blad.extra || 0) }
}
export const nieuw = begint => ({ begint, beurt: begint, worp: 0, stenen: [0, 0, 0, 0, 0], vast: [false, false, false, false, false], blad: { m: {}, a: {} }, laatst: null, uit: null, op: Date.now() })
const ander = w => w === 'm' ? 'a' : 'm'
function vul(y, w, vak) {
  const blad = y.blad[w], p = punten(vak, y.stenen, blad)
  // Elke volgende Yahtzee geeft 100 extra, maar alleen als de eerste voor 50 is ingevuld en dus niet is doorgestreept.
  const extra = joker(y.stenen, blad) && blad.yahtzee === 50 ? 100 : 0; if (extra) blad.extra = (blad.extra || 0) + extra
  blad[vak] = p; y.laatst = { w, vak, punten: p, extra, stenen: [...y.stenen] }
  Object.assign(y, { beurt: ander(w), worp: 0, stenen: [0, 0, 0, 0, 0], vast: [false, false, false, false, false] })
  if (VAKKEN.every(v => y.blad.m[v] !== undefined && y.blad.a[v] !== undefined)) { const m = totaal(y.blad.m).alles, a = totaal(y.blad.a).alles; y.uit = m === a ? 'gelijk' : m > a ? 'm' : 'a'; y.beurt = null }
}
/// Geeft false of een zin terug als het niet mag.
export function zet(y, b, w, gooi = () => crypto.randomInt(6) + 1) {
  if (!y || y.uit) return false
  if (y.beurt !== w) return 'Je bent nog niet aan de beurt.'
  // De telefoon stuurt altijd alle vijf de stenen mee. Zo raakt er bij snel tikken niets kwijt.
  const heel = Array.isArray(b.alle) && b.alle.length === 5 ? b.alle.map(x => x === true) : null
  if (b.wat === 'vast' && heel) { if (b.worp !== y.worp || !y.worp || y.worp >= 3 || vijf(y.stenen)) return; y.vast = heel; return }
  if (b.wat === 'vast') { const i = Number(b.steen); if (!y.worp || y.worp >= 3 || !(i >= 0 && i < 5) || vijf(y.stenen)) return false; y.vast[i] = b.vast === true; return }
  if (b.wat === 'gooi') {
    if (Number.isInteger(b.worp) && b.worp !== y.worp) return // dubbel getikt
    if (y.worp >= 3) return 'Je hebt al drie keer gegooid. Kies een vak.'
    if (vijf(y.stenen)) return 'Yahtzee! Kies een vak.'
    if (heel && y.worp) y.vast = heel
    if (y.worp && y.vast.every(Boolean)) return 'Alle stenen liggen vast. Laat er een los of kies een vak.'
    y.stenen = y.stenen.map((s, i) => y.worp && y.vast[i] ? s : gooi()); y.worp++
    // Vijf dezelfde: de beurt is klaar. Het vak Yahtzee wordt meteen ingevuld als het nog leeg is.
    if (vijf(y.stenen)) { if (y.blad[w].yahtzee === undefined) vul(y, w, 'yahtzee'); else { y.worp = 3; y.vast = [true, true, true, true, true] } }
    // Na de laatste worp blijft te zien welke stenen bleven liggen.
    return
  }
  if (b.wat === 'kies') { if (!y.worp) return 'Gooi eerst.'; if (!VAKKEN.includes(b.vak) || !mogelijk(y.stenen, y.blad[w]).includes(b.vak)) return 'Dat vak kan nu niet.'; vul(y, w, b.vak); return }
  return false
}
export function voor(y, w) {
  if (!y) return null
  const mag = y.beurt === w && y.worp > 0 ? mogelijk(y.stenen, y.blad[w]) : []
  return { ...y, totaal: { m: totaal(y.blad.m), a: totaal(y.blad.a) }, kan: Object.fromEntries(mag.map(v => [v, punten(v, y.stenen, y.blad[w])])), klaarMetGooien: y.worp >= 3 || vijf(y.stenen) }
}
