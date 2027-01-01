// Het kattenpaspoort: dezelfde regels als in HomeHub.
export const GEWOON = [['Inenting', 12], ['Ontwormen', 3], ['Vlooienmiddel', 1], ['Controle dierenarts', 12]]
const tot = (a, b) => Math.round((Date.parse(b + 'T12:00:00Z') - Date.parse(a + 'T12:00:00Z')) / 864e5)
/// Een maand na 31 januari is 28 februari, niet 3 maart.
export function erbij(d, maanden) { const [j, m, g] = d.split('-').map(Number), x = new Date(Date.UTC(j, m - 1 + maanden, 1)), laatst = new Date(Date.UTC(x.getUTCFullYear(), x.getUTCMonth() + 1, 0)).getUTCDate(); x.setUTCDate(Math.min(g, laatst)); return x.toISOString().slice(0, 10) }
export function leeftijd(geboren, vandaag) { if (!geboren) return ''; const [a, b, c] = geboren.split('-').map(Number), [x, y, z] = vandaag.split('-').map(Number), m = (x - a) * 12 + y - b - (z < c ? 1 : 0); return m < 0 ? '' : m < 12 ? m === 1 ? '1 maand' : `${m} maanden` : `${Math.floor(m / 12)} jaar` }
/// Meer dan een tiende eraf of erbij in drie maanden is de moeite van een belletje waard.
export function alarm(k) {
  const l = k.gewichten, n = l.at(-1), v = n && l.findLast(g => { const d = tot(g.op, n.op); return d > 20 && d < 120 }); if (!v) return ''
  const x = (n.kilo - v.kilo) / v.kilo; return Math.abs(x) < .1 ? '' : `${k.naam} is ${Math.round(Math.abs(x) * 100)}% ${x < 0 ? 'lichter' : 'zwaarder'} dan op ${v.op.split('-').reverse().map(Number).join('-')}. Overleg dit met de dierenarts.`
}
export function zet(katten, b, { id, tekst, isDag, dag, weg }) {
  const k = katten.find(k => k.id === b.id)
  if (b.wat === 'bewaar') {
    const naam = tekst(b.naam, 40); if (!naam) return 'Hoe heet de kat?'
    if (!k && katten.length >= 20) return 'Twintig katten is het maximum. Ook in het echt.'
    const v = { naam, chip: tekst(b.chip, 40), paspoort: tekst(b.paspoort, 40), geboren: isDag(b.geboren) && b.geboren <= dag ? b.geboren : '', ras: tekst(b.ras, 60), notitie: tekst(b.notitie, 1000), verzekeraar: tekst(b.verzekeraar, 40), polis: tekst(b.polis, 40), papieren: Array.isArray(b.papieren) ? b.papieren.filter(Number.isInteger).slice(0, 50) : k?.papieren || [] }
    if (v.chip && !/^[\d ]{9,24}$/.test(v.chip)) return 'Een chipnummer bestaat uit cijfers, meestal vijftien.'
    if (k) Object.assign(k, v); else katten.push({ id: id(), ...v, gewichten: [], zorg: [], foto: 0, pdf: null }); return
  }
  if (!k) return false
  if (b.wat === 'weg') { weg(k, 'jpg'); weg(k, 'pdf'); katten.splice(katten.indexOf(k), 1); return }
  if (b.wat === 'pdfweg') { weg(k, 'pdf'); k.pdf = null; return }
  if (b.wat === 'gewicht') { const kilo = Number(String(b.kilo).replace(',', '.')), op = isDag(b.op) ? b.op : dag; if (!(kilo > .05 && kilo < 30)) return 'Vul het gewicht in kilo’s in, zoals 4,3.'; if (op > dag) return 'Die dag moet nog komen.'; k.gewichten = [...k.gewichten.filter(g => g.op !== op), { op, kilo: Math.round(kilo * 100) / 100 }].sort((x, y) => x.op.localeCompare(y.op)).slice(-200); return }
  if (b.wat === 'gewichtweg') { k.gewichten = k.gewichten.filter(g => g.op !== b.op); return }
  if (b.wat === 'zorg') {
    const naam = tekst(b.naam, 60), laatst = isDag(b.laatst) ? b.laatst : dag, maanden = Math.min(Math.max(Math.round(Number(b.maanden)) || 12, 1), 60); if (!naam) return 'Waar gaat het om?'; if (laatst > dag) return 'Vul in wanneer het voor het laatst is gebeurd.'
    const z = k.zorg.find(z => z.id === b.zorg) || k.zorg.find(z => z.naam.toLowerCase() === naam.toLowerCase()); if (z) Object.assign(z, { naam, laatst, maanden }); else if (k.zorg.length < 30) k.zorg.push({ id: id(), naam, laatst, maanden }); return
  }
  if (b.wat === 'zorgweg') { k.zorg = k.zorg.filter(z => z.id !== b.zorg); return }
  return false
}
export const voor = (katten, vandaag) => katten.map(k => ({ ...k, leeftijd: leeftijd(k.geboren, vandaag), alarm: alarm(k), zorg: k.zorg.map(z => { const op = erbij(z.laatst, z.maanden); return { ...z, op, nog: tot(vandaag, op) } }).sort((a, b) => a.op.localeCompare(b.op)) }))
