// Codewoorden, met z'n tweeën tegen het spel. Ieder ziet een andere sleutel. Vind samen alle vijftien agenten.
import crypto from 'node:crypto'
import { plat } from './galgje.mjs'
const ander = w => w === 'm' ? 'a' : 'm', schud = l => { const a = [...l]; for (let i = a.length - 1; i > 0; i--) { const j = crypto.randomInt(i + 1); [a[i], a[j]] = [a[j], a[i]] } return a }
export const WOORDEN = [...new Set(`appel bank blad bloem boog boom boot bord bril broek brood brug bal bed beer been berg beurs bijl bliksem bloed boek bom bot brand brief bron buis bus cel cirkel clown dak dans das deken detective deur diamant dief dokter doos dorp draad draak drop druif duif duik dwerg echo eend ei eiland eik engel enkel erwt ezel fabriek feest fee film fles fluit foto frituur gang garage gas geest gips gitaar glas goud graf grens griep haak haan haar hak hamer hand hart haven heks helm hert hoed hof hond honing hoofd hoorn hotel huid ijs inkt jacht jas juf jurk kaars kaart kaas kam kameel kamer kanaal kanon kasteel kat keel kelder kerk kers ketting keuken kiwi klok kluis knie knoop koe koffer koffie kok kolom komeet koning konijn kooi kop koper kraan krab krant krijt kroon kruis kruk kus kwal laars lamp land laser leeuw lepel lift lijn lijm lip long loper lucht maag maan maat magneet markt mars masker mast matroos melk meter microscoop mier mijn minuut mol molen mond motor muis muur museum naald nacht nagel net neus ninja noot octopus oester olie olifant oog oor oorlog orkaan oven paard paddenstoel paleis palm pan papier paraplu park parel pas peer pen peper piano pijl pil piloot pinguïn piraat pistool pit plaat planeet plank plant pleister poort pop post prins prijs punt put raam race raket ratel regen reus riem ring robot roer rok roos rots rug rugzak saus school schaak schaal schaduw schip schoen schort slang sleutel slot sneeuw snor soep sok spiegel spijker spin spion spook sport staart stam station steen stempel ster stier stof stoel storm straat strand strop stroom suiker tak tand tank tas taxi telefoon tent theater thee tijger toets toilet tomaat toren touw trein trommel tulp vak vampier veer vel verband verf vinger vis vlag vleermuis vlek vlinder vloer voet vogel vork vos vulkaan vuur wafel wal wand wapen was web wekker wereld wesp wiel wind winkel wolf wolk wortel zaag zak zand zee zeep zegel zeil zoen zon zout zwaard zwaan zwembad`.split(' '))]
const SLEUTEL = [...Array(3).fill('gg'), ...Array(5).fill('gn'), 'gx', ...Array(5).fill('ng'), 'xg', 'xx', 'xn', 'nx', ...Array(7).fill('nn')]
export const BEURTEN = { makkelijk: 11, gewoon: 9, moeilijk: 7 }
export function begin(w, b, nr, ctx, oud = []) { const over = BEURTEN[b.niveau] || 9, k = schud(SLEUTEL), vers = schud(WOORDEN).slice(0, 25); return { nr, begint: w, niveau: BEURTEN[b.niveau] ? b.niveau : 'gewoon', woorden: vers, sleutel: { m: k.map(x => x[0]), a: k.map(x => x[1]) }, gevonden: {}, mis: { m: [], a: [] }, gever: w, fase: 'hint', hint: null, goed: 0, over, start: over, log: [], fouten: 0, top: 0, laatst: null, uit: null } }
const rest = (s, w) => s.sleutel[w].filter((x, i) => x === 'g' && !s.gevonden[i]).length
function wissel(s) { s.hint = null; s.goed = 0; s.fase = 'hint'; s.over--; if (s.over <= 0) { s.uit = 'verloren'; s.hoe = 'tijd'; return } s.gever = ander(s.gever); if (!rest(s, s.gever)) s.gever = ander(s.gever) }
export function zet(s, b, w, ctx) {
  const rader = ander(s.gever)
  if (b.wat === 'hint') {
    if (s.fase !== 'hint' || w !== s.gever) return 'Jij geeft nu geen hint.'
    const t = ctx.tekst(b.woord, 24), n = Number(b.n); if (!t || !Number.isInteger(n) || n < 1 || n > 9) return false
    if (/\s/.test(t)) return 'Eén woord, niet meer.'
    const p = plat(t); if (s.woorden.some((x, i) => !s.gevonden[i] && (plat(x) === p || (plat(x).length > 3 && p.includes(plat(x))) || (p.length > 3 && plat(x).includes(p))))) return 'Dat woord ligt op tafel, of zit er te dicht op.'
    s.hint = { t, n, w }; s.goed = 0; s.fase = 'raad'; s.log.unshift({ w, t, n, goed: 0 }); return
  }
  if (s.fase !== 'raad' || w !== rader) return b.wat === 'raad' || b.wat === 'klaar' ? 'Jij bent nu niet aan het raden.' : false
  if (b.wat === 'klaar') { if (!s.goed) return 'Raad er eerst minstens één.'; s.laatst = { wat: 'klaar' }; wissel(s); return }
  if (b.wat !== 'raad') return false
  const i = Number(b.i); if (!Number.isInteger(i) || i < 0 || i > 24 || s.gevonden[i] || s.mis[w].includes(i)) return
  const k = s.sleutel[s.gever][i]; s.laatst = { wat: k, i, w }
  if (k === 'x') { s.uit = 'verloren'; s.hoe = 'moord'; s.boef = i; return }
  if (k === 'n') { s.mis[w].push(i); s.fouten++; wissel(s); return }
  s.gevonden[i] = w; s.goed++; s.log[0].goed = s.goed; s.top = Math.max(s.top, s.goed)
  if (Object.keys(s.gevonden).length === 15) { s.uit = 'samen'; return }
  if (!rest(s, s.gever)) wissel(s)
}
export const voor = (s, w) => ({ ...s, sleutel: s.uit ? s.sleutel : { [w]: s.sleutel[w] }, rest: { m: rest(s, 'm'), a: rest(s, 'a') } })
export const beurt = (s, w) => !s.uit && (s.fase === 'hint' ? s.gever === w : s.gever !== w)
export const info = s => ({ over: s.over, fouten: s.fouten, top: s.top, niveau: s.niveau, gevonden: Object.keys(s.gevonden).length, hoe: s.hoe })
