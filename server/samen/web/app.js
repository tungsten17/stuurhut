const $ = s => document.querySelector(s), app = $('#app'), laag = $('#laag')
const tablet = new URLSearchParams(location.search).has('tablet'); if (tablet) document.body.classList.add('tablet')
const s = new URLSearchParams(location.search).get('s'), met = p => s ? p + (p.includes('?') ? '&' : '?') + 's=' + encodeURIComponent(s) : p
let d = null, spel = null, plek = lees('plek') || 'vandaag', rad = lees('rad') || 'afwas', verras = null, bezig = false
function lees(k) { try { return localStorage.getItem(k) } catch { return null } }
function onthoud(k, v) { try { localStorage.setItem(k, v) } catch { /* mag */ } }

/** Maakt een element. Tekst gaat altijd als tekst op het scherm, nooit als code. */
function h(soort, eig = {}, ...kind) {
  const [naam, ...klas] = soort.split('.'), e = document.createElement(naam || 'div')
  if (klas.length) e.className = klas.join(' ')
  for (const [k, v] of Object.entries(eig || {})) { if (v === undefined || v === null || v === false) continue; if (k.startsWith('on')) e.addEventListener(k.slice(2), v); else if (k === 'style') Object.assign(e.style, v); else if (k in e && k !== 'list' && typeof v !== 'string') e[k] = v; else e.setAttribute(k, v === true ? '' : v) }
  for (const x of kind.flat(3)) if (x !== null && x !== undefined && x !== false) e.append(x instanceof Node ? x : String(x))
  return e
}
async function vraag(pad, body) {
  const r = await fetch(met(pad), body ? { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(body) } : {})
  const j = await r.json().catch(() => ({}))
  if (!r.ok) { const e = new Error(j.fout || 'Er ging iets mis.'); e.code = r.status; throw e }
  return j
}
async function doe(actie, eig = {}, zeg) {
  if (bezig) return null
  bezig = true
  try { const r = await vraag('/api/doe', { actie, ...eig }); if (r.alles) d = r.alles; if (zeg) meld(zeg); teken(); return r } catch (e) { meld(e.message); return null } finally { bezig = false }
}
let weg; function meld(t) { const m = $('#melding'); m.textContent = t; m.classList.add('aan'); clearTimeout(weg); weg = setTimeout(() => m.classList.remove('aan'), 3200) }
const nl = (o, t) => new Intl.DateTimeFormat('nl-NL', o).format(new Date(typeof t === 'string' ? t + 'T12:00:00' : t))
const dagen = t => Math.round((Date.parse(t + 'T12:00:00Z') - Date.parse(d.vandaag + 'T12:00:00Z')) / 864e5)
const wanneer = t => { const n = dagen(t); return n === 0 ? 'Vandaag' : n === 1 ? 'Morgen' : n === -1 ? 'Gisteren' : n > 1 && n < 7 ? nl({ weekday: 'long' }, t).replace(/^./, c => c.toUpperCase()) : nl({ day: 'numeric', month: 'long' }, t) }
const naam = w => d.namen?.[w] || (w === 'tablet' ? 'De tablet' : w)
const kaart = (titel, ...k) => h('section.kaart', {}, titel && h('h2', {}, titel), ...k)
const getal = n => n.toLocaleString('nl-NL')

