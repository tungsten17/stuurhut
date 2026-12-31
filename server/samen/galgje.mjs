// Galgje, maar dan met een kat: bij elke foute letter sluipt hij dichter naar de vis.
export const FOUTEN = 9
export const woorden = {
  Dieren: ['schildpad', 'nijlpaard', 'eekhoorn', 'stokstaartje', 'pinguïn', 'vogelbekdier', 'luipaard', 'zeepaardje', 'kameleon', 'vleermuis', 'ijsbeer', 'olifant', 'giraffe', 'dolfijn', 'wasbeer', 'neushoorn', 'papegaai', 'lieveheersbeestje'],
  Eten: ['stroopwafel', 'bitterbal', 'oliebol', 'pannenkoek', 'spaghetti', 'champignon', 'avocado', 'appeltaart', 'gehaktbal', 'aardbei', 'kroket', 'chocoladetaart', 'sinaasappel', 'hagelslag', 'poffertjes', 'boerenkool', 'knoflook', 'tompouce'],
  'In huis': ['stofzuiger', 'koelkast', 'afstandsbediening', 'schemerlamp', 'wasmachine', 'boekenkast', 'krabpaal', 'dekbed', 'waterkoker', 'gordijnrail', 'broodrooster', 'sleutelbos', 'paraplu', 'wekker', 'strijkijzer', 'kattenbak'],
  Reizen: ['vliegveld', 'paspoort', 'kampeerplaats', 'wandelschoenen', 'vuurtoren', 'zonnebrand', 'bergtop', 'handbagage', 'reisgids', 'treinkaartje', 'jetlag', 'souvenir', 'hangmat', 'strandstoel', 'kersenbloesem', 'sushirestaurant'],
  Beroepen: ['brandweerman', 'tandarts', 'goochelaar', 'loodgieter', 'dierenarts', 'schoorsteenveger', 'piloot', 'bakker', 'boswachter', 'detective', 'kapper', 'vuurtorenwachter', 'postbode', 'imker'],
  Hobby: ['haaknaald', 'borduren', 'breiwerk', 'bolletje wol', 'gitaar', 'puzzelstukje', 'schaakbord', 'tekentafel', 'bordspel', 'fotograaf', 'moestuin', 'verzameling', 'escaperoom', 'pubquiz'],
  Winter: ['vuurwerk', 'sneeuwpop', 'kerstboom', 'schaatsbaan', 'chocolademelk', 'wollen sokken', 'ijspegel', 'nieuwjaarsduik', 'open haard', 'handschoenen', 'erwtensoep', 'champagne'],
}
export const plat = t => String(t).normalize('NFD').replace(/\p{M}/gu, '').toLowerCase()
export function goedWoord(t) { const w = String(t || '').trim().replace(/\s+/g, ' ').toLowerCase(); return /^[a-z]+(?:[ '-][a-z]+)*$/.test(plat(w)) && plat(w).replace(/[^a-z]/g, '').length >= 3 && w.length <= 28 ? w : '' }
export const stukjes = w => [...w.normalize('NFC')]
export const fouten = g => g.letters.filter(l => !plat(g.woord).includes(l.l)).length
export const af = g => fouten(g) >= FOUTEN ? 'verloren' : [...plat(g.woord)].every(c => !/[a-z]/.test(c) || g.letters.some(l => l.l === c)) ? 'gewonnen' : null
