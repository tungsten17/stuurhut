// Waar op de kaart? Zes plekken, prik zo dicht mogelijk. De kaarten staan in web/kaarten.json.
import crypto from 'node:crypto'
const r = n => crypto.randomInt(n), schud = l => { const a = [...l]; for (let i = a.length - 1; i > 0; i--) { const j = r(i + 1); [a[i], a[j]] = [a[j], a[i]] } return a }
/// west, oost, noord, zuid, en hoe streng er geteld wordt in kilometers.
export const KAARTEN = { wereld: { n: 'De wereld', e: '🌍', schaal: 1800 }, europa: { n: 'Europa', e: '🏰', schaal: 450 }, nederland: { n: 'Nederland', e: '🇳🇱', schaal: 45 }, japan: { n: 'Japan', e: '🗾', schaal: 260 } }
const lees = t => t.trim().split('\n').map(x => { const [n, a, b] = x.split('|'); return { n, lat: Number(a), lon: Number(b) } })
export const PLEKKEN = {
  wereld: lees(`New York|40.71|-74.01
Los Angeles|34.05|-118.24
Rio de Janeiro|-22.91|-43.17
Buenos Aires|-34.60|-58.38
Kaapstad|-33.92|18.42
Caïro|30.04|31.24
Nairobi|-1.29|36.82
Moskou|55.76|37.62
Dubai|25.20|55.27
Mumbai|19.08|72.88
Bangkok|13.76|100.50
Singapore|1.35|103.82
Peking|39.90|116.41
Tokio|35.68|139.69
Seoul|37.57|126.98
Sydney|-33.87|151.21
Perth|-31.95|115.86
Auckland|-36.85|174.76
Mexico-Stad|19.43|-99.13
Lima|-12.05|-77.04
Machu Picchu|-13.16|-72.55
Havana|23.11|-82.37
Vancouver|49.28|-123.12
Chicago|41.88|-87.63
Miami|25.76|-80.19
Las Vegas|36.17|-115.14
Honolulu|21.31|-157.86
Anchorage|61.22|-149.90
Reykjavik|64.15|-21.94
Marrakesh|31.63|-7.98
Lagos|6.52|3.38
Jakarta|-6.21|106.85
Manila|14.60|120.98
Hanoi|21.03|105.85
Kathmandu|27.72|85.32
Taj Mahal|27.18|78.04
Istanbul|41.01|28.98
Paramaribo|5.85|-55.20
Willemstad|12.11|-68.93
Antananarivo|-18.88|47.51
Uluru|-25.34|131.04
Grand Canyon|36.11|-112.11
Niagarawatervallen|43.08|-79.07
Paaseiland|-27.11|-109.35
Galapagoseilanden|-0.75|-90.32
Mount Everest|27.99|86.93
De Kilimanjaro|-3.07|37.36
Petra|30.33|35.44
Angkor Wat|13.41|103.87
Bali|-8.41|115.19
Santiago de Chile|-33.45|-70.67
Nuuk|64.18|-51.69
Ulaanbaatar|47.89|106.91
Hongkong|22.32|114.17`),
  europa: lees(`Parijs|48.86|2.35
Londen|51.51|-0.13
Berlijn|52.52|13.41
Rome|41.90|12.50
Madrid|40.42|-3.70
Barcelona|41.39|2.17
Lissabon|38.72|-9.14
Porto|41.16|-8.63
Dublin|53.35|-6.26
Edinburgh|55.95|-3.19
Oslo|59.91|10.75
Bergen in Noorwegen|60.39|5.32
Stockholm|59.33|18.07
Kopenhagen|55.68|12.57
Helsinki|60.17|24.94
Tallinn|59.44|24.75
Riga|56.95|24.11
Vilnius|54.69|25.28
Warschau|52.23|21.01
Krakau|50.06|19.94
Praag|50.08|14.44
Wenen|48.21|16.37
Salzburg|47.81|13.04
Boedapest|47.50|19.04
Zagreb|45.81|15.98
Dubrovnik|42.65|18.09
Ljubljana|46.06|14.51
Belgrado|44.79|20.45
Sofia|42.70|23.32
Boekarest|44.43|26.10
Athene|37.98|23.73
Kreta|35.24|24.90
Venetië|45.44|12.32
Napels|40.85|14.27
Milaan|45.46|9.19
Sicilië|37.60|14.02
Zürich|47.37|8.54
Genève|46.20|6.14
München|48.14|11.58
Hamburg|53.55|9.99
Keulen|50.94|6.96
Brussel|50.85|4.35
Nice|43.70|7.27
Bordeaux|44.84|-0.58
Marseille|43.30|5.37
Mallorca|39.62|2.98
Sevilla|37.39|-5.98
Gibraltar|36.14|-5.35
Kiev|50.45|30.52
Tromsø|69.65|18.96`),
  nederland: lees(`Amsterdam|52.37|4.90
Rotterdam|51.92|4.48
Den Haag|52.08|4.31
Utrecht|52.09|5.12
Eindhoven|51.44|5.47
Groningen|53.22|6.57
Leeuwarden|53.20|5.80
Assen|52.99|6.56
Zwolle|52.51|6.09
Enschede|52.22|6.89
Arnhem|51.98|5.91
Nijmegen|51.84|5.86
Den Bosch|51.69|5.30
Breda|51.59|4.78
Tilburg|51.56|5.09
Maastricht|50.85|5.69
Venlo|51.37|6.17
Roermond|51.19|5.99
Middelburg|51.50|3.61
Vlissingen|51.44|3.57
Lelystad|52.52|5.47
Almere|52.35|5.26
Haarlem|52.38|4.64
Alkmaar|52.63|4.75
Den Helder|52.96|4.76
Texel|53.07|4.80
Terschelling|53.40|5.35
Schiermonnikoog|53.48|6.17
Hoorn|52.64|5.06
Enkhuizen|52.70|5.29
Amersfoort|52.16|5.39
Apeldoorn|52.21|5.97
Deventer|52.25|6.16
Emmen|52.79|6.90
Gouda|52.01|4.71
Leiden|52.16|4.49
Delft|52.01|4.36
Dordrecht|51.81|4.67
Kinderdijk|51.88|4.64
Giethoorn|52.74|6.08
Urk|52.66|5.60
Volendam|52.49|5.07
Zandvoort|52.37|4.53
De Efteling|51.65|5.05
Valkenburg|50.87|5.83
Winterswijk|51.97|6.72
Terneuzen|51.34|3.83
Sneek|53.03|5.66
Delfzijl|53.33|6.92`),
  japan: lees(`Tokio|35.68|139.69
Osaka|34.69|135.50
Kyoto|35.01|135.77
Nara|34.69|135.80
Hiroshima|34.39|132.46
Nagasaki|32.75|129.88
Fukuoka|33.59|130.40
Sapporo|43.06|141.35
Hakodate|41.77|140.73
Sendai|38.27|140.87
Nagoya|35.18|136.91
Kobe|34.69|135.20
Yokohama|35.44|139.64
Kanazawa|36.56|136.66
Takayama|36.15|137.25
Shirakawa-go|36.26|136.91
De berg Fuji|35.36|138.73
Hakone|35.23|139.11
Nikko|36.75|139.60
Nagano|36.65|138.18
Matsumoto|36.24|137.97
Niigata|37.90|139.02
Kagoshima|31.60|130.56
Kumamoto|32.80|130.71
Beppu|33.28|131.49
Matsuyama|33.84|132.77
Takamatsu|34.34|134.05
Himeji|34.82|134.69
Miyajima|34.30|132.32
Okayama|34.66|133.93
Kamakura|35.32|139.55
Aomori|40.82|140.75
Akita|39.72|140.10
Kusatsu|36.62|138.60
Koyasan|34.21|135.59
Naoshima|34.46|133.99
Yakushima|30.34|130.51
Wakkanai|45.42|141.67
Shizuoka|34.98|138.38
Izumo|35.37|132.75`),
}
export const RONDES = 6
export function afstand(a, b) { const g = Math.PI / 180, x = Math.sin((b.lat - a.lat) * g / 2) ** 2 + Math.cos(a.lat * g) * Math.cos(b.lat * g) * Math.sin((b.lon - a.lon) * g / 2) ** 2; return 12742 * Math.asin(Math.min(Math.sqrt(x), 1)) }
export const waard = (km, kaart) => Math.round(1000 * Math.exp(-km / KAARTEN[kaart].schaal))
export const begin = (w, b, nr) => { const kaart = KAARTEN[b.kaart] ? b.kaart : 'wereld'; return { nr, begint: w, kaart, plekken: schud(PLEKKEN[kaart]).slice(0, RONDES), prik: { m: [], a: [] }, uit: null } }
const som = (s, w) => (s.prik[w] || []).reduce((n, x) => n + x.p, 0)
export function zet(s, b, w) {
  if (b.wat !== 'prik') return false
  const l = s.prik[w], lat = Number(b.lat), lon = Number(b.lon); if (Number(b.i) !== l.length || l.length >= RONDES) return; if (!(Math.abs(lat) <= 90 && Math.abs(lon) <= 180)) return false
  const km = afstand({ lat, lon }, s.plekken[l.length]); l.push({ lat, lon, km: Math.round(km * 10) / 10, p: waard(km, s.kaart) })
  if (s.prik.m.length === RONDES && s.prik.a.length === RONDES) { const m = som(s, 'm'), a = som(s, 'a'); s.uit = m === a ? 'gelijk' : m > a ? 'm' : 'a' }
}
export function voor(s, w) { const l = s.prik[w] || [], o = w === 'm' ? 'a' : 'm', i = l.length; return { nr: s.nr, kaart: s.kaart, titel: KAARTEN[s.kaart].n, uit: s.uit, n: RONDES, i, naam: s.plekken[i]?.n || null, klaar: s.plekken.slice(0, s.uit ? RONDES : i).map((p, j) => ({ ...p, [w]: l[j], ...(s.prik[o][j] ? { [o]: s.prik[o][j] } : {}) })), ander: s.prik[o].length, punten: { [w]: som(s, w), [o]: s.uit ? som(s, o) : null } } }
export const beurt = (s, w) => !s.uit && (s.prik[w]?.length ?? 9) < RONDES
export const info = s => ({ score: { m: som(s, 'm'), a: som(s, 'a') }, kaart: s.kaart, km: { m: Math.min(...s.prik.m.map(x => x.km)), a: Math.min(...s.prik.a.map(x => x.km)) } })