// Vandaag
/** Kookstand: groot, stap voor stap, te lezen vanaf het fornuis. */
function kookkaart() {
  const k = d.koken, naar = n => doe('kookstap', { stap: n })
  return h('section.kaart.koken', {}, h('div', { style: { display: 'flex', gap: '12px', alignItems: 'baseline' } }, h('h2', { style: { flex: '1' } }, k.naam), h('span.stil', {}, `Stap ${k.stap + 1} van ${k.stappen.length}`)),
    h('p.stap', {}, k.stappen[k.stap]), h('div.knoppen', {}, h('button.knop.licht', { onclick: () => naar(k.stap - 1), disabled: k.stap === 0 ? '' : null }, 'Terug'), k.stap < k.stappen.length - 1 ? h('button.knop', { onclick: () => naar(k.stap + 1) }, 'Volgende') : h('button.knop', { onclick: () => doe('kookklaar', {}, 'Eet smakelijk. Afwassen is ook een klusje.') }, 'Klaar')),
    k.nodig.length > 0 && h('details', { open: tablet ? '' : null }, h('summary', {}, 'Dit heb je nodig'), h('ul', {}, k.nodig.map(n => h('li', {}, n)))), k.stap < k.stappen.length - 1 && h('button.knop.klein.licht', { onclick: () => doe('kookklaar') }, 'Stop met koken'))
}
function vandaag() {
  const nu = d.klusjes.filter(k => k.nu), straks = d.klusjes.filter(k => !k.nu)
  const klus = k => h('div.rij', {}, h('span.icoon', { 'aria-hidden': 'true' }, k.icoon), h('div.tekst', {}, h('b', {}, k.naam), k.nu ? h('span', { class: k.telaat ? 'laat' : 'stil' }, k.telaat ? `Stond ${k.telaat === 1 ? 'gisteren' : `${k.telaat} dagen geleden`} al op de planning` : 'Vandaag aan de beurt') : h('span.stil', {}, wanneer(k.op), k.laatst ? `, laatst gedaan door ${naam(k.laatst.wie)}` : '')),
    k.nu ? h('button.knop.klein', { onclick: () => tablet ? wieDeed(k) : doe('klaar', { klus: k.id }, dank()) }, 'Gedaan') : h('button.knop.klein.licht', { onclick: () => tablet ? wieDeed(k) : doe('klaar', { klus: k.id }, 'Vooruit gewerkt. Dat zie ik niet vaak.'), 'aria-label': `${k.naam} nu al gedaan` }, 'Nu al'))
  const w = d.wedstrijd, tm = w.deze.m.punten, ta = w.deze.a.punten, som = tm + ta || 1
  const uit = [d.koken && kookkaart(), kaart(nu.length ? 'Te doen' : 'Niets te doen', !nu.length && h('p.stil', {}, 'Het huis is tevreden. Geniet ervan, het duurt nooit lang.'), nu.map(klus), nu.length > 0 && h('div.knoppen', {}, h('button.knop.licht.klein', { onclick: async () => { for (const k of nu) await doe('morgen', { klus: k.id }); meld('Uitgesteld tot morgen. De katten zijn ingelicht.') } }, 'Morgen dan maar')))]
  uit.push(kaart(`${naam('m')} tegen ${naam('a')}`, h('div.stand', {}, h('div', {}, h('div.n.m', {}, tm), naam('m')), h('span.stil', {}, 'deze week'), h('div', {}, h('div.n.a', {}, ta), naam('a'))),
    h('div.balk', { role: 'img', 'aria-label': `${tm} tegen ${ta}` }, h('i.bm', { style: { width: `${tm / som * 100}%` } }), h('i.ba', { style: { width: `${ta / som * 100}%` } })),
    h('p.stil', {}, w.kiezer ? `${naam(w.kiezer)} won vorige week en kiest de film.` : 'Vorige week was het gelijk. Niemand kiest de film, dus gebruik het rad.'), h('p.stil', {}, 'Klusjes tellen mee, en elke 2.000 stappen is een punt.')))
  uit.push(aftellen())
  uit.push(kaart('Straks', straks.map(klus)))
  uit.push(kaart('Samen naar Japan', h('div.weg', { style: { marginTop: '24px' } }, h('i', { style: { width: `${Math.max(d.reis.km / d.reis.totaal * 100, .6)}%` } }), h('b', { style: { left: `${Math.min(Math.max(d.reis.km / d.reis.totaal * 100, 3), 97)}%` }, 'aria-hidden': 'true' }, '🚶')), h('p', { style: { marginTop: '12px' } }, `${getal(d.reis.km)} van ${getal(d.reis.totaal)} kilometer`), h('p.stil', {}, d.reis.volgende ? `Nog ${getal(d.reis.volgende.km)} kilometer tot ${d.reis.volgende.naam}. Niet opgeven nu.` : 'Jullie zijn er. Terug mag met het vliegtuig.')))
  if (d.briefjes.length || !tablet) uit.push(kaart('Briefjes', d.briefjes.slice(0, 5).map(b => h('div.kaartje', { style: { display: 'flex', gap: '10px', alignItems: 'start' } }, h('div', { style: { flex: 1, overflowWrap: 'anywhere' } }, b.tekst, h('div.stil', {}, `${naam(b.wie)}, ${nl({ weekday: 'short', hour: '2-digit', minute: '2-digit' }, b.op)}`)), h('button', { onclick: () => doe('briefjeweg', { id: b.id }), 'aria-label': 'Briefje weg', style: { padding: '6px 9px' } }, '✕'))), !tablet && h('div.knoppen', {}, h('button.knop.licht', { onclick: () => formulier('Briefje', [['tekst', 'Wat wil je zeggen?', 'textarea']], 'briefje', {}, 'Hangt op de tablet.') }, 'Schrijf een briefje'))))
  if (tablet) uit.push(radkaart())
  if (d.wie === 'a') uit.push(stappenkaart())
  return uit
}
const dankjes = ['Genoteerd. Applaus volgt per post.', 'Kijk eens aan. Dat ging bijna vanzelf.', 'Gedaan. De katten doen alsof ze niets zagen.', 'Punten binnen.']; const dank = () => dankjes[Math.floor(Math.random() * dankjes.length)]
const wieDeed = k => blad(h('h2', {}, `Wie deed het: ${k.naam.toLowerCase()}?`), h('div.knoppen', {}, ['m', 'a'].map(w => h('button.knop', { onclick: () => { dicht(); doe('klaar', { klus: k.id, wie: w }, `Punten voor ${naam(w)}.`) } }, naam(w)))))
function aftellen() {
  return kaart('Aftellen', !d.aftellen.length && h('p.stil', {}, 'Nog niets om naar uit te kijken. Daar valt iets aan te doen.'), d.aftellen.slice(0, tablet ? 3 : 20).map(a => h('button.rij', { onclick: () => !tablet && aftelBlad(a) }, h('span.icoon', { 'aria-hidden': 'true' }, a.icoon), h('div.tekst', {}, h('b', {}, a.titel), h('span.stil', {}, nl({ weekday: 'long', day: 'numeric', month: 'long' }, a.op))), h('b', {}, a.nog < 0 ? 'Geweest' : a.nog === 0 ? 'Vandaag!' : a.nog === 1 ? 'Morgen' : `${a.nog} dagen`))),
    !tablet && h('div.knoppen', {}, h('button.knop.licht', { onclick: () => aftelBlad({}) }, 'Voeg iets toe')))
}
const aftelBlad = a => formulier(a.id ? 'Aftellen aanpassen' : 'Aftellen naar', [['titel', 'Waar kijk je naar uit?'], ['op', 'Wanneer is het?', 'date'], ['icoon', 'Plaatje (een emoji)']], 'aftellen', { icoon: '🎉', ...a }, 'Het aftellen is begonnen.', a.id && (() => doe('aftelweg', { id: a.id })))
function stappenkaart() {
  return kaart('Jouw stappen', h('p', {}, `Vandaag: ${getal(d.reis.vandaag.a)}`), h('p.stil', {}, 'Vul ze zelf in, of laat je iPhone het doen met de app Opdrachten. Vraag in HomeHub om de uitleg.'), h('div.knoppen', {}, h('button.knop.licht', { onclick: () => formulier('Stappen van vandaag', [['aantal', 'Hoeveel stappen?', 'number']], 'stappen', {}, 'Geteld. Weer een stukje dichter bij Japan.') }, 'Vul in')))
}

