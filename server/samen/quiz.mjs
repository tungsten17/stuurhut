// De quiz: vier antwoorden, allebei op je eigen telefoon. Goed is twee punten, en wie het eerst goed heeft krijgt er een bij.
// Filmquiz: vragen over films uit de eigen verzameling. Muziekquiz: echte nummers van Spotify op de JBL Bar.
import crypto from 'node:crypto'
export const RONDES = 10, TIJD = { film: 40000, muziek: 45000 }
const kies = l => l[crypto.randomInt(l.length)]
export const hussel = l => { const u = [...l]; for (let i = u.length - 1; i > 0; i--) { const j = crypto.randomInt(i + 1); [u[i], u[j]] = [u[j], u[i]] } return u }
const plat = t => String(t || '').normalize('NFD').replace(/\p{M}/gu, '').toLowerCase().replace(/[^\p{L}\p{N}]+/gu, ' ').trim()
/// Zet het goede antwoord tussen drie andere. Geeft null als er te weinig keus is.
export function opties(goed, rest) {
  const uit = [], al = new Set([plat(goed)]); for (const r of hussel(rest)) { const p = plat(r); if (!p || al.has(p)) continue; al.add(p); uit.push(r); if (uit.length === 3) break }
  if (uit.length < 3) return null; const o = hussel([goed, ...uit]); return { o, goed: o.indexOf(goed) }
}

// MARK: Spel
export const begin = (soort, w, eig = {}, nr = 0) => ({ soort, nr, ronde: 0, punten: { m: 0, a: 0 }, ant: {}, erbij: null, uit: null, fase: 'wacht', vraag: null, door: w, ...eig })
export function stel(s, vraag, t) { Object.assign(s, { nr: s.nr + 1, ronde: s.ronde + 1, vraag, ant: {}, erbij: null, fase: 'vraag', start: t }) }
const uitslag = s => { const { goed } = s.vraag, raak = ['m', 'a'].filter(w => s.ant[w]?.i === goed).sort((x, y) => s.ant[x].t - s.ant[y].t); s.erbij = { m: 0, a: 0 }; raak.forEach((w, i) => { s.erbij[w] = i ? 2 : 3 }); for (const w of ['m', 'a']) s.punten[w] += s.erbij[w]; s.fase = 'uitslag' }
export function antwoord(s, w, i, t) {
  if (s.fase !== 'vraag' || s.ant[w] || !(Number.isInteger(i) && i >= 0 && i < 4)) return
  s.ant[w] = { i, t: t - s.start }; if (s.ant.m && s.ant.a) uitslag(s)
}
/// Is de tijd om, dan telt wie nog niets koos niet mee.
export function tijd(s, t) { if (s?.fase !== 'vraag' || t < s.start + TIJD[s.soort]) return false; uitslag(s); return true }
export function klaar(s) { s.fase = 'einde'; s.uit = s.punten.m === s.punten.a ? 'gelijk' : s.punten.m > s.punten.a ? 'm' : 'a' }
export function voor(s, w, t) {
  if (!s) return null
  const open = ['uitslag', 'einde'].includes(s.fase), v = s.vraag, o = w === 'm' ? 'a' : 'm'
  return { soort: s.soort, nr: s.nr, ronde: s.ronde, rondes: RONDES, fase: s.fase, mis: s.mis || null, lijst: s.lijst, lijstnaam: s.lijstnaam, punten: s.punten, erbij: s.erbij, uit: s.uit, tijd: TIJD[s.soort], over: s.fase === 'vraag' ? Math.max(s.start + TIJD[s.soort] - t, 0) : null,
    vraag: v ? { v: v.v, tekst: v.tekst || '', beeld: !!v.beeld, scherp: open, o: v.o, goed: open ? v.goed : null, meer: open ? v.meer || '' : '' } : null, mijn: s.ant[w]?.i ?? null, hun: open ? s.ant[o]?.i ?? null : null, klaar: !!s.ant[o] }
}

