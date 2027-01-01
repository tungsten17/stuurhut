// Woordduel: allebei hetzelfde woord van vijf letters, zes pogingen. Je ziet van de ander alleen de kleuren.
import crypto from 'node:crypto'
export const LENGTE = 5, KEREN = 6
export const woorden = [...new Set(`appel avond adres actie agent album alarm angst arena armen banaan bezem blaas blauw blank bloem bloed bloot boter boven brand brood bruid bruin buurt beest beeld beker beton bever bizon bloes bocht boete borst bosje bravo breed brief broek broer bus buik cacao cadet campe cello chaos chips cirkel clown conga crime dadel dansen datum deken derde dienst dokter donut draad draai draak dragen drank droog droom drukte duwen dwerg eiland eerst eigen einde elfde email enkel ergens ernst etage extra fabel feest fiets films flets flink fluit forel forse foto's fraai framboos frank fruit gang gebak gebed gebit geest geluk genot getal gevel gezin gids glans glimp goed golf graaf graan graag grens groei groen groep groet grond groot haast hagel hamer handel haring haven hemel herfst heuvel hobby hoest honing honds hotel huisje humor ieder ijsje index inkt insect jacht japan jasje jeans jongen juist kaart kabel kachel kamer kanon kapper karton kasteel kater kegel kelder kerst keten keuze kikker kilte klaar klacht klank klant kleed klein kleur klimt klink kloof klomp kluis kneus knoop koala koers koets kogel komma konijn koord koper koran korst korte kraag kraai kraan krant kreet krijt kroeg kroon kruid kruik kruis kubus kudde laars laden laken lampje later laten leeuw lente lepel lever licht liefde liggen lijst linde links liter loket lucht lunch maand maken maart mager magie markt match meter melk meloen mening metro model moeder molen motor mosel mossel muren naald nacht nagel natte negen neven nicht noten ober oever olijf onder onzin oogst ouder orkest oranje opera orgel otter paard paars panda panty papa parel parade park paste patat pauze pedaal peper perzik piano pilot pinda plaat plaats plank plant plein poort potje prijs prins prooi proost proef puber puree quiz radar radio ramen regen reden reiger rente ridder robot roken roman ronde rozen rugzak ruzie sabel salon salto sauna schaap schat schep schip schub sfeer shirt slaap slang sleep sleutel slimme sloep sloot smaak smeer snaar snack sneeuw snoep snoer soep sokken spaan speer spelen spier spijt spook spoor sport staal staart staat start steen stier stift stoel stoep stoer stoom storm strak stuur suiker super sushi taart tafel tante tegel tempo tenor thuis tijger titel toast toets token tomaat toren touch traan trein trede troef trots truck tulp tunnel twaalf twijg uitje varen vacht vader veder velden venus verf veulen vijver villa vinger viool visje vlees vlieg vloer vlucht vogel voeten volle vork vraag vrede vriend vroeg vrouw vuist wagen water wafel wandel warme weide wekker welke wereld werk wezel wijzer winde winkel winst witte wolk wonder worst woord wraak wrede zacht zadel zalm zebra zeker zeven zicht zilver zomer zonde zwaan zwaar zwart zweet zwerm`.split(/\s+/))].filter(w => /^[a-z]{5}$/.test(w) && !['campe', 'klimt', 'flets', 'honds', 'klink', 'kilte', 'paste', 'touch', 'token', 'koran', 'venus', 'veder', 'pilot', 'kneus', 'cadet', 'conga', 'crime', 'frank', 'japan', 'schub', 'mosel', 'films', 'noten', 'neven', 'deken'].slice(0, 23).includes(w))
/// 2 = op zijn plek, 1 = zit erin, 0 = niet. Dubbele letters tellen zo vaak als ze in het woord zitten.
export function kleur(gok, woord) {
  const uit = Array(LENGTE).fill(0), over = {}
  for (let i = 0; i < LENGTE; i++) if (gok[i] === woord[i]) uit[i] = 2; else over[woord[i]] = (over[woord[i]] || 0) + 1
  for (let i = 0; i < LENGTE; i++) if (!uit[i] && over[gok[i]] > 0) { uit[i] = 1; over[gok[i]]-- }
  return uit
}
export const af = (s, w) => s.pog[w].includes(s.woord) || s.pog[w].length >= KEREN
const keer = (s, w) => s.pog[w].includes(s.woord) ? s.pog[w].length : KEREN + 1
export function begin(oud, nr = 0) { const l = woorden.filter(w => !oud.includes(w)), k = l.length ? l : woorden; return { nr: nr + 1, woord: k[crypto.randomInt(k.length)], pog: { m: [], a: [] }, uit: null } }
export function zet(s, b, w) {
  if (!s || s.uit || b.nr !== s.nr) return false
  if (af(s, w)) return 'Jij bent klaar. Nu de ander nog.'
  const t = String(b.woord || '').toLowerCase(); if (!/^[a-z]{5}$/.test(t)) return 'Een woord van vijf letters, zonder streepjes.'
  if (s.pog[w].includes(t)) return 'Dat woord had je al.'
  s.pog[w].push(t); if (af(s, 'm') && af(s, 'a')) { const m = keer(s, 'm'), a = keer(s, 'a'); s.uit = m === a ? 'gelijk' : m < a ? 'm' : 'a' }
}
export function voor(s, w) {
  if (!s) return null
  const o = w === 'm' ? 'a' : 'm', rij = (p, letters) => s.pog[p].map(t => ({ t: letters ? t : null, k: kleur(t, s.woord) }))
  return { nr: s.nr, keren: KEREN, mijn: rij(w, true), hun: rij(o, !!s.uit), klaar: af(s, w), hunklaar: af(s, o), uit: s.uit, verder: !!s.verder?.[w], hunverder: !!s.verder?.[o], woord: af(s, w) ? s.woord : null }
}