// Films
function films() {
  const f = d.films[0], uit = []
  if (!f) uit.push(kaart('Alles gezien', h('p.stil', {}, 'Je hebt over alle films een mening. Kom morgen terug voor nieuwe.')))
  else uit.push(h('div', {}, h('div.stapel', {}, d.films.slice(0, 2).reverse().map(x => filmkaart(x, x === f))), h('div.duimen', {}, h('button', { onclick: () => veeg(false), 'aria-label': 'Nee' }, '👎'), h('button', { onclick: () => veeg(true), 'aria-label': 'Ja' }, '👍'))))
  uit.push(kaart(d.matches.length ? `Jullie willen allebei (${d.matches.length})` : 'Nog geen match', d.matches.length ? h('div.posters', {}, d.matches.map(m => h('button', { onclick: () => filmBlad(m.film, true) }, h('img', { src: poster(m.film), alt: '', loading: 'lazy' }), m.film.titel))) : h('p.stil', {}, 'Zodra jullie dezelfde film naar rechts vegen, staat hij hier. Relatietherapie, maar dan gratis.')))
  return uit
}
const poster = f => met(`/api/poster?id=${encodeURIComponent(f.id)}`)
function filmkaart(f, boven) {
  const k = h('article.film', { 'data-boven': boven ? '1' : null }, h('img', { src: poster(f), alt: '', draggable: 'false' }), h('div.stempel.ja', {}, 'JA'), h('div.stempel.nee', {}, 'NEE'),
    h('div.onder', {}, h('h3', {}, f.titel), h('p', { style: { marginTop: '4px' } }, [f.jaar, f.duur ? `${f.duur} min` : null, f.cijfer ? `★ ${f.cijfer}` : null, ...(f.soort || []).slice(0, 2), f.thuis ? 'staat klaar' : 'nog niet in huis'].filter(Boolean).join(' · ')), h('p', {}, f.tekst)))
  if (!boven) { k.style.transform = 'scale(.95) translateY(12px)'; return k }
  let x0 = 0, y0 = 0, x = 0, aan = false
  k.addEventListener('pointerdown', e => { x0 = e.clientX; y0 = e.clientY; aan = true; k.style.transition = 'none' })
  k.addEventListener('pointermove', e => { if (!aan) return; x = e.clientX - x0; if (Math.abs(x) > 8 && !k.hasPointerCapture(e.pointerId)) k.setPointerCapture(e.pointerId); k.style.transform = `translate(${x}px,${(e.clientY - y0) * .25}px) rotate(${x / 18}deg)`; k.querySelector('.ja').style.opacity = Math.max(0, Math.min(1, x / 90)); k.querySelector('.nee').style.opacity = Math.max(0, Math.min(1, -x / 90)) })
  const los = () => { if (!aan) return; aan = false; k.style.transition = 'transform .28s'; if (Math.abs(x) > 95) veeg(x > 0); else { if (Math.abs(x) < 6) filmBlad(f); k.style.transform = ''; k.querySelectorAll('.stempel').forEach(s => { s.style.opacity = 0 }) } x = 0 }
  k.addEventListener('pointerup', los); k.addEventListener('pointercancel', los)
  return k
}
async function veeg(leuk) {
  const f = d.films[0], k = document.querySelector('.film[data-boven]'); if (!f || bezig) return
  if (k) { k.style.transition = 'transform .3s'; k.style.transform = `translateX(${leuk ? 130 : -130}%) rotate(${leuk ? 18 : -18}deg)` }
  await new Promise(r => setTimeout(r, 220))
  const r = await doe('swipe', { film: f.id, leuk })
  if (r?.match) blad(h('div.feest', {}, h('h2', {}, 'Een match! 🎬'), h('img', { src: poster(f), alt: '' }), h('p', {}, `Jullie willen allebei ${f.titel} zien. Dat mag in de krant.`)), h('div.knoppen', {}, h('button.knop', { onclick: dicht }, 'Verder vegen')))
}
const filmBlad = (f, match) => blad(h('h2', {}, f.titel), h('p.stil', {}, [f.jaar, f.duur ? `${f.duur} minuten` : null, f.cijfer ? `cijfer ${f.cijfer}` : null].filter(Boolean).join(', ')), h('p', { style: { marginTop: '10px' } }, f.tekst || 'Geen uitleg gevonden. Spannend.'), h('p.stil', { style: { marginTop: '10px' } }, f.thuis ? 'Staat klaar in Jellyfin.' : 'Deze moet nog in huis komen. Dat kan in HomeHub.'),
  h('div.knoppen', {}, match && h('button.knop', { onclick: () => { dicht(); doe('gezien', { film: f.id }, 'Weer een gehad.') } }, 'Gezien'), match && h('button.knop.licht', { onclick: () => { dicht(); doe('terugswipe', { film: f.id }) } }, 'Toch niet'), h('button.knop.licht', { onclick: dicht }, 'Sluit')))