// MARK: Films
const maskeer = (t, titel) => { let u = String(t || ''); for (const w of String(titel).split(/[^\p{L}\p{N}]+/u).filter(x => x.length > 3)) u = u.replace(new RegExp(`(?<![\\p{L}\\p{N}])${w}(?![\\p{L}\\p{N}])`, 'giu'), '…'); return u.length > 330 ? u.slice(0, u.lastIndexOf(' ', 330)) + '…' : u }
/// Maakt een vraag. oud zijn de films die net aan de beurt waren.
export function filmvraag(films, oud = []) {
  const l = films.filter(f => !oud.includes(f.id)), bak = l.length ? l : films, titels = films.map(f => f.titel), soorten = hussel(['foto', 'foto', 'tekst', 'tekst', 'jaar', 'acteur'])
  for (let n = 0; n < 60; n++) {
    const f = kies(bak), soort = soorten[n % soorten.length], meer = `${f.titel}${f.jaar ? ` (${f.jaar})` : ''}`; let v = null
    if (soort === 'foto') { v = opties(f.titel, titels); if (v) v = { ...v, v: 'Welke film is dit?', beeld: f.id } }
    if (soort === 'tekst' && (f.tekst || '').length > 60) { v = opties(f.titel, titels); if (v) v = { ...v, v: 'Over welke film gaat dit?', tekst: maskeer(f.tekst, f.titel) } }
    if (soort === 'jaar' && f.jaar) { const nu = new Date().getFullYear(), dicht = [-9, -7, -5, -4, -3, -2, 2, 3, 4, 5, 7, 9].map(x => f.jaar + x).filter(j => j <= nu); v = opties(String(f.jaar), dicht.map(String)); if (v) { const goed = v.o[v.goed]; v.o.sort(); v = { ...v, goed: v.o.indexOf(goed), v: `Uit welk jaar komt ${f.titel}?` } } }
    if (soort === 'acteur' && f.spelers?.length >= 2) { v = opties(f.titel, films.filter(x => !x.spelers?.some(s => f.spelers.includes(s))).map(x => x.titel)); if (v) v = { ...v, v: `In welke film spelen ${f.spelers.slice(0, 3).join(', ').replace(/, ([^,]*)$/, ' en $1')}?` } }
    if (v) return { ...v, film: f.id, meer }
  }
  return null
}

