// Wie is het: 24 zelfbedachte gezichten, om de beurt één vraag. De server antwoordt, dus smoezen heeft geen zin.
import crypto from 'node:crypto'
const rijen = `Bram|m|bruin|kort||bril|baard||||||1
Fleur|v|blond|lang|||||oorbel|blauw||||2
Koos|m|grijs|kaal||bril||snor||||sjaal||1
Noor|v|zwart|krul|||||oorbel||||lach|3
Teun|m|rood|kort|pet|||||blauw|sproet||lach|1
Saar|v|rood|staart||||||blauw|sproet||lach|1
Omar|m|zwart|kort|||baard|snor|||||lach|3
Greet|v|grijs|krul||bril|||oorbel|blauw||sjaal||1
Joris|m|blond|lang|muts||baard|||blauw||||2
Lotte|v|bruin|staart||bril|||||sproet|||2
Henk|m|grijs|kort|hoed|||snor||blauw||||1
Yara|v|zwart|lang|||||||||lach|4
Sjoerd|m|blond|kort||bril|||||sproet|sjaal||1
Ivy|v|zwart|kort|hoed|bril|||oorbel||||lach|3
Ravi|m|zwart|krul||||snor||||sjaal||3
Tess|v|blond|kort|muts|||||blauw|||lach|2
Dirk|m|rood|kaal|||baard|||||||1
Mila|v|bruin|krul|||||oorbel|blauw|sproet|sjaal||2
Kees|m|bruin|kaal|pet|bril|||||||lach|2
Zoë|v|rood|lang|hoed||||oorbel|||sjaal||1
Milan|m|bruin|krul|||baard||oorbel|blauw||||4
Roos|v|grijs|lang||bril||||||||2
Abel|m|zwart|kaal|||baard|snor|oorbel||||lach|4
Puck|v|blond|krul|pet||||||sproet|sjaal|lach|3`
const WAT = { pet: 'hoed', muts: 'hoed', hoed: 'hoed', blauw: 'ogen' }
export const gezichten = rijen.split('\n').map((r, id) => { const [naam, g, kleur, haar, ...meer] = r.split('|').filter(Boolean), huid = Number(meer.pop()); return { id, naam, g, kleur, haar, huid, ...Object.fromEntries(meer.map(v => [WAT[v] || v, v])) } })
const V = (id, tekst, test) => ({ id, tekst, test })
export const VRAGEN = [V('man', 'een man', g => g.g === 'm'), V('vrouw', 'een vrouw', g => g.g === 'v'), V('zwart', 'zwart haar', g => g.haar !== 'kaal' && g.kleur === 'zwart'), V('bruin', 'bruin haar', g => g.haar !== 'kaal' && g.kleur === 'bruin'), V('blond', 'blond haar', g => g.haar !== 'kaal' && g.kleur === 'blond'), V('rood', 'rood haar', g => g.haar !== 'kaal' && g.kleur === 'rood'), V('grijs', 'grijs haar', g => g.haar !== 'kaal' && g.kleur === 'grijs'), V('kaal', 'een kaal hoofd', g => g.haar === 'kaal'), V('krul', 'krullen', g => g.haar === 'krul'), V('lang', 'lang los haar', g => g.haar === 'lang'), V('hoed', 'iets op het hoofd', g => !!g.hoed), V('bril', 'een bril', g => !!g.bril), V('baard', 'een baard', g => !!g.baard), V('snor', 'een snor', g => !!g.snor), V('oorbel', 'oorbellen', g => !!g.oorbel), V('ogen', 'blauwe ogen', g => !!g.ogen), V('sproet', 'sproeten', g => !!g.sproet), V('sjaal', 'een sjaal', g => !!g.sjaal), V('lach', 'een lach', g => !!g.lach)]
const ander = w => w === 'm' ? 'a' : 'm', heel = (l, n) => [...new Set((Array.isArray(l) ? l : []).map(Number).filter(i => Number.isInteger(i) && i >= 0 && i < n))]
export function begin(w, nr = 0) { const m = crypto.randomInt(24), a = (m + 1 + crypto.randomInt(23)) % 24; return { nr: nr + 1, begint: w, beurt: w, fase: 'vraag', geheim: { m, a }, om: { m: [], a: [] }, vragen: { m: [], a: [] }, laatst: null, uit: null, op: Date.now() } }
export function zet(s, b, w) {
  if (!s || s.uit || b.nr !== s.nr) return
  if (s.beurt !== w) return 'Je bent nog niet aan de beurt.'
  const o = ander(w)
  if (b.wat === 'vraag') { if (s.fase !== 'vraag') return; const v = VRAGEN.find(v => v.id === b.vraag); if (!v) return false; const ja = v.test(gezichten[s.geheim[o]]); s.vragen[w].push({ v: v.id, ja }); s.laatst = { w, vraag: v.id, ja }; s.fase = 'klap'; return }
  if (b.wat === 'om') { s.om[w] = heel(b.om, 24); return }
  if (b.wat === 'klaar') { if (s.fase !== 'klap') return; s.om[w] = heel(b.om, 24); s.fase = 'vraag'; s.beurt = o; return }
  if (b.wat === 'gok') {
    const g = Number(b.gezicht); if (s.fase !== 'vraag') return 'Klap eerst je gezichten om.'; if (!gezichten[g]) return false
    const goed = g === s.geheim[o]; s.laatst = { w, gok: g, goed }; if (goed) { s.uit = w; s.beurt = null; return }
    s.om[w] = [...new Set([...s.om[w], g])]; s.beurt = o; return
  }
  return false
}
/// Je ziet je eigen geheime gezicht. Dat van de ander pas als het spel uit is.
export const voor = (s, w) => s ? { ...s, geheim: s.uit ? s.geheim : ['m', 'a'].includes(w) ? { [w]: s.geheim[w] } : {} } : null
/// Per vraag op welke gezichten het antwoord ja is. Verandert nooit.
export const vast = { gezichten, vragen: VRAGEN.map(v => ({ id: v.id, tekst: v.tekst, ja: gezichten.filter(v.test).map(g => g.id) })) }