// Uitjes
function uitjes() {
  const open = d.uitjes.filter(u => !u.geweest), was = d.uitjes.filter(u => u.geweest)
  const rij = u => { const c = Object.values(u.cijfers || {}); return h('button.rij', { onclick: () => uitjeBlad(u) }, h('span.icoon', { 'aria-hidden': 'true' }, u.soort === 'Eten' ? '🍽️' : u.soort === 'Reis' ? '🧳' : u.soort === 'Cultuur' ? '🏛️' : '📍'), h('div.tekst', {}, h('b', {}, u.naam), h('span.stil', {}, u.geweest ? `Geweest op ${nl({ day: 'numeric', month: 'long' }, u.geweest)}` : u.notitie || u.adres || u.soort)), c.length ? h('b', {}, (c.reduce((a, b) => a + b, 0) / c.length).toFixed(1).replace('.', ',')) : null) }
  return [
    kaart('Verras ons', verras ? h('div', {}, h('h3', { style: { fontSize: '21px' } }, verras.titel), h('p', { style: { margin: '7px 0' } }, verras.tekst), h('p.stil', {}, `${wanneer(verras.op)}${verras.weer ? `, ${verras.weer.max} graden en ${verras.weer.regen}% kans op regen` : ''}. ${verras.tip}`)) : h('p.stil', {}, 'Kiest een dagje uit dat past bij het weer en jullie vrije dagen. Tegenspraak is mogelijk maar zinloos.'),
      h('div.knoppen', {}, h('button.knop', { onclick: async () => { try { verras = await vraag('/api/verras'); teken() } catch (e) { meld(e.message) } } }, verras ? 'Iets anders' : 'Verras ons'), verras && h('button.knop.licht', { onclick: () => doe('aftellen', { titel: verras.titel, op: verras.op, icoon: '🎒' }, 'Afgesproken. Het aftellen loopt.') }, 'Doen we'))),
    kaart('Willen we nog doen', !open.length && h('p.stil', {}, 'Nog leeg. Iemand moet de eerste zijn.'), open.map(rij), h('div.knoppen', {}, h('button.knop.licht', { onclick: () => uitjeForm({}) }, 'Voeg een activiteit toe'))),
    was.length ? kaart('Geweest', was.map(rij)) : null]
}
const uitjeForm = u => formulier(u.id ? 'Activiteit aanpassen' : 'Nieuwe activiteit', [['naam', 'Hoe heet het?'], ['soort', 'Wat is het?', ['Eten', 'Uitje', 'Cultuur', 'Reis']], ['adres', 'Waar is het? (mag leeg)'], ['link', 'Link (mag leeg)', 'url'], ['notitie', 'Waarom willen jullie erheen? (mag leeg)', 'textarea'], ['binnen', 'Ook leuk als het regent', 'checkbox']], 'uitje', u, 'Staat erop.', u.id && (() => doe('uitjeweg', { id: u.id })))
const uitjeBlad = u => blad(h('h2', {}, u.naam), u.adres && h('p', {}, u.adres), u.notitie && h('p.stil', { style: { marginTop: '8px' } }, u.notitie),
  h('div.knoppen', {}, u.link && h('a.knop.licht', { href: u.link, target: '_blank', rel: 'noopener noreferrer', style: { textDecoration: 'none' } }, 'Open de site'), h('a.knop.licht', { href: `https://maps.apple.com/?q=${encodeURIComponent(u.adres || u.naam)}`, target: '_blank', rel: 'noopener noreferrer', style: { textDecoration: 'none' } }, 'Op de kaart')),
  !tablet && [h('label', {}, 'Jouw cijfer'), h('div.chips', {}, [4, 5, 6, 7, 8, 9, 10].map(n => h('button', { 'aria-pressed': String(u.cijfers?.[d.wie] === n), onclick: () => { dicht(); doe('cijfer', { id: u.id, cijfer: n }, n > 7 ? 'Die gaan we onthouden.' : 'Streng, maar eerlijk.') } }, n))), h('div.knoppen', {}, h('button.knop.licht', { onclick: () => uitjeForm(u) }, 'Pas aan'), h('button.knop.licht', { onclick: dicht }, 'Sluit'))])