// MARK: Muziek
/// Openbare lijsten op Spotify. Jullie eigen lijsten staan alleen op de server.
export const lijsten = [
  ['pop', '🎤', 'Pop van nu', '37i9dQZF1DXcBWIGoYBM5M'], ['nl', '🇳🇱', 'Nederlands', '1im044OopXyqsGbNu8Zqby'], ['70', '🪩', 'Jaren 70', '37i9dQZF1DWTJ7xPn4vNaz'], ['80', '📼', 'Jaren 80', '37i9dQZF1DX4UtSsGT1Sbe'], ['90', '📟', 'Jaren 90', '37i9dQZF1DXbTxeAdrVG2l'], ['00', '💿', 'Jaren 00', '37i9dQZF1DX4o1oenSJRJd'], ['10', '🎧', 'Jaren 10', '37i9dQZF1DX5Ejj0EkURtP'],
  ['rock', '🎸', 'Rock', '37i9dQZF1DWXRqgorJj26U'], ['dance', '🕺', 'Dance', '37i9dQZF1DX0BcQWzuB7ZO'], ['film', '🎬', 'Film', '3F9028Om9EwE2DsPczQP9j'], ['musical', '🎭', 'Musical', '39kQYLS9qZ5B54fUbLMnJD'], ['disney', '🏰', 'Disney', '6OJBQs9vWu8K8QFQlGm877'], ['kerst', '🎄', 'Kerst', '37i9dQZF1DX0Yxoavh5qJV'],
].map(([id, icoon, naam, uri]) => ({ id, icoon, naam, uri: 'spotify:playlist:' + uri }))
/// Foute antwoorden die bij het genre passen: artiest = nummer. Wat je al hoorde komt er vanzelf bij.
const bak = t => t.split(' | ').map(x => x.split(' = '))
const fout = {
  pop: bak('Dua Lipa = Levitating | The Weeknd = Blinding Lights | Taylor Swift = Cruel Summer | Harry Styles = As It Was | Billie Eilish = Birds of a Feather | Sabrina Carpenter = Espresso | Ed Sheeran = Shivers | Miley Cyrus = Flowers | Olivia Rodrigo = vampire | Chappell Roan = Good Luck, Babe! | Lady Gaga = Abracadabra | Ariana Grande = we can’t be friends | Teddy Swims = Lose Control | Benson Boone = Beautiful Things | SZA = Kill Bill | Alex Warren = Ordinary'),
  nl: bak('Marco Borsato = Dromen zijn bedrog | Doe Maar = Smoorverliefd | André Hazes = Bloed, zweet en tranen | Acda en de Munnik = Het regent zonnestralen | Guus Meeuwis = Brabant | Boudewijn de Groot = Avond | Frans Duijts = Jij denkt maar dat je alles mag van mij | BLØF = Liefs uit Londen | Danny Vera = Roller Coaster | Suzan & Freek = Als het avond is | Nielson = Sexy als ik dans | Het Goede Doel = België | Klein Orkest = Over de muur | Volumia! = Afscheid | Abel = Onderweg | Snelle = Smoorverliefd | De Dijk = Bloedend hart | Frank Boeijen Groep = Zwart wit | Tino Martin = Zij weet het | Rob de Nijs = Banger hart'),
  70: bak('ABBA = Mamma Mia | Bee Gees = Stayin’ Alive | Queen = Don’t Stop Me Now | Elton John = Tiny Dancer | Gloria Gaynor = I Will Survive | Fleetwood Mac = Dreams | Boney M. = Daddy Cool | Earth, Wind & Fire = September | Blondie = Heart of Glass | Stevie Wonder = Superstition | Donna Summer = Hot Stuff | Simon & Garfunkel = Cecilia | Eagles = Hotel California | Village People = Y.M.C.A. | Rod Stewart = Maggie May | Bill Withers = Lovely Day'),
  80: bak('a-ha = Take On Me | Madonna = Like a Prayer | Michael Jackson = Billie Jean | Whitney Houston = I Wanna Dance with Somebody | Cyndi Lauper = Time After Time | Toto = Africa | Duran Duran = Rio | Eurythmics = Sweet Dreams | Wham! = Wake Me Up Before You Go-Go | Phil Collins = In the Air Tonight | Bon Jovi = Livin’ on a Prayer | Prince = Kiss | Tears for Fears = Shout | Rick Astley = Never Gonna Give You Up | Bonnie Tyler = Total Eclipse of the Heart | Journey = Don’t Stop Believin’ | Spandau Ballet = True'),
  90: bak('Spice Girls = Wannabe | Backstreet Boys = I Want It That Way | Britney Spears = …Baby One More Time | Oasis = Wonderwall | TLC = No Scrubs | Vengaboys = We Like to Party! | Aqua = Barbie Girl | 2 Unlimited = No Limit | Alanis Morissette = Ironic | No Doubt = Don’t Speak | Haddaway = What Is Love | Shania Twain = Man! I Feel Like a Woman! | Natalie Imbruglia = Torn | Cher = Believe | Robbie Williams = Angels | The Cranberries = Zombie | Ricky Martin = Livin’ la Vida Loca'),
  '00': bak('Beyoncé = Crazy in Love | Coldplay = Viva la Vida | Kelly Clarkson = Since U Been Gone | Usher = Yeah! | Eminem = Without Me | Shakira = Hips Don’t Lie | The Killers = Mr. Brightside | Black Eyed Peas = I Gotta Feeling | Nelly Furtado = Maneater | Gwen Stefani = Hollaback Girl | Avril Lavigne = Complicated | OutKast = Hey Ya! | Pink = So What | Christina Aguilera = Beautiful | Timbaland = Apologize | Amy Winehouse = Rehab | Kylie Minogue = Can’t Get You Out of My Head'),
  10: bak('Adele = Rolling in the Deep | Bruno Mars = Uptown Funk | Katy Perry = Firework | Avicii = Wake Me Up | Carly Rae Jepsen = Call Me Maybe | Maroon 5 = Sugar | Sia = Chandelier | One Direction = What Makes You Beautiful | Pharrell Williams = Happy | Ed Sheeran = Shape of You | LMFAO = Party Rock Anthem | Gotye = Somebody That I Used to Know | Lorde = Royals | Hozier = Take Me to Church | Imagine Dragons = Radioactive | Lizzo = Juice'),
  rock: bak('Queen = Bohemian Rhapsody | AC/DC = Highway to Hell | Guns N’ Roses = Sweet Child O’ Mine | Led Zeppelin = Whole Lotta Love | The Rolling Stones = Paint It, Black | Deep Purple = Smoke on the Water | Nirvana = Come as You Are | Aerosmith = Dream On | The Who = Baba O’Riley | Kiss = I Was Made for Lovin’ You | Dire Straits = Money for Nothing | U2 = With or Without You | Metallica = Nothing Else Matters | Survivor = Eye of the Tiger | Lynyrd Skynyrd = Free Bird | Boston = More Than a Feeling'),
  dance: bak('Tiësto = The Business | David Guetta = Titanium | Calvin Harris = One Kiss | Avicii = Levels | Martin Garrix = Animals | Armin van Buuren = Blah Blah Blah | Fred again.. = Marea | Swedish House Mafia = Don’t You Worry Child | Purple Disco Machine = Hypnotized | MEDUZA = Piece of Your Heart | Joel Corry = Head & Heart | Robin Schulz = Sugar | Kygo = Firestone | Disclosure = Latch | Fisher = Losing It | Peggy Gou = (It Goes Like) Nanana'),
  film: bak('Hans Zimmer = Time | John Williams = Hedwig’s Theme | Ennio Morricone = The Ecstasy of Gold | Howard Shore = Concerning Hobbits | James Horner = Southampton | Vangelis = Conquest of Paradise | Danny Elfman = This Is Halloween | Alan Silvestri = Forrest Gump Suite | Klaus Badelt = He’s a Pirate | Yann Tiersen = Comptine d’un autre été | Celine Dion = My Heart Will Go On | Bryan Adams = (Everything I Do) I Do It for You | Survivor = Eye of the Tiger | Ludovico Einaudi = Una mattina | Michael Giacchino = Married Life | Ramin Djawadi = Game of Thrones'),
  musical: bak('Idina Menzel = Defying Gravity | Lin-Manuel Miranda = My Shot | Hugh Jackman = The Greatest Show | John Travolta = Greased Lightnin’ | Anne Hathaway = I Dreamed a Dream | Ben Platt = Waving Through a Window | Meryl Streep = The Winner Takes It All | Julie Andrews = Do-Re-Mi | Jennifer Hudson = And I Am Telling You | Michael Crawford = The Music of the Night | Queen Latifah = When You’re Good to Mama | Nikki Blonsky = Good Morning Baltimore | Liza Minnelli = Cabaret | Elaine Paige = Memory'),
  disney: bak('Elton John = Circle of Life | Auliʻi Cravalho = How Far I’ll Go | Mena Massoud = A Whole New World | Jodi Benson = Part of Your World | Phil Collins = You’ll Be in My Heart | Randy Newman = You’ve Got a Friend in Me | Angela Lansbury = Beauty and the Beast | Donny Osmond = I’ll Make a Man Out of You | Samuel E. Wright = Under the Sea | Robin Williams = Friend Like Me | Dwayne Johnson = You’re Welcome | Mandy Moore = I See the Light | Nathan Lane = Hakuna Matata | Lea Salonga = Reflection | Phil Harris = The Bare Necessities'),
  kerst: bak('Mariah Carey = All I Want for Christmas Is You | Wham! = Last Christmas | Chris Rea = Driving Home for Christmas | Brenda Lee = Rockin’ Around the Christmas Tree | Bobby Helms = Jingle Bell Rock | Michael Bublé = It’s Beginning to Look a Lot like Christmas | Andy Williams = It’s the Most Wonderful Time of the Year | Dean Martin = Let It Snow! Let It Snow! Let It Snow! | José Feliciano = Feliz Navidad | Slade = Merry Xmas Everybody | Band Aid = Do They Know It’s Christmas? | Queen = Thank God It’s Christmas | Paul McCartney = Wonderful Christmastime | Shakin’ Stevens = Merry Christmas Everyone | Kelly Clarkson = Underneath the Tree | Bing Crosby = White Christmas'),
}
const filmnamen = { film: ['Titanic', 'Gladiator', 'Inception', 'The Lord of the Rings', 'Star Wars', 'Harry Potter', 'Pirates of the Caribbean', 'Forrest Gump', 'Jurassic Park', 'The Godfather', 'Amélie', 'Dirty Dancing', 'Rocky', 'Interstellar', 'Pulp Fiction', 'The Bodyguard', 'Braveheart'], musical: ['Mamma Mia!', 'Hamilton', 'Wicked', 'The Greatest Showman', 'Grease', 'Les Misérables', 'Hairspray', 'Chicago', 'Cats', 'West Side Story', 'The Sound of Music', 'Dear Evan Hansen', 'The Phantom of the Opera', 'La La Land'], disney: ['The Lion King', 'Frozen', 'Aladdin', 'Moana', 'Mulan', 'Tarzan', 'Toy Story', 'The Little Mermaid', 'Beauty and the Beast', 'Hercules', 'Encanto', 'Tangled', 'The Jungle Book', 'Pocahontas', 'Coco'] }
/// Alleen de naam, zonder 'Remastered 2011', '(feat. …)' en 'From the film …', want dat verklapt te veel.
export const filmvan = a => film(a)
export const kaal = t => { const u = String(t || '').replace(/\s+[-–]\s+(?=.*\b(remaster|version|versie|edit|mix|live|from|uit|mono|stereo|soundtrack|recorded|single|bonus|acoustic|theme)).*$/i, '').replace(/\s*[([](?=[^)\]]*\b(feat|ft|with|met|from|uit|remaster|version|versie|edit|soundtrack|live|mix|deluxe)\b)[^)\]]*[)\]]/gi, '').trim(); return u || String(t || '') }
const film = album => { const t = String(album || ''); if (!/motion picture|soundtrack|music from|original .*cast|score/i.test(t)) return null; const m = t.replace(/^walt disney records the legacy collection:\s*/i, '').replace(/\s*[([:–-][^([]*(motion picture|soundtrack|music from|original|score|deluxe|edition).*$/i, '').replace(/\s+(the movie\b.*|(original )?(motion picture )?soundtrack.*)$/i, '').trim(); return m.length > 1 ? m : null }
/// lied: { titel, artiest, album }. gehoord zijn eerdere liedjes uit dezelfde lijst.
export function liedvraag(lied, lijst, gehoord = []) {
  const titel = kaal(lied.titel), wie = lied.artiest.split(', ')[0], extra = fout[lijst] || Object.values(fout).flat(), rest = [...gehoord.map(g => [g.artiest.split(', ')[0], kaal(g.titel)]), ...extra].filter(([a, t]) => plat(a) !== plat(wie) && plat(t) !== plat(titel) && !plat(lied.artiest).includes(plat(a)))
  const uitFilm = filmnamen[lijst] && film(lied.album), meer = `${titel}, ${lied.artiest}`
  if (uitFilm && crypto.randomInt(3)) { const v = opties(uitFilm, filmnamen[lijst].filter(f => !plat(uitFilm).includes(plat(f)) && !plat(f).includes(plat(uitFilm)))); if (v) return { ...v, v: lijst === 'musical' ? 'Uit welke musical of film komt dit?' : 'Uit welke film komt dit?', meer: `${meer} (${uitFilm})` } }
  const v = crypto.randomInt(2) ? { ...opties(wie, rest.map(r => r[0])), v: 'Van wie is dit nummer?' } : { ...opties(titel, rest.map(r => r[1])), v: 'Hoe heet dit nummer?' }
  return v.o ? { ...v, meer } : null
}
