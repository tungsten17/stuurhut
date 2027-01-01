// Wie kent wie: de een kiest wat bij hem of haar past, de ander raadt wat dat was.
import crypto from 'node:crypto'
import { extra } from './kentvragen.mjs'
export const RONDES = 10
export const vragen = [
  ['Een vrije zaterdag begint met', ['Uitslapen', 'Een wandeling', 'Koffie en niets', 'Meteen iets doen']],
  ['De ideale vakantie', ['Een grote stad', 'Zee en strand', 'De bergen', 'Rondreis met de auto']],
  ['Een miljoen gewonnen. Als eerste', ['Een huis kopen', 'Op wereldreis', 'Alles sparen', 'Stoppen met werken']],
  ['Het lekkerste ontbijt', ['Brood met beleg', 'Yoghurt met fruit', 'Een warm ei', 'Ontbijt is niet nodig']],
  ['Dit mag nooit op een pizza', ['Ananas', 'Ansjovis', 'Olijven', 'Alles mag']],
  ['De ergste huishoudklus', ['Badkamer poetsen', 'Strijken', 'De kattenbak', 'Afwassen']],
  ['Alleen thuis op een avond', ['Serie kijken', 'Gamen', 'Lezen of haken', 'Vroeg naar bed']],
  ['De beste superkracht', ['Vliegen', 'Onzichtbaar zijn', 'Gedachten lezen', 'Terug in de tijd']],
  ['Het irritantste in de trein', ['Hard bellen', 'Voeten op de bank', 'Stinkend eten', 'Vertraging']],
  ['Snoepen in de avond', ['Chips', 'Chocola', 'Drop', 'Kaas en worst']],
  ['Het liefste seizoen', ['Lente', 'Zomer', 'Herfst', 'Winter']],
  ['Het fijnste weer', ['Dertig graden', 'Fris en zonnig', 'Sneeuw', 'Regen tegen het raam']],
  ['Zou nooit durven', ['Parachutespringen', 'Zingen voor een zaal', 'Een slang vasthouden', 'Alles durven']],
  ['Een spin in de slaapkamer', ['Rustig buiten zetten', 'Gillen', 'De ander roepen', 'Verhuizen']],
  ['Het leukste cadeau', ['Iets zelfgemaakts', 'Een dagje weg', 'Iets technisch', 'Geld']],
  ['Op een feestje te vinden', ['In de keuken', 'Op de dansvloer', 'Bij de hapjes', 'Al onderweg naar huis']],
  ['De telefoon is vooral voor', ['Berichten', 'Filmpjes', 'Nieuws', 'Spelletjes']],
  ['Een film kiezen we op', ['Het cijfer', 'De acteurs', 'De poster', 'Wat de ander wil']],
  ['Liefst kijken naar', ['Een komedie', 'Een thriller', 'Een tekenfilm', 'Een documentaire']],
  ['Ruzie? Dan het liefst', ['Meteen uitpraten', 'Eerst afkoelen', 'Een grapje maken', 'Doen of er niets was']],
  ['Dit gaat als eerste mee bij brand', ['De katten', 'De telefoon', 'Fotoboeken', 'De laptop']],
  ['Het meest gemist op reis', ['De katten', 'Het eigen bed', 'De eigen keuken', 'Helemaal niets']],
  ['Wat drinken we op het terras?', ['Bier', 'Wijn', 'Iets fris', 'Koffie of thee']],
  ['Aan zee', ['Zwemmen', 'In de zon liggen', 'Wandelen', 'Bij de strandtent zitten']],
  ['Een verrassing is', ['Altijd leuk', 'Leuk als het klein is', 'Liever niet', 'Eng']],
  ['Hoe laat is te laat om te bellen?', ['Na acht uur', 'Na negen uur', 'Na tien uur', 'Bellen is altijd te laat']],
  ['Cijfer voor de eigen kookkunst', ['Een vijf', 'Een zes', 'Een acht', 'Een tien']],
  ['Cijfer voor de eigen zangkunst', ['Een drie', 'Een zes', 'Een acht', 'Alleen onder de douche']],
  ['In een restaurant', ['Altijd hetzelfde', 'Iets nieuws proberen', 'Wat de ander kiest', 'Eerst een uur twijfelen']],
  ['Het mooiste beroep om te proberen', ['Piloot', 'Kok', 'Dierenarts', 'Filmster']],
  ['Hoe vaak is een stapel was oké?', ['Nooit', 'Eén dag', 'Een week', 'Welke stapel?']],
  ['Een rij bij de kassa', ['Netjes wachten', 'Steeds wisselen', 'De zelfscan', 'Morgen terugkomen']],
  ['Het toilet: het rolletje hangt', ['Over de voorkant', 'Achterlangs', 'Los op de grond', 'Maakt niet uit']],
  ['De verwarming mag op', ['Achttien graden', 'Negentien en een trui', 'Twintig graden', 'Eenentwintig of meer']],
  ['Een dag zonder internet is', ['Heerlijk', 'Even wennen', 'Vreselijk', 'Onmogelijk']],
  ['Naar welk tijdperk met een tijdmachine?', ['De oude Romeinen', 'De jaren tachtig', 'Honderd jaar vooruit', 'Vorige week']],
  ['Het eerste in Japan', ['Sushi eten', 'Een tempel zien', 'De snelle trein', 'Een kattencafé']],
  ['Souvenir van vakantie', ['Een magneet', 'Iets lekkers', 'Kleding', 'Alleen foto’s']],
  ['De beste plek in huis', ['De bank', 'Het bed', 'De keuken', 'De douche']],
  ['In de auto', ['Zelf rijden', 'Muziek uitkiezen', 'Kaartlezen', 'Slapen']],
  ['Bij een enge film', ['Gewoon kijken', 'Door de vingers', 'Achter een kussen', 'Uitzetten']],
  ['Naar de sportschool', ['Graag', 'Met tegenzin', 'Alleen in januari', 'Wat is dat?']],
  ['Dit ruikt het lekkerst', ['Vers brood', 'Gemaaid gras', 'Koffie', 'Een schone kat']],
  ['Koffie of thee?', ['Koffie', 'Thee', 'Allebei', 'Geen van beide']],
  ['Zoet of hartig?', ['Zoet', 'Hartig', 'Eerst hartig, dan zoet', 'Eerst zoet, dan hartig']],
  ['De wekker gaat', ['Er meteen uit', 'Eén keer snoozen', 'Vijf keer snoozen', 'Was allang wakker']],
  ['Een groepsapp met 200 berichten', ['Alles lezen', 'Alleen de laatste', 'Meteen wegvegen', 'Dempen voor een jaar']],
  ['Het lekkerste van de afhaal', ['Sushi', 'Patat', 'Pizza', 'Indiaas of Thais']],
  ['Koken met wat er nog ligt', ['Leuk', 'Alleen met een recept', 'Liever bestellen', 'Een boterham dus']],
  ['Ziek op de bank. Dan graag', ['Verzorgd worden', 'Met rust gelaten', 'Soep', 'Medelijden']],
  ['De beste kattennaam', ['Iets deftigs', 'Iets om te eten', 'Een mensennaam', 'Iets uit een film']],
  ['Later als we oud zijn', ['Een huisje aan zee', 'In de stad blijven', 'Veel reizen', 'Twintig katten']],
  ['Het langst bezig met', ['Douchen', 'Kleren kiezen', 'Sleutels zoeken', 'De telefoon']],
  ['Een onbekend nummer belt', ['Opnemen', 'Laten gaan', 'Eerst opzoeken', 'De ander laten opnemen']],
  ['Bij een spelletje', ['Winnen moet', 'Gezelligheid telt', 'De regels bewaken', 'Een beetje vals spelen']],
  ['Het mooiste dier na de kat', ['Hond', 'Olifant', 'Uil', 'Otter']],
  ['Muziek bij het schoonmaken', ['Heel hard', 'Zachtjes', 'Een podcast', 'Stilte']],
  ['Boodschappen doen', ['Met een lijstje', 'Op gevoel', 'Laten bezorgen', 'Met honger, dus te veel']],
  ['Dansen op een bruiloft', ['Als eerste', 'Na twee glazen', 'Alleen de langzame', 'Nooit']],
  ['Wat doen we met de laatste koekjes?', ['Eerlijk delen', 'Stiekem opeten', 'Aan de ander geven', 'Ze liggen er nooit lang genoeg']],
  ['Het eerste wat iemand opvalt', ['De ogen', 'De lach', 'De stem', 'De schoenen']],
  ['Hoe lang duurt even snel douchen?', ['Drie minuten', 'Tien minuten', 'Een kwartier', 'Tot het water koud is']],
  ['Een talent erbij', ['Piano spelen', 'Tien talen spreken', 'Prachtig tekenen', 'Overal kunnen slapen']],
  ['Kerst vieren', ['Groot met familie', 'Klein met z’n tweeën', 'In een warm land', 'Kerst mag worden overgeslagen']],
  ...extra,
]
const ander = w => w === 'm' ? 'a' : 'm'
function vraag(oud) { const over = vragen.map((_, i) => i).filter(i => !oud.includes(i)), l = over.length ? over : vragen.map((_, i) => i); return l[crypto.randomInt(l.length)] }
function ronde(s, oud) { Object.assign(s, { nr: s.nr + 1, ronde: s.ronde + 1, over: s.ronde ? ander(s.over) : s.over, vraag: vraag(oud), eigen: null, gok: null, fase: 'kies' }); return s.vraag }
/// oud is de lijst met vragen die jullie laatst nog hadden.
export function begin(w, oud, nr = 0) { const s = { nr, ronde: 0, over: w, punten: { m: 0, a: 0 }, uit: null }; oud.unshift(ronde(s, oud)); return s }
export function zet(s, b, w, oud) {
  if (!s) return false
  if (b.nr !== s.nr) return
  if (b.wat === 'kies') {
    const i = Number(b.i); if (s.fase !== 'kies' || !(Number.isInteger(i) && i >= 0 && i < 4)) return false
    if (w === s.over) s.eigen = i; else s.gok = i
    if (s.eigen !== null && s.gok !== null) { if (s.eigen === s.gok) s.punten[ander(s.over)]++; s.fase = 'uitslag' }
    return
  }
  if (b.wat === 'volgende') {
    if (s.fase !== 'uitslag') return
    if (s.ronde >= RONDES) { s.fase = 'einde'; s.uit = s.punten.m === s.punten.a ? 'gelijk' : s.punten.m > s.punten.a ? 'm' : 'a'; return }
    oud.unshift(ronde(s, oud)); oud.length = Math.min(oud.length, 200); return
  }
  return false
}
export function voor(s, w) {
  if (!s) return null
  const open = s.fase !== 'kies', [v, o] = vragen[s.vraag], mijn = w === s.over ? s.eigen : s.gok
  return { nr: s.nr, ronde: s.ronde, rondes: RONDES, over: s.over, vraag: v, opties: o, fase: s.fase, punten: s.punten, uit: s.uit, mijn, klaar: (w === s.over ? s.gok : s.eigen) !== null, eigen: open ? s.eigen : null, gok: open ? s.gok : null }
}