// Rad
let hoek = 0
function radkaart() {
  const r = d.raden.find(r => r.id === rad) || d.raden[0]; if (!r) return kaart('Rad van fortuin', h('p.stil', {}, 'Nog geen rad.'))
  const n = Math.max(r.opties.length, 1), kleur = ['#2f6fed', '#d6457a', '#1d8a5f', '#c2541b', '#6a4fd0', '#0f7f93', '#a3741a'], ns = 'http://www.w3.org/2000/svg', s = (t, a, x) => { const e = document.createElementNS(ns, t); for (const [k, v] of Object.entries(a)) e.setAttribute(k, v); if (x) e.textContent = x; return e }
  const svg = s('svg', { viewBox: '-105 -112 210 217', class: 'rad', role: 'img', 'aria-label': r.naam }), g = s('g', { style: `transform:rotate(${hoek}deg);transition:transform 4s cubic-bezier(.12,.75,.12,1)` })
  if (n === 1) g.append(s('circle', { r: 100, fill: kleur[0] }))
  r.opties.forEach((o, i) => { const a = i / n * 2 * Math.PI - Math.PI / 2, b = (i + 1) / n * 2 * Math.PI - Math.PI / 2; if (n > 1) g.append(s('path', { d: `M0 0L${100 * Math.cos(a)} ${100 * Math.sin(a)}A100 100 0 ${n < 2 ? 1 : 0} 1 ${100 * Math.cos(b)} ${100 * Math.sin(b)}Z`, fill: kleur[(i + (i === n - 1 && n % kleur.length === 1 ? 1 : 0)) % kleur.length], stroke: '#fff', 'stroke-width': 1 })); g.append(s('text', { x: 87, y: 0, fill: '#fff', 'font-size': n > 12 ? 7 : n > 8 ? 8.5 : 10.5, 'font-weight': 700, 'text-anchor': 'end', 'dominant-baseline': 'central', transform: `rotate(${(i + .5) / n * 360 - 90})` }, o.length > 17 ? o.slice(0, 16) + '…' : o)) })
  svg.append(g, s('circle', { r: 13, fill: '#fff' }), s('path', { d: 'M-9 -111L9 -111L0 -90Z', fill: '#ffc861', stroke: '#1c2340', 'stroke-width': 1.5 }))
  const laatst = d.gedraaid[r.id], uit = h('div.uitslag', { 'aria-live': 'polite' }, laatst ? laatst.uit : '')
  return kaart('Rad van fortuin', h('div.chips', { style: { marginBottom: '12px' } }, d.raden.map(x => h('button', { 'aria-pressed': String(x.id === r.id), onclick: () => { rad = x.id; onthoud('rad', rad); hoek = 0; teken() } }, x.naam))), svg, uit,
    h('div.knoppen', {}, h('button.knop', { disabled: !r.opties.length, onclick: async e => { const k = e.currentTarget; k.disabled = true; try { const x = await vraag('/api/doe', { actie: 'draai', id: r.id, stil: true }); d.gedraaid[r.id] = { uit: x.uit }; uit.textContent = ''; const doel = 360 - (x.index + .5) / n * 360; hoek += 1800 + ((doel - hoek % 360) + 360) % 360; g.style.transform = `rotate(${hoek}deg)`; setTimeout(() => { uit.textContent = x.uit; k.disabled = false }, 4100) } catch (f) { meld(f.message); k.disabled = false } } }, 'Draai'), !tablet && h('button.knop.licht', { onclick: () => radForm(r) }, 'Pas aan')), !tablet && h('div.knoppen', { style: { marginTop: '10px' } }, h('button.knop.licht', { onclick: () => radForm({ opties: [] }) }, 'Nieuw rad')))
}
const radForm = r => formulier(r.id ? 'Rad aanpassen' : 'Nieuw rad', [['naam', 'Wat moet het rad beslissen?'], ['opties', 'De keuzes, elk op een eigen regel', 'textarea']], 'rad', { ...r, opties: r.opties.join('\n') }, 'Het lot is er klaar voor.', r.id && !['afwas', 'eten', 'film'].includes(r.id) && (() => doe('radweg', { id: r.id })), v => ({ ...v, opties: v.opties.split('\n') }))

