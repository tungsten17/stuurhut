// Bom onschadelijk maken. De een ziet de bom, de ander heeft het handboek. Het handboek is elk spel anders, dus uit je hoofd leren heeft geen zin.
import crypto from 'node:crypto'
const ander = w => w === 'm' ? 'a' : 'm', r = n => crypto.randomInt(n), kies = l => l[r(l.length)], schud = l => { const a = [...l]; for (let i = a.length - 1; i > 0; i--) { const j = r(i + 1); [a[i], a[j]] = [a[j], a[i]] } return a }
export const NIVEAU = { makkelijk: { n: 3, tijd: 300e3 }, gewoon: { n: 4, tijd: 270e3 }, moeilijk: { n: 5, tijd: 240e3 } }
export const FOUTEN = 3
const DRAAD = ['rood', 'blauw', 'geel', 'wit', 'zwart'], SYM = [...'☾★☂♞⚓♫⚡❄✿☎✂⚑☯♣⌛✈☕⚖♨⚙'], LICHT = ['rood', 'blauw', 'geel', 'groen'], OPDRUK = ['STOP', 'HOUD', 'DRUK', 'NEE'], LIJKT = ['weer', 'meer', 'veer', 'leer', 'zeer', 'teer', 'beer', 'peer', 'heer', 'keer', 'eer', 'sfeer'], RANG = ['eerste', 'tweede', 'derde', 'vierde', 'laatste']
const DEN = { rood: 'rode', blauw: 'blauwe', geel: 'gele', wit: 'witte', zwart: 'zwarte' }, tel = (l, k) => l.filter(x => x === k).length
const REGELS = [
  () => { const k = kies(DRAAD); return [`Is er geen enkele ${DEN[k]} draad?`, d => !tel(d.draden, k)] }, () => { const k = kies(DRAAD); return [`Zijn er precies twee ${DEN[k]} draden?`, d => tel(d.draden, k) === 2] }, () => { const k = kies(DRAAD); return [`Is de laatste draad ${k}?`, d => d.draden[4] === k] },
  () => { const [a, b] = schud(DRAAD); return [`Is er meer ${a} dan ${b}?`, d => tel(d.draden, a) > tel(d.draden, b)] }, () => ['Is de eerste draad dezelfde kleur als de laatste?', d => d.draden[0] === d.draden[4]], () => ['Eindigt het serienummer op een even cijfer?', d => Number(d.serie.at(-1)) % 2 === 0], () => ['Zitten er meer dan twee batterijen in?', d => d.batterij > 2], () => ['Zijn er drie of meer draden met dezelfde kleur?', d => DRAAD.some(k => tel(d.draden, k) >= 3)],
]
const maak = {
  draden(s) { const draden = Array.from({ length: 5 }, () => kies(DRAAD)), d = { draden, serie: s.serie, batterij: s.batterij }, regels = schud(REGELS).slice(0, 4).map(f => f()), doe = regels.map(() => r(5)), anders = r(5), i = regels.findIndex(x => x[1](d)); return { bom: { draden }, boek: { regels: regels.map((x, j) => [x[0], `Knip de ${RANG[doe[j]]}.`]), anders: `Anders: knip de ${RANG[anders]}.` }, goed: i < 0 ? anders : doe[i] } },
  symbolen() { for (;;) { const p = schud(SYM), kol = [p.slice(0, 6), schud([...p.slice(3, 6), ...p.slice(6, 9)]), schud([...p.slice(0, 2), ...p.slice(7, 11)])], k = kies(kol), vier = schud(k).slice(0, 4); if (kol.filter(c => vier.every(x => c.includes(x))).length === 1) return { bom: { symbolen: vier }, boek: { kolommen: kol }, goed: k.filter(x => vier.includes(x)) } } },
  knop() { const kleur = kies(LICHT), woord = kies(OPDRUK), tabel = LICHT.map(() => OPDRUK.map(() => r(10))); return { bom: { kleur, woord }, boek: { kleuren: LICHT, woorden: OPDRUK, tabel }, goed: String(tabel[LICHT.indexOf(kleur)][OPDRUK.indexOf(woord)]) } },
  woord() { const l = schud(LIJKT).slice(0, 10), c = schud(Array.from({ length: 900 }, (_, i) => String(100 + i))).slice(0, 10), i = r(10); return { bom: { woord: l[i] }, boek: { codes: l.map((w, j) => [w, c[j]]) }, goed: c[i] } },
  licht() { const reeks = Array.from({ length: 4 }, () => kies(LICHT)), tabel = [0, 1, 2].map(() => { const l = schud(LICHT); return l }); return { bom: { reeks }, boek: { kleuren: LICHT, tabel }, goed: null } },
}
export function begin(w, b, nr) {
  const niveau = NIVEAU[b.niveau] ? b.niveau : 'makkelijk', s = { nr, begint: w, knipper: w, niveau, fase: 'klaar', serie: `${kies([...'ABCDEFGHJKLMNPRSTVWXZ'])}${kies([...'ABCDEFGHJKLMNPRSTVWXZ'])}${r(10)}${r(10)}${r(10)}`, batterij: 1 + r(4), tijd: NIVEAU[niveau].tijd, tot: null, fouten: 0, uit: null, laatst: null }
  s.modules = schud(Object.keys(maak)).slice(0, NIVEAU[niveau].n).map(soort => ({ soort, af: false, ...maak[soort](s) })); return s
}
const klok = ms => { const t = Math.max(Math.ceil(ms / 1000), 0); return `${Math.floor(t / 60)}:${String(t % 60).padStart(2, '0')}` }
export function tik(s, nu = Date.now()) { if (s.fase !== 'bezig' || s.uit || nu < s.tot) return false; s.uit = 'verloren'; s.hoe = 'tijd'; s.rest = 0; s.fase = 'einde'; return true }
export function zet(s, b, w, ctx) {
  const nu = ctx.nu(); if (b.wat === 'start') { if (s.fase !== 'klaar') return; s.fase = 'bezig'; s.tot = nu + s.tijd; return }
  if (b.wat !== 'zet') return false
  if (tik(s, nu) || s.fase !== 'bezig') return
  if (w !== s.knipper) return 'Jij hebt het handboek. Handen af van de bom.'
  const m = s.modules[Number(b.i)]; if (!m || m.af) return
  let goed = false; const over = s.tot - nu
  if (m.soort === 'draden') goed = Number(b.antw) === m.goed
  // De klok op de telefoon loopt soms een tel achter.
  else if (m.soort === 'knop') goed = [-900, 0, 900].some(x => klok(over + x).includes(m.goed))
  else if (m.soort === 'woord') goed = String(b.antw) === m.goed
  else { const l = Array.isArray(b.antw) ? b.antw.map(String) : [], juist = m.soort === 'symbolen' ? m.goed : m.bom.reeks.map(k => m.boek.tabel[Math.min(s.fouten, 2)][m.boek.kleuren.indexOf(k)]); goed = l.length === juist.length && l.every((x, i) => x === juist[i]) }
  s.laatst = { i: Number(b.i), goed, n: (s.laatst?.n || 0) + 1 }; if (goed) m.af = true; else s.fouten++
  if (s.fouten >= FOUTEN) { s.uit = 'verloren'; s.hoe = 'fouten' } else if (s.modules.every(x => x.af)) s.uit = 'samen'
  if (s.uit) { s.rest = Math.max(over, 0); s.fase = 'einde' }
}
export function voor(s, w, nu = Date.now()) { const k = w === s.knipper, alles = !!s.uit; return { nr: s.nr, knipper: s.knipper, niveau: s.niveau, fase: s.fase, serie: k || alles ? s.serie : null, batterij: k || alles ? s.batterij : null, tijd: s.tijd, over: s.fase === 'bezig' ? Math.max(s.tot - nu, 0) : s.fase === 'einde' ? s.rest : s.tijd, fouten: s.fouten, hoe: s.hoe, uit: s.uit, laatst: s.laatst, modules: s.fase === 'klaar' ? s.modules.map(() => null) : s.modules.map(m => ({ soort: m.soort, af: m.af, bom: k || alles ? m.bom : null, boek: !k || alles ? m.boek : null })) } }
export const beurt = s => !s.uit
export const info = s => ({ rest: Math.round((s.rest || 0) / 1000), fouten: s.fouten, niveau: s.niveau, hoe: s.hoe, knipper: { m: s.knipper === 'm', a: s.knipper === 'a' } })