// Moordspel
function spelkaart() {
  const s = spel, zet = (wat, x = {}) => doe('spel', { wat, ...x }).then(haalSpel)
  if (!s || s.geen) return kaart('Moordspel', h('p', {}, 'Er is iemand vermoord. Niet echt, rustig maar. Iedereen krijgt aanwijzingen op zijn eigen telefoon, en samen zoeken jullie de dader.'), h('p.stil', { style: { marginTop: '8px' } }, 'Met 2 tot 8 spelers, ongeveer een half uur. De Echo vertelt en de lampen doen mee.'), h('div.knoppen', {}, h('button.knop', { onclick: () => zet('nieuw') }, 'Begin een spel'), h('button.knop.licht', { onclick: () => zet('nieuw', { geluid: false }) }, 'Zonder licht en geluid')))
  const lijst = h('p.stil', {}, s.spelers.length ? `Doen mee: ${s.spelers.map(p => p.naam).join(', ')}` : 'Er doet nog niemand mee.')
  const verd = kies => h('div.verd', { style: { marginTop: '14px' } }, s.verdachten.map(v => h(kies ? 'button' : 'div', kies ? { 'aria-pressed': String(s.ik?.stem === v.id), onclick: async () => { try { spel = await vraag('/api/spel/stem', { wie: v.id }); teken() } catch (e) { meld(e.message) } } } : {}, h('span', { 'aria-hidden': 'true' }, v.icoon), h('b', {}, v.naam), v.wie)))
  const mij = s.ik?.kaarten.length ? [h('h3', { style: { margin: '18px 0 2px' } }, 'Alleen jij weet dit'), s.ik.kaarten.map(k => h('div.kaartje', {}, k))] : null
  const uit = [h('p.stil', {}, s.titel)]
  if (s.fase === 'lobby') uit.push(h('p', { style: { margin: '8px 0' } }, 'Laat je gasten dit openen op hun telefoon, op jullie wifi:'), h('div.kaartje', { style: { textAlign: 'center' } }, h('div', { style: { overflowWrap: 'anywhere' } }, `${location.host}/spel`), h('div', { style: { font: '800 38px ui-rounded,system-ui', letterSpacing: '.18em' } }, s.code)), h('p', { style: { marginTop: '12px' } }, lijst), !s.ik && h('div.knoppen', {}, h('button.knop', { onclick: () => meedoen() }, 'Ik doe ook mee')), s.baas && s.spelers.length >= 2 && h('div.knoppen', {}, h('button.knop', { onclick: () => zet('start') }, 'Start het spel')))
  if (s.fase === 'ronde') uit.push(h('p', { style: { margin: '8px 0', fontWeight: 600 } }, s.verteller), mij, verd(false), s.baas ? h('div.knoppen', {}, h('button.knop', { onclick: () => zet('verder') }, s.ronde + 1 < s.rondes ? 'Volgende ronde' : 'Tijd om te kiezen')) : h('p.stil', { style: { marginTop: '14px' } }, 'De gastheer of gastvrouw gaat naar de volgende ronde.'))
  if (s.fase === 'stemmen') uit.push(h('p', { style: { margin: '8px 0', fontWeight: 600 } }, 'Wie heeft het gedaan?'), s.ik ? verd(true) : verd(false), h('p.stil', { style: { marginTop: '12px' } }, `${s.spelers.filter(p => p.koos).length} van ${s.spelers.length} hebben gekozen.`), mij, s.baas && h('div.knoppen', {}, h('button.knop', { onclick: () => zet('onthul') }, 'Onthul de dader')))
  if (s.fase === 'einde') { const v = s.verdachten.find(v => v.id === s.oplossing.dader); uit.push(h('div', { style: { textAlign: 'center', margin: '12px 0' } }, h('div', { style: { fontSize: '54px' } }, v.icoon), h('h3', { style: { fontSize: '24px' } }, v.naam)), h('p', {}, s.oplossing.tekst), h('p', { style: { marginTop: '12px', fontWeight: 600 } }, s.oplossing.goed.length ? `Goed geraden door ${s.oplossing.goed.join(' en ')}.` : 'Niemand had het goed. De dader lacht het laatst.')) }
  if (s.baas) uit.push(h('div.knoppen', {}, h('button.knop.licht', { onclick: () => s.fase === 'einde' || confirm('Het spel stoppen voor iedereen?') ? zet('stop') : 0 }, s.fase === 'einde' ? 'Klaar' : 'Stop het spel')))
  return kaart('Moordspel', uit)
}
const meedoen = () => blad(h('h2', {}, 'Hoe heet je?'), (() => { const i = h('input', { value: naam(d.wie), maxlength: '20', 'aria-label': 'Je naam' }); return [i, h('div.knoppen', {}, h('button.knop', { onclick: async () => { try { spel = await vraag('/api/spel/meedoen', { naam: i.value }); dicht(); teken() } catch (e) { meld(e.message) } } }, 'Doe mee'))] })())
async function haalSpel() { try { spel = await vraag('/api/spel') } catch { spel = null } teken() }

// Bladen
function blad(...k) { laag.replaceChildren(h('div.blad', { role: 'dialog', 'aria-modal': 'true' }, k)); laag.hidden = false; laag.querySelector('input,textarea,button')?.focus({ preventScroll: true }) }
function dicht() { laag.hidden = true; laag.replaceChildren() }
laag.addEventListener('click', e => { if (e.target === laag) dicht() }); addEventListener('keydown', e => { if (e.key === 'Escape') dicht() })
function formulier(titel, velden, actie, begin, zeg, verwijder, om = v => v) {
  const inv = {}, f = h('form', { onsubmit: async e => { e.preventDefault(); const v = { ...begin }; for (const [k, i] of Object.entries(inv)) v[k] = i.type === 'checkbox' ? i.checked : i.value; const r = await doe(actie, om(v), zeg); if (r) dicht() } }, h('h2', {}, titel),
    velden.map(([k, t, soort]) => { const w = begin[k] ?? ''; const i = Array.isArray(soort) ? h('select', { id: 'v' + k }, soort.map(o => h('option', { selected: o === w }, o))) : soort === 'textarea' ? h('textarea', { id: 'v' + k, rows: k === 'opties' ? '7' : '3' }, w) : h('input', { id: 'v' + k, type: soort || 'text', inputmode: soort === 'number' ? 'numeric' : null }); if (soort === 'checkbox') i.checked = !!w; else if (!Array.isArray(soort) && soort !== 'textarea') i.value = w; inv[k] = i; return soort === 'checkbox' ? h('label.vink', {}, i, t) : [h('label', { for: 'v' + k }, t), i] }),
    h('div.knoppen', {}, h('button.knop', { type: 'submit' }, 'Bewaar'), h('button.knop.licht', { type: 'button', onclick: dicht }, 'Annuleer')), verwijder && h('div.knoppen', {}, h('button.knop.licht.laat', { type: 'button', onclick: () => { if (confirm('Echt weg?')) { dicht(); verwijder() } } }, 'Verwijder')))
  blad(f)
}

// Schermen
const tabs = [['vandaag', '🏠', 'Vandaag'], ['films', '🎬', 'Films'], ['uitjes', '📍', 'Uitjes'], ['spelen', '🎲', 'Spelen']]
function groet() { const u = new Date().getHours(), t = u < 6 ? 'Nog wakker' : u < 12 ? 'Goedemorgen' : u < 18 ? 'Goedemiddag' : 'Goedenavond', n = d.klusjes.filter(k => k.nu).length; return `${t}${tablet ? '' : `, ${naam(d.wie)}`}. ${n ? n === 1 ? 'Er wacht 1 klusje.' : `Er wachten ${n} klusjes.` : 'Alles is gedaan.'}` }
function teken() {
  if (!d) return
  const y = scrollY, n = d.klusjes.filter(k => k.nu).length
  const inhoud = tablet ? (d.koken ? [kookkaart()] : vandaag()) : { vandaag, films, uitjes, spelen: () => [spelkaart(), radkaart()] }[plek]()
  app.replaceChildren(h('header.top', {}, h('div', { style: { maxWidth: tablet ? 'none' : '588px', margin: '0 auto' } }, h('h1', {}, d.titel), h('p', {}, groet()))), h('main', {}, inhoud), h('nav.onder', { 'aria-label': 'Menu' }, tabs.map(([k, i, t]) => h('button', { 'aria-current': plek === k ? 'page' : null, onclick: () => { plek = k; onthoud('plek', k); teken(); scrollTo(0, 0); if (k === 'spelen') haalSpel() } }, h('span', { 'aria-hidden': 'true' }, i), t, k === 'vandaag' && n > 0 && h('i.stip', { style: { fontStyle: 'normal' }, 'aria-label': `${n} klusjes` }, n)))))
  scrollTo(0, y)
}
function inloggen(fout) {
  const i = h('input', { type: 'password', inputmode: 'numeric', autocomplete: 'off', maxlength: '12', 'aria-label': 'Pincode' })
  app.replaceChildren(h('form.in', { onsubmit: async e => { e.preventDefault(); try { await vraag('/api/inloggen', { pin: i.value }); begin() } catch (x) { inloggen(x.message) } } }, h('div', { style: { fontSize: '54px' } }, '🏠'), h('h1', { style: { font: '700 28px/1.2 ui-rounded,system-ui' } }, document.title), h('p', {}, 'Vul de pincode in'), i, h('div.fout', { role: 'alert' }, fout || ''), h('button.knop', { style: { background: '#ffc861', color: '#1c2340' } }, 'Naar binnen')))
  i.focus()
}
/** Een gast bij het moordspel ziet alleen het spel. */
function gastscherm(fout) {
  if (spel && !spel.geen) { d ??= { wie: 'gast', namen: {} }; const k = spelkaart(); app.replaceChildren(h('header.top', {}, h('h1', {}, 'Moordspel'), h('p', {}, spel.ik ? `Jij bent ${spel.ik.naam}. Vertrouw niemand.` : '')), h('main', {}, k)); return }
  const c = h('input', { inputmode: 'numeric', maxlength: '4', 'aria-label': 'Code' }), n = h('input.naam', { maxlength: '20', placeholder: 'Je naam', 'aria-label': 'Je naam' })
  app.replaceChildren(h('form.in', { onsubmit: async e => { e.preventDefault(); try { spel = await vraag('/api/spel/meedoen', { code: c.value, naam: n.value }); gastscherm(); live(true) } catch (x) { gastscherm(x.message) } } }, h('div', { style: { fontSize: '54px' } }, '🔎'), h('h1', { style: { font: '700 28px/1.2 ui-rounded,system-ui' } }, 'Moordspel'), h('p', {}, 'Vul de code in die op het scherm staat'), c, n, h('div.fout', { role: 'alert' }, fout || ''), h('button.knop', { style: { background: '#ffc861', color: '#1c2340' } }, 'Doe mee')))
}
let bron, peil
function live(gast) {
  if (gast) { clearInterval(peil); peil = setInterval(async () => { try { const oud = JSON.stringify(spel); spel = await vraag('/api/spel'); if (JSON.stringify(spel) !== oud) { const y = scrollY; gastscherm(); scrollTo(0, y) } } catch { /* zo weer */ } }, 2500); return }
  bron?.close(); bron = new EventSource(met('/api/live')); bron.onmessage = ververs
}
let rust; const ververs = () => { clearTimeout(rust); rust = setTimeout(async () => { if (!laag.hidden || bezig) return; try { d = await vraag('/api/alles'); if (plek === 'spelen' || spel) spel = await vraag('/api/spel').catch(() => null); if (!document.querySelector('.film[style*="none"]')) teken() } catch (e) { if (e.code === 401) inloggen() } }, 350) }
async function begin() {
  try { d = await vraag('/api/alles') } catch (e) {
    if (location.pathname === '/spel') { try { spel = await vraag('/api/spel') } catch { spel = null } d = null; gastscherm(); if (spel && !spel.geen) live(true); return }
    if (e.code === 401) return inloggen()
    app.replaceChildren(h('div.in', {}, h('h1', {}, 'Even geen verbinding'), h('p', {}, 'Ben je thuis op de wifi, of staat Tailscale aan?'), h('button.knop', { style: { background: '#ffc861', color: '#1c2340' }, onclick: begin }, 'Probeer opnieuw'))); return
  }
  if (location.pathname === '/spel') plek = 'spelen'
  const wil = new URLSearchParams(location.search).get('plek'); if (wil && ['vandaag', 'films', 'uitjes', 'spelen'].includes(wil)) { plek = wil; history.replaceState(null, '', '/') }
  if (plek === 'spelen') spel = await vraag('/api/spel').catch(() => null)
  teken(); live()
}
document.addEventListener('visibilitychange', () => { if (!document.hidden && d && d.wie !== 'gast') begin() })
begin()
