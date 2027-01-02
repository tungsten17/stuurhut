import maakSpellen from '/spellen2.js'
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
  for (const x of kind.flat(9)) if (x !== null && x !== undefined && x !== false) e.append(x instanceof Node ? x : String(x))
  return e
}
async function vraag(pad, body) {
  const r = await fetch(met(pad), body ? { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(body) } : {})
  const j = await r.json().catch(() => ({}))
  if (!r.ok) { const e = new Error(j.fout || 'Er ging iets mis.'); e.code = r.status; e.info = j; throw e }
  return j
}
// Snel achter elkaar tikken mag: alles gaat op volgorde. Twee keer precies hetzelfde telt één keer.
let rij = Promise.resolve(), doenr = 0; const onderweg = new Map()
function doe(actie, eig = {}, zeg) {
  const wat = JSON.stringify([actie, eig]); if (onderweg.has(wat)) return Promise.resolve(null)
  const klus = rij.then(async () => {
    try { const r = await vraag('/api/doe', { actie, ...eig }); if (r.alles) d = r.alles; if (zeg) meld(zeg); return r } catch (e) { meld(e.message); return null } finally { onderweg.delete(wat); bezig = onderweg.size > 0; teken() }
  })
  onderweg.set(wat, klus); doenr++; bezig = true; rij = klus.catch(() => null); return klus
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
  uit.push(takenkaart())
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
/** De tablet aan de muur: alles in één oogopslag, in de stijl van de andere pagina's. */
function muur() {
  const nu = d.klusjes.filter(k => k.nu), straks = d.klusjes.filter(k => !k.nu), w = d.wedstrijd, tm = w.deze.m.punten, ta = w.deze.a.punten, som = tm + ta || 1, lijst = (d.taken || []).filter(t => !t.af)
  const klus = k => h('div.rij', {}, h('span.icoon', { 'aria-hidden': 'true' }, k.icoon), h('div.tekst', {}, h('b', {}, k.naam), h('span', { class: k.telaat ? 'laat' : 'stil' }, k.telaat ? k.telaat === 1 ? 'Stond er gisteren al' : `Al ${k.telaat} dagen te laat` : k.nu ? 'Vandaag' : wanneer(k.op))), k.nu && h('button.knop.klein', { onclick: () => wieDeed(k) }, 'Gedaan'))
  const ver = d.reis.km / d.reis.totaal * 100
  return [
    d.briefjes.length > 0 && h('section.prikbord', { 'aria-label': 'Briefjes' }, d.briefjes.slice(0, 6).map(b => h('div.briefje', { class: `briefje van-${b.wie}` }, h('p', {}, b.tekst), h('small', {}, `${naam(b.wie)}, ${wanneer(new Date(b.op).toLocaleDateString('sv')).toLowerCase()}`), h('button', { onclick: () => doe('briefjeweg', { id: b.id }), 'aria-label': 'Briefje weghalen' }, '✕')))),
    h('div.stapeltje', {}, kaart(nu.length ? 'Te doen' : 'Alles is gedaan', nu.map(klus), straks.slice(0, Math.max((lijst.length ? 3 : 4) - nu.length, 0)).map(klus)),
      lijst.length > 0 && kaart('Ons lijstje', lijst.slice(0, 4).map(t => h('label.taak', {}, h('input', { type: 'checkbox', onchange: () => doe('taakaf', { id: t.id, af: true }, 'Weer een minder.') }), h('span', {}, t.tekst))), lijst.length > 4 && h('p.stil', {}, `En nog ${lijst.length - 4}`))),
    h('div.stapeltje', {},
      kaart('Deze week', h('div.stand', {}, h('div', {}, h('div.n.m', {}, tm), naam('m')), h('span.stil', {}, 'tegen'), h('div', {}, h('div.n.a', {}, ta), naam('a'))), h('div.balk', { role: 'img', 'aria-label': `${tm} tegen ${ta}` }, h('i.bm', { style: { width: `${tm / som * 100}%` } }), h('i.ba', { style: { width: `${ta / som * 100}%` } }))),
      d.aftellen.length > 0 && kaart('Nog even', d.aftellen.slice(0, 3).map(a => h('div.nogeven', {}, h('strong', {}, a.nog <= 0 ? '🎉' : a.nog), h('div', {}, h('b', {}, `${a.icoon} ${a.titel}`), h('span.stil', {}, a.nog < 0 ? 'Geweest' : a.nog === 0 ? 'Vandaag!' : `${a.nog === 1 ? 'nachtje' : 'nachtjes'} slapen`)))))),
    h('div.heel.japan', {}, h('section.kaart', {}, h('div.regel', {}, h('h2', {}, 'Samen naar Japan'), h('span.stil', {}, `${getal(d.reis.km)} van ${getal(d.reis.totaal)} km${d.reis.volgende ? `, nog ${getal(d.reis.volgende.km)} tot ${d.reis.volgende.naam}` : '. Jullie zijn er!'}`)), h('div.weg', {}, h('i', { style: { width: `${Math.max(ver, .6)}%` } }), h('b', { style: { left: `${Math.min(Math.max(ver, 3), 97)}%` }, 'aria-hidden': 'true' }, '🚶')))),
  ].filter(Boolean)
}
/** Alles moet op de tablet passen zonder scrollen. Lukt dat niet, dan valt eerst het minst belangrijke weg. */
function passend() {
  const b = document.body, m = document.querySelector('main'); if (!tablet || !m) return
  b.classList.remove('krap1', 'krap2', 'krap3'); b.classList.toggle('muur', !d.koken); if (d.koken) return
  for (let i = 1; i <= 3 && m.scrollHeight > innerHeight + 1; i++) b.classList.add(`krap${i}`)
}
if (tablet) addEventListener('resize', () => d && passend())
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

// Huis
let sleept = false
/** Stuurt een knop door en laat meteen zien wat je koos. */
async function knopje(knop, waarde, vast) { vast?.(d.huis); teken(); try { await vraag('/api/doe', { actie: 'bedien', knop, waarde, stil: true }) } catch (e) { meld(e.message); ververs() } }
function schuif(tekst, knop, nu, vast, max = 100) {
  return h('label.schuif', {}, h('span', {}, tekst), h('input', { type: 'range', min: '1', max: String(max), value: String(Math.max(nu, 1)), oninput: () => { sleept = true }, onchange: e => { sleept = false; const v = Number(e.target.value); knopje(knop, v, x => vast(x, v)) } }))
}
function huis() {
  const x = d.huis
  if (!x) return [kaart('Even kijken', h('p.stil', {}, 'Ik vraag het huis hoe het erbij staat. Duurt dit lang, trek de pagina dan omlaag.')), labelkaart(), deurkaart(), kattenkaart(), extraKaart()]
  const lamp = (k, icoon, naam) => { const l = x[k]; return h('div.lamp', { class: `lamp${l.aan ? ' brandt' : ''}` }, h('button.schakel', { 'aria-pressed': String(l.aan), disabled: l.er ? null : '', onclick: () => knopje(k, !l.aan, y => { y[k].aan = !l.aan }) }, h('span.icoon', { 'aria-hidden': 'true' }, icoon), h('b', {}, naam), h('span', {}, !l.er ? 'Niet bereikbaar' : l.aan ? l.fel ? `Aan, ${l.fel}%` : 'Aan' : 'Uit')), l.aan && l.er && schuif('Felheid', k + '_fel', l.fel || 50, (y, v) => { y[k].fel = v })) }
  const scherm = (k, icoon, naam, extra) => h('div.lamp', { class: `lamp${x[k].aan ? ' brandt' : ''}` }, h('button.schakel', { 'aria-pressed': String(x[k].aan), onclick: () => knopje(k, !x[k].aan, y => { y[k].aan = !x[k].aan }) }, h('span.icoon', { 'aria-hidden': 'true' }, icoon), h('b', {}, naam), h('span', {}, x[k].aan ? 'Aan' : 'Uit')), x[k].aan && extra)
  const m = x.muziek
  return [
    deurkaart(),
    kaart('Haken', h('p.stil', { style: { marginBottom: '12px' } }, x.haken ? 'Het haaklicht staat aan. Tel rustig door.' : 'Fel licht bij de bank, zodat je de steken weer ziet.'), h('div.knoppen', { style: { marginTop: 0 } }, h(x.haken ? 'button.knop.licht' : 'button.knop', { 'aria-pressed': String(x.haken), onclick: () => knopje('haken', true, y => { y.haken = true }) }, '🧶 Anne is aan het haken'), h(x.haken ? 'button.knop' : 'button.knop.licht', { onclick: () => knopje('haken', false, y => { y.haken = false }) }, 'Anne is klaar met haken'))),
    kaart('Licht', h('div.lampen', {}, lamp('woonkamer', '🛋️', 'Woonkamer'), lamp('plafond', '💡', 'Plafondlamp'), lamp('keuken', '🍳', 'Keukenlamp'))),
    m && kaart(m.speelt ? 'Er speelt' : 'Muziek op pauze', h('p', { style: { fontWeight: 650, fontSize: '19px', overflowWrap: 'anywhere' } }, m.titel), h('p.stil', {}, [m.artiest, m.op && `op ${m.op}`].filter(Boolean).join(', ')),
      h('div.speler', {}, h('button', { 'aria-label': 'Vorige', onclick: () => knopje('muziek_vorige') }, '⏮'), h('button.groot', { 'aria-label': m.speelt ? 'Pauze' : 'Speel', onclick: () => knopje('muziek_speel', undefined, y => { y.muziek.speelt = !m.speelt }) }, m.speelt ? '⏸' : '▶'), h('button', { 'aria-label': 'Volgende', onclick: () => knopje('muziek_volgende') }, '⏭')), schuif('Volume', 'muziek_volume', m.volume, (y, v) => { y.muziek.volume = v }, 70)),
    kaart('Tv', h('div.lampen', {}, scherm('tv', '📺', 'Tv', h('div.knoppen', {}, h('button.knop.klein.licht', { onclick: () => knopje('tv_zachter') }, 'Zachter'), h('button.knop.klein.licht', { onclick: () => knopje('tv_harder') }, 'Harder'))),
      scherm('apple', '🍏', 'Apple TV', h('div', {}, x.apple.titel && h('p.stil', { style: { marginTop: '8px', overflowWrap: 'anywhere' } }, x.apple.titel), h('div.knoppen', {}, h('button.knop.klein.licht', { onclick: () => knopje('apple_speel', undefined, y => { y.apple.speelt = !x.apple.speelt }) }, x.apple.speelt ? 'Pauze' : 'Speel')))))),
    labelkaart(), kattenkaart(), extraKaart()]
}

// Labels
const labelkaart = () => kaart('Label printen', h('p.stil', {}, 'Kies de pdf van je verzendlabel. Hij wordt vanzelf bijgesneden, en je ziet eerst een voorbeeld.'), h('div.knoppen', {}, h('label.knop', {}, 'Kies een pdf', h('input', { type: 'file', accept: 'application/pdf,.pdf', class: 'verstopt', onchange: e => { const f = e.target.files[0]; e.target.value = ''; if (f) labelBlad(f) } }))))
async function stuurPdf(pad, f) {
  const r = await fetch(met(pad), { method: 'POST', headers: { 'Content-Type': 'application/pdf' }, body: f })
  if (!r.ok) throw new Error((await r.json().catch(() => ({}))).fout || 'Er ging iets mis.')
  return r
}
async function labelBlad(f) {
  if (f.size > 20e6) return meld('Deze pdf is te groot. Maximaal 20 MB.')
  const vak = h('div.labels', {}, h('p.stil', {}, 'Label maken…')), knop = h('button.knop', { disabled: '' }, 'Print label'), adressen = []
  const klaar = () => { adressen.forEach(URL.revokeObjectURL); dicht() }
  blad(h('h2', {}, 'Klopt dit?'), vak, h('div.knoppen', {}, knop, h('button.knop.licht', { onclick: klaar }, 'Annuleer')))
  try {
    let n = 1
    for (let i = 1; i <= n && !laag.hidden; i++) {
      const r = await stuurPdf(`/api/label/voorbeeld?label=${i}`, f), u = URL.createObjectURL(await r.blob()); adressen.push(u)
      if (i === 1) { n = Math.min(Number(r.headers.get('X-Labels')) || 1, 20); vak.replaceChildren(); knop.textContent = n === 1 ? 'Print label' : `Print ${n} labels` }
      vak.append(h('img', { src: u, alt: `Voorbeeld van label ${i}` }))
    }
    knop.disabled = false
    knop.onclick = async () => { knop.disabled = true; knop.textContent = 'Printen…'; try { const j = await (await stuurPdf('/api/label/print', f)).json(); klaar(); meld(j.labels === 1 ? 'Je label ligt bij de printer.' : `Je ${j.labels} labels liggen bij de printer.`) } catch (e) { knop.disabled = false; knop.textContent = 'Probeer opnieuw'; meld(e.message) } }
  } catch (e) { vak.replaceChildren(h('p.laat', {}, e.message)) }
}

// Lijstje voor samen
function takenkaart() {
  const vandaag = d.dag || nl2dag(), l = [...(d.taken || [])].sort((a, b) => !!a.af - !!b.af || (a.op || '9').localeCompare(b.op || '9') || a.sinds - b.sinds)
  const i = h('input', { type: 'text', maxlength: '200', placeholder: 'Wat moet er gebeuren?', 'aria-label': 'Nieuwe taak', enterkeyhint: 'done' })
  return kaart('Ons lijstje', !l.length && h('p.stil', { style: { marginBottom: '10px' } }, 'Leeg. Verdacht leeg.'), l.map(t => h('div.taak', { class: `taak${t.af ? ' af' : ''}` }, h('input', { type: 'checkbox', checked: !!t.af, 'aria-label': `${t.tekst} gedaan`, onchange: e => { e.target.blur(); doe('taakaf', { id: t.id, af: !t.af }, t.af ? null : 'Weer een minder.') } }),
    h('button', { onclick: () => taakBlad(t) }, h('span', {}, t.tekst), (t.voor || t.op) && h('span', { class: !t.af && t.op && t.op < vandaag ? 'laat' : 'stil' }, [t.voor && `voor ${naam(t.voor)}`, t.op && wanneer(t.op).toLowerCase()].filter(Boolean).join(', '))))),
    h('form.erbij', { onsubmit: async e => { e.preventDefault(); if (!i.value.trim()) return; const v = i.value; i.value = ''; i.blur(); await doe('taak', { tekst: v }) } }, i, h('button.knop', { type: 'submit', 'aria-label': 'Zet op het lijstje' }, '+')))
}
const nl2dag = () => new Date().toLocaleDateString('sv')
function taakBlad(t) {
  const i = h('textarea', { rows: '2', id: 'tt', maxlength: '200' }), v = h('select', { id: 'tv' }, [['', 'Wie tijd heeft'], ['m', naam('m')], ['a', naam('a')]].map(([w, n]) => h('option', { value: w, selected: w === t.voor }, n))), o = h('input', { type: 'date', id: 'to' }); i.value = t.tekst; o.value = t.op || ''
  blad(h('form', { onsubmit: async e => { e.preventDefault(); if (await doe('taak', { id: t.id, tekst: i.value, voor: v.value, op: o.value }, 'Bewaard.')) dicht() } }, h('h2', {}, 'Taak'), h('label', { for: 'tt' }, 'Wat moet er gebeuren?'), i, h('label', { for: 'tv' }, 'Voor wie?'), v, h('label', { for: 'to' }, 'Wanneer? (mag leeg)'), o, h('div.knoppen', {}, h('button.knop', { type: 'submit' }, 'Bewaar'), h('button.knop.licht.laat', { type: 'button', onclick: async () => { if (await doe('taakweg', { id: t.id }, 'Van het lijstje.')) dicht() } }, 'Verwijder'))))
}

// Eten: Picnic en recepten
let kookboek = null, kookfout = ''
async function haalRecepten() { try { kookboek = await vraag('/api/recepten'); kookfout = '' } catch (e) { kookfout = e.message } if (plek === 'eten' && laag.hidden) teken() }
function opEten() { haalRecepten(); vraag('/api/doe', { actie: 'picnic', kijk: true, stil: true }).catch(() => {}) }
function eten() {
  const p = d.picnic, r = kookboek
  return [
    kaart('Picnic', !p ? h('p.stil', {}, 'Ik kijk even in de wagen.') : !p.er ? h('p.stil', {}, 'Picnic geeft even geen antwoord.') : !p.n ? h('p.stil', {}, 'De wagen is leeg. Dat wordt toast.') : [h('p.stil', { style: { marginBottom: '6px' } }, `${p.n === 1 ? 'Er ligt 1 ding' : `Er liggen ${p.n} dingen`} in de wagen${p.totaal ? `, samen €\u00a0${p.totaal.toFixed(2).replace('.', ',')}` : ''}.`), h('ul.wagen', {}, p.items.map(x => h('li', {}, x)), p.n > p.items.length && h('li', {}, `en nog ${p.n - p.items.length}`))],
      h('div.knoppen', {}, h('button.knop', { onclick: picnicBlad }, 'Zet iets in de wagen')), h('p.stil', { style: { marginTop: '12px', fontSize: '14px' } }, 'Weghalen en bestellen gaat in de Picnic-app.')),
    koelkaart(), voorraadkaart(),
    kaart('Recepten', kookfout ? h('p.laat', {}, kookfout) : !r ? h('p.stil', {}, 'Ik blader door het kookboek.') : !r.gekoppeld ? (r.zelf ? koppelen() : h('p.stil', {}, `Het kookboek is nog niet gekoppeld. ${d.namen.m} moet dat een keer doen.`)) : [h('div.knoppen', { style: { marginTop: 0, marginBottom: '14px' } }, h('button.knop', { onclick: receptErbij }, 'Voeg een recept toe')), !r.recepten.length && h('p.stil', {}, 'Nog geen recepten. Plak een link en je hebt er een.'),
      (r.soorten || ['']).map(s => [s, r.recepten.filter(x => !s || x.soort === s)]).filter(([, l]) => l.length).map(([s, l]) => groep('recept', s, { Voorgerecht: '🥗', Hoofdgerecht: '🍽️', Nagerecht: '🍨', Overig: '🧂' }[s], l.length, () => h('div.recepten', {}, l.map(x => h('button.recept', { onclick: () => receptBlad(x.slug) }, x.foto ? h('img', { src: receptFoto(x), alt: '', loading: 'lazy' }) : h('span.icoon', { 'aria-hidden': 'true' }, '🍲'), h('b', {}, x.naam), h('span', {}, [x.tijd, x.personen && `${x.personen} personen`].filter(Boolean).join(', ')))))))])]
}
/// Een duidelijke kop met daaronder wat erbij hoort. Dicht blijft dicht, ook de volgende keer.
function groep(wat, titel, icoon, n, inhoud) {
  if (!titel) return inhoud()
  const k = `dicht-${wat}-${titel}`; let is = false; try { is = localStorage.getItem(k) === 'ja' } catch { /* dan open */ }
  return h('details.groep', { class: `groep g${wat === 'plek' ? { Koelkast: 1, Keukenkast: 2, Woonkamerkastjes: 3 }[titel] || 4 : { Voorgerecht: 4, Hoofdgerecht: 2, Nagerecht: 5, Overig: 1 }[titel] || 1}`, open: !is, ontoggle: e => onthoud(k, e.target.open ? 'nee' : 'ja') }, h('summary', {}, h('span', { 'aria-hidden': 'true' }, icoon), h('b', {}, titel), h('i', {}, n)), inhoud())
}
// Koelkast en voorraad
let kijkt = false
function koelkaart() {
  const k = d.koelkast, knop = h('label.knop', { 'aria-disabled': String(kijkt) }, kijkt ? 'Even in de koelkast kijken…' : k ? '📷 Nieuwe foto' : '📷 Maak een foto', h('input.verstopt', { type: 'file', accept: 'image/*', disabled: kijkt || null, onchange: async e => {
    const f = e.target.files[0]; e.target.value = ''; if (!f || kijkt) return; kijkt = true; teken()
    try { const r = await fetch(met('/api/koelkast'), { method: 'POST', headers: { 'Content-Type': 'image/jpeg' }, body: await kleiner(f) }); if (!r.ok) throw new Error((await r.json().catch(() => ({}))).fout || 'Er ging iets mis.'); d = await vraag('/api/alles'); meld('Er zijn drie ideeën.') } catch (x) { meld(x.message) } finally { kijkt = false; teken() }
  } }))
  return kaart('Wat ligt er nog?', !k ? h('p.stil', {}, 'Doe de koelkast open en maak een foto. Je krijgt drie ideeën voor vanavond, en jullie zien ze allebei.') : [h('p.stil', {}, `Foto van ${naam(k.van)}, ${nl({ weekday: 'long', hour: '2-digit', minute: '2-digit' }, k.op)}`),
    k.gerechten.map(g => h('button.idee', { onclick: () => ideeBlad(g) }, h('b', {}, g.naam), h('span', {}, g.waarom), g.mist.length ? h('span.mist', {}, `Nog nodig: ${g.mist.join(', ')}`) : h('span.mist', {}, 'Je hebt alles al'))),
    k.zie.length ? h('details.dossier', { open: !!open.zie, ontoggle: e => { open.zie = e.target.open } }, h('summary', {}, `Dit lag erin (${k.zie.length})`), h('p', { style: { lineHeight: 1.5 } }, k.zie.join(', ')), h('div.knoppen', {}, h('button.knop.klein.licht', { onclick: async () => { for (const x of k.zie) await doe('voorraadbij', { naam: x, plek: 'Koelkast' }); meld('Staat bij de voorraad.') } }, 'Zet in de voorraad'))) : null],
    h('div.knoppen', {}, knop), h('p.stil', { style: { marginTop: '10px', fontSize: '13px' } }, 'De foto gaat naar de AI-dienst van het huis en wordt hier niet bewaard.'))
}
function ideeBlad(g) {
  blad(h('h2', {}, g.naam), h('p', {}, g.waarom), g.mist.length ? [h('h3', {}, 'Nog nodig'), h('p', {}, g.mist.join(', ')), h('div.knoppen', {}, h('button.knop', { onclick: async () => { if (await doe('picnic', { producten: g.mist }, 'Het gaat in de wagen. Kijk zo even of het klopt.')) dicht() } }, 'Zet in Picnic'))] : null, g.nodig?.length ? [h('h3', {}, 'Wat gaat erin'), h('p', {}, g.nodig.join(', '))] : null, g.stappen.length ? [h('h3', {}, 'Zo maak je het'), h('ol.stappen', {}, g.stappen.map(s => h('li', {}, s)))] : null,
    h('div.knoppen', {}, h('button.knop.licht', { onclick: async () => { try { await vraag('/api/recept/bewaar', { naam: g.naam, personen: 2, nodig: g.nodig?.length ? g.nodig : g.mist, stappen: g.stappen }); dicht(); meld('Staat bij de recepten.'); haalRecepten() } catch (e) { meld(e.message) } } }, 'Bewaar als recept'), h('button.knop.licht', { onclick: dicht }, 'Sluit')))
}
function voorraadkaart() {
  const l = d.voorraad || [], plekken = d.plekken || [], per = [...plekken, ...new Set(l.map(v => v.plek).filter(p => !plekken.includes(p)))].map(p => [p, l.filter(v => v.plek === p)]).filter(([, x]) => x.length)
  const datum = v => { if (!v.houdbaar) return null; const n = dagen(v.houdbaar); return h('span', { class: n < 0 ? 'laat' : n <= 3 ? 'bijna' : 'stil' }, n < 0 ? 'Over de datum' : n === 0 ? 'Vandaag op' : n === 1 ? 'Morgen op' : `Goed tot ${nl({ day: 'numeric', month: 'long' }, v.houdbaar)}`) }
  const on = d.onbekend || []
  return kaart('Voorraad', h('div.knoppen', { style: { marginBottom: '14px' } }, h('button.knop', { onclick: scanBlad }, '📷 Scan streepjescodes')), on.length > 0 && [h('h3.plek', {}, 'Nog een naam geven'), on.map(x => h('div.rij', {}, h('button.tekst', { style: { textAlign: 'left' }, onclick: () => formulier('Wat is dit?', [['naam', `Naam bij ${x.code}`], ['aantal', 'Hoeveel?', 'number'], ['plek', 'Waar ligt het?', d.plekken], ['houdbaar', 'Goed tot (mag leeg)', 'date']], 'voorraadbij', { code: x.code, aantal: x.aantal, plek: x.plek, onbekend: x.id }, 'Genoteerd. De volgende keer herken ik hem.') }, h('b', {}, `${x.aantal > 1 ? `${x.aantal} × ` : ''}${x.code}`), h('span.stil', {}, `${x.plek}. Tik om een naam te geven`)), h('button.knop.klein.licht', { 'aria-label': `Haal ${x.code} weg`, onclick: () => doe('onbekendweg', { id: x.id }, 'Weg.') }, 'Weg')))], !l.length && !on.length && h('p.stil', {}, 'Nog niets genoteerd. Of de kast is echt leeg.'), per.map(([p, x]) => groep('plek', p, { Koelkast: '🧊', Keukenkast: '🥫', Woonkamerkastjes: '🛋️' }[p] || (/vries|vriez/i.test(p) ? '❄️' : '📦'), x.length, () => x.map(v => h('div.rij', {}, h('button.tekst', { style: { textAlign: 'left' }, onclick: () => voorraadBlad(v) }, h('b', {}, `${v.aantal > 1 ? `${v.aantal} × ` : ''}${v.naam}`), datum(v)), h('button.knop.klein.licht', { 'aria-label': `${v.naam} is op`, onclick: () => doe('voorraadaf', { id: v.id }, v.aantal > 1 ? 'Eentje eraf.' : 'Op is op.') }, 'Op'))))), h('div.knoppen', {}, h('button.knop.licht', { onclick: () => voorraadBlad({ plek: 'Koelkast', aantal: 1 }) }, 'Zet iets in de voorraad')))
}
function voorraadBlad(v) { formulier(v.id ? 'Aanpassen' : 'In de voorraad', [['naam', 'Wat is het?'], ['aantal', 'Hoeveel?', 'number'], ['plek', 'Waar ligt het?', d.plekken || []], ['houdbaar', 'Goed tot (mag leeg)', 'date']], 'voorraadbij', v, 'Genoteerd.', v.id ? () => doe('voorraadaf', { id: v.id, alles: true }, 'Weg.') : null) }
// Streepjescodes scannen, zoveel als je wilt achter elkaar
let scanplek = 'Koelkast', scanlijst = [], scanstil = false, lezer = null
try { scanplek = localStorage.getItem('scanplek') || scanplek; scanstil = localStorage.getItem('scanstil') === 'ja' } catch { /* mag niet, dan gewoon de koelkast */ }
/// Safari kan zelf geen streepjescodes lezen. Dan halen we een lezer van onze eigen server.
async function scanlezer() {
  if (lezer) return lezer
  try { if ('BarcodeDetector' in window && (await BarcodeDetector.getSupportedFormats()).includes('ean_13')) { const l = new BarcodeDetector({ formats: ['ean_13', 'ean_8', 'upc_a'] }); return lezer = async doek => (await l.detect(doek))[0]?.rawValue } } catch { /* dan de eigen lezer */ }
  if (!window.ZXingWASM) await new Promise((ja, nee) => { const s = document.createElement('script'); s.src = met('/lezer.js'); s.onload = ja; s.onerror = () => { s.remove(); nee(new Error('De scanner laadt niet. Probeer het nog eens.')) }; document.head.append(s) })
  await ZXingWASM.prepareZXingModule({ overrides: { locateFile: () => met('/lezer.wasm') }, fireImmediately: true })
  return lezer = async doek => (await ZXingWASM.readBarcodes(doek.getContext('2d').getImageData(0, 0, doek.width, doek.height), { formats: ['EAN13', 'EAN8', 'UPCA'], tryHarder: true, maxNumberOfSymbols: 1 }))[0]?.text
}
const scangeluid = wat => { if (scanstil) return; if (wat === 'tik') return toon(1700, .05, 'square', .05); if (wat === 'ja') return wijsje([[988, 0, .1], [1319, 90, .22]], 'sine', .3); wijsje([[233, 0, .16], [175, 190, .32]], 'sawtooth', .13) }
function scanBlad() {
  try { piep ||= new (window.AudioContext || window.webkitAudioContext)(); piep.resume() } catch { /* dan zonder geluid */ }
  let leeft = true, spoor = null, lamp = false
  const video = h('video', { playsinline: true, muted: true, autoplay: true }), doek = document.createElement('canvas'), uitleg = h('p.scanuitleg', {}, 'Camera starten…'), lijst = h('div.scanlijst'), flits = h('div.scanflits'), tel = h('b'), lampknop = h('button.knop.klein.licht', { hidden: true, onclick: async () => { lamp = !lamp; try { await spoor.applyConstraints({ advanced: [{ torch: lamp }] }) } catch { lamp = false } lampknop.textContent = lamp ? '🔦 Uit' : '🔦 Lamp' } }, '🔦 Lamp')
  const geluid = h('button.knop.klein.licht', { onclick: () => { scanstil = !scanstil; onthoud('scanstil', scanstil ? 'ja' : 'nee'); geluid.textContent = scanstil ? '🔇 Stil' : '🔊 Geluid'; scangeluid('ja') } }, scanstil ? '🔇 Stil' : '🔊 Geluid')
  const plekken = h('div.plekkeus', { role: 'group', 'aria-label': 'Waar ligt het?' }), erbij = h('div.plekbij'), zetplek = () => {
    plekken.replaceChildren(...(d.plekken || []).map(p => h('button', { 'aria-pressed': String(p === scanplek), onclick: () => { scanplek = p; onthoud('scanplek', p); erbij.replaceChildren(); zetplek() } }, p.replace('kastjes', '\u00adkastjes'))), h('button', { 'aria-label': 'Nieuwe plek', onclick: nieuwplek }, '+ Plek'))
    if ((d.eigenplekken || []).includes(scanplek) && !erbij.firstChild) erbij.replaceChildren(h('button.tekst.stil', { onclick: async () => { const p = scanplek; if (confirm(`${p} weghalen? Wat er ligt, gaat naar de keukenkast.`) && await doe('plekweg', { naam: p })) { scanplek = 'Keukenkast'; onthoud('scanplek', scanplek); erbij.replaceChildren(); zetplek() } } }, `Haal ${scanplek} weg als plek`))
  }, nieuwplek = () => {
    const i = h('input', { type: 'text', maxlength: '24', placeholder: 'Bijvoorbeeld Vriezer', 'aria-label': 'Naam van de plek', enterkeyhint: 'done' })
    erbij.replaceChildren(h('form', { onsubmit: async e => { e.preventDefault(); const n = i.value.trim(); if (!n) return; i.blur(); if (await doe('plekbij', { naam: n })) { scanplek = d.plekken.find(p => p.toLowerCase() === n.toLowerCase()) || scanplek; onthoud('scanplek', scanplek); erbij.replaceChildren(); zetplek() } } }, i, h('button.knop.klein', { type: 'submit' }, 'Maak'))); i.focus()
  }
  if (!(d.plekken || []).includes(scanplek)) scanplek = d.plekken?.[0] || 'Koelkast'; scanlijst = []
  const toonlijst = () => {
    const typt = lijst.contains(document.activeElement) && document.activeElement.matches('input') ? document.activeElement : null, n = scanlijst.reduce((x, y) => x + y.n, 0); tel.textContent = n ? `${n} gescand` : ''
    lijst.replaceChildren(...scanlijst.map(r => {
      if (r.klas === 'nee' && !r.vak) { r.vak = h('input', { type: 'text', maxlength: '80', placeholder: 'Wat is het?', 'aria-label': `Naam voor ${r.code}`, enterkeyhint: 'done' }) }
      const minder = async () => { if (r.bezig) return; r.bezig = true; const ok = r.klas === 'ja' ? await doe('voorraadaf', { id: r.id }) : await doe('onbekendweg', { id: r.id, een: true }); r.bezig = false; if (ok && --r.n <= 0) scanlijst = scanlijst.filter(x => x !== r); toonlijst() }
      return h('div.scanrij', { class: `scanrij ${r.klas}` }, h('span', { 'aria-hidden': 'true' }, r.klas === 'ja' ? '✓' : r.klas === 'nee' ? '?' : '…'),
        r.klas === 'nee' ? h('form', { onsubmit: async e => { e.preventDefault(); const t = r.vak.value.trim(); if (!t || r.bezig) return; r.bezig = true; document.activeElement?.blur(); if (await doe('voorraadbij', { naam: t, code: r.code, plek: r.plek, aantal: r.n, onbekend: r.id })) { r.klas = 'ja'; r.naam = t; r.id = d.voorraad.find(v => v.code === r.kern && v.plek === r.plek)?.id; scangeluid('ja') } r.bezig = false; toonlijst() } }, h('small', {}, `Onbekend, ${r.code}${r.stuk ? '. Opzoeken lukte niet, ik probeer het straks nog eens' : ''}`), h('div', {}, r.vak, h('button.knop.klein', { type: 'submit' }, 'Bewaar')))
          : h('div', {}, h('b', {}, r.klas === 'zoek' ? 'Opzoeken…' : r.klas === 'fout' ? 'Niet gelukt' : r.naam), h('small', {}, r.klas === 'fout' ? r.reden : [r.merk, r.plek].filter(Boolean).join(', '))),
        r.klas === 'fout' ? h('button.knop.klein.licht', { onclick: () => { scanlijst = scanlijst.filter(x => x !== r); stuur(r.code, r.zet, r.plek) } }, 'Opnieuw') : h('div.scantel', {}, h('button', { 'aria-label': 'Eentje minder', disabled: r.klas === 'zoek' || null, onclick: minder }, '−'), h('b', {}, r.n), h('button', { 'aria-label': 'Eentje meer', disabled: r.klas === 'zoek' || null, onclick: () => stuur(r.code, null, r.plek) }, '+')))
    })); if (typt?.isConnected) typt.focus({ preventScroll: true })
  }
  async function stuur(code, zet, plek = scanplek) {
    zet ||= crypto.randomUUID?.() || `${Date.now()}-${Math.random()}`; scangeluid('tik')
    let r = scanlijst.find(x => x.code === code && x.plek === plek && x.klas !== 'fout'); if (r) { r.n++; scanlijst = [r, ...scanlijst.filter(x => x !== r)] } else { r = { code, plek, n: 1, klas: 'zoek', zet }; scanlijst.unshift(r) } toonlijst()
    try {
      const u = await vraag('/api/scan', { code, plek, zet }); r.kern = u.code; r.id = u.id; r.naam = u.naam; r.merk = u.merk; r.stuk = u.stuk; r.klas = u.bekend ? 'ja' : 'nee'; scangeluid(r.klas); flits.className = 'scanflits ' + r.klas; void flits.offsetWidth; flits.classList.add('aan'); navigator.vibrate?.(u.bekend ? 40 : [60, 60, 60])
    } catch (e) { r.n--; if (r.n > 0) meld(e.message); else { r.n = 1; r.klas = 'fout'; r.reden = e.message; r.zet = zet } scangeluid('nee') }
    toonlijst()
  }
  const sluit = () => { leeft = false; video.srcObject?.getTracks().forEach(t => t.stop()); dicht(); ververs() }
  zetplek(); toonlijst()
  blad(h('div.scankop', {}, h('h2', {}, 'Scannen'), tel), plekken, erbij, h('div.scanbeeld', {}, video, h('div.scanlijn'), flits, uitleg), h('div.knoppen', {}, geluid, lampknop, h('button.knop.klein', { onclick: sluit }, 'Klaar')), lijst); laag.querySelector('.blad')?.classList.add('scan')
  const gezien = new Map(); let vorige = ''
  ;(async () => {
    try {
      if (!navigator.mediaDevices?.getUserMedia) throw new Error('Scannen kan alleen via het beveiligde adres van de site.')
      const beeld = navigator.mediaDevices.getUserMedia({ audio: false, video: { facingMode: 'environment', width: { ideal: 1920 }, height: { ideal: 1080 } } }), [stroom, lees] = await Promise.all([beeld, scanlezer().catch(async e => { (await beeld.catch(() => null))?.getTracks().forEach(t => t.stop()); throw e })])
      if (!leeft || !video.isConnected) return stroom.getTracks().forEach(t => t.stop())
      video.srcObject = stroom; spoor = stroom.getVideoTracks()[0]; await video.play().catch(() => 0); uitleg.textContent = 'Houd de streepjescode voor de camera'; try { lampknop.hidden = !spoor.getCapabilities?.().torch; await spoor.applyConstraints({ advanced: [{ focusMode: 'continuous' }] }) } catch { /* oudere telefoon */ }
      while (leeft && video.isConnected) {
        // Typ je net een naam, dan wacht de camera even.
        if (video.videoWidth && !document.hidden && !document.activeElement?.closest('.scanlijst input, .plekbij input')) {
          // Alleen het middelste stuk. Dat is sneller, en je scant niet per ongeluk het pak ernaast.
          const b = video.videoWidth, hg = video.videoHeight, sb = Math.round(b * .86), sh = Math.round(Math.min(hg * .6, sb * .7)), schaal = Math.min(1, 1100 / sb); doek.width = Math.round(sb * schaal); doek.height = Math.round(sh * schaal); doek.getContext('2d', { willReadFrequently: true }).drawImage(video, (b - sb) / 2, (hg - sh) / 2, sb, sh, 0, 0, doek.width, doek.height)
          const code = await lees(doek).catch(() => null), nu = Date.now()
          if (code && /^\d{8,14}$/.test(code)) { const t = gezien.get(code) || 0; if (nu - t < 1500) gezien.set(code, nu); else if (vorige === code) { gezien.set(code, nu); uitleg.hidden = true; stuur(code) } } vorige = code || ''
        }
        await new Promise(r => setTimeout(r, 70))
      }
      stroom.getTracks().forEach(t => t.stop()); ververs()
    } catch (e) { uitleg.hidden = false; uitleg.textContent = e.name === 'NotAllowedError' ? 'De camera mag niet. Sta hem toe bij de instellingen van Safari, en probeer het opnieuw.' : e.name === 'NotFoundError' ? 'Ik vind geen camera.' : e.message || 'De camera start niet.' }
  })()
}
function koppelen() {
  const i = h('input', { type: 'password', id: 'sleutel', autocomplete: 'off', placeholder: 'Sleutel van Mealie' })
  return h('div', {}, h('p.stil', { style: { marginBottom: '12px' } }, 'Eenmalig: open Mealie, tik op je naam, dan Profiel en API-tokens. Maak er een met de naam Samen en plak hem hier. Hij blijft op je eigen server.'), h('label', { for: 'sleutel' }, 'Sleutel'), i, h('div.knoppen', {}, h('button.knop', { onclick: async () => { try { await vraag('/api/koppel', { sleutel: i.value.trim() }); i.value = ''; meld('Het kookboek is gekoppeld.'); haalRecepten() } catch (e) { meld(e.message) } } }, 'Koppel')))
}
function picnicBlad() {
  const i = h('input', { id: 'product', type: 'text', maxlength: '60', placeholder: 'Bijvoorbeeld halfvolle melk', enterkeyhint: 'done' }), n = h('select', { id: 'aantal' }, [1, 2, 3, 4, 5, 6, 8, 10].map(x => h('option', {}, x)))
  blad(h('form', { onsubmit: async e => { e.preventDefault(); if (await doe('picnic', { product: i.value, aantal: Number(n.value) }, `${i.value.trim()} gaat in de wagen.`)) dicht() } }, h('h2', {}, 'In de wagen'), h('label', { for: 'product' }, 'Wat heb je nodig?'), i, h('label', { for: 'aantal' }, 'Aantal'), n, h('p.stil', { style: { margin: '12px 0' } }, 'Picnic kiest het eerste product dat past, dus schrijf het precies op en kijk daarna in de lijst.'), h('div.knoppen', {}, h('button.knop', { type: 'submit' }, 'Zet erin'), h('button.knop.licht', { type: 'button', onclick: dicht }, 'Annuleer'))))
}
/** Uit een gedeelde tekst alleen de link: van http tot de eerste spatie, zonder punt of haakje erachter. */
const alleenLink = t => (t.match(/https?:\/\/[^\s<>"]+/i)?.[0] || '').replace(/[.,;:!?)\]'”’]+$/, '')
function receptErbij() {
  const i = h('input', { id: 'link', type: 'text', inputmode: 'url', maxlength: '3000', placeholder: 'https://', autocapitalize: 'none', autocomplete: 'off', oninput: e => { const l = alleenLink(e.target.value); if (l && /\s/.test(e.target.value.trim())) e.target.value = l } }), k = h('button.knop', { type: 'submit' }, 'Haal op')
  blad(h('form', { onsubmit: async e => { e.preventDefault(); k.disabled = true; k.textContent = 'Lezen en vertalen…'; try { const r = await vraag('/api/recept', { link: i.value }); dicht(); meld(r.al ? 'Deze stond er al in.' : 'Het recept staat erin.'); await haalRecepten(); receptBlad(r.slug) } catch (x) { meld(x.message); if (x.info?.plakken) return bewerkBlad(leeg(x.info.link), 0, 1); k.disabled = false; k.textContent = 'Haal op' } } }, h('h2', {}, 'Recept toevoegen'), h('label', { for: 'link' }, 'Link van het recept'), i,
    h('div.knoppen', {}, k, navigator.clipboard?.readText && h('button.knop.licht', { type: 'button', onclick: async () => { try { i.value = (t => alleenLink(t) || t.trim().slice(0, 900))(await navigator.clipboard.readText()) } catch { meld('Plakken mag niet van je telefoon. Houd het vak ingedrukt.') } } }, 'Plak'), h('button.knop.licht', { type: 'button', onclick: dicht }, 'Annuleer')), h('p.stil', { style: { marginTop: '16px' } }, 'Geen link, of werkt hij niet? Plak dan de tekst, of typ het recept zelf.'), h('div.knoppen', {}, h('button.knop.licht', { type: 'button', onclick: () => bewerkBlad(leeg(''), 0, 1) }, 'Plak tekst of typ zelf'))))
}
const receptFoto = x => met(`/api/recept/foto?id=${x.id}&v=${encodeURIComponent(x.foto)}`)
// Hoeveelheden omrekenen: alleen het getal vooraan de regel, en netjes met breuken.
const BREUK = { '½': 1 / 2, '¼': 1 / 4, '¾': 3 / 4, '⅓': 1 / 3, '⅔': 2 / 3, '⅛': 1 / 8 }, GETAL = '(?:\\d+\\s+\\d+/\\d+|\\d+/\\d+|\\d+\\s?[½¼¾⅓⅔⅛]|\\d+[.,]\\d+|\\d+|[½¼¾⅓⅔⅛])'
const waarde = t => t.replace(/[½¼¾⅓⅔⅛]/g, c => ' ' + BREUK[c]).trim().split(/\s+/).reduce((n, d) => { const [a, b] = d.replace(',', '.').split('/').map(Number); return n + (b ? a / b : a) }, 0)
function mooi(n) { if (n >= 100) return String(Math.round(n / 5) * 5); if (n >= 10) return String(Math.round(n)); const heel = Math.floor(n + .04), rest = n - heel; if (heel && Math.abs(rest) <= .04) return String(heel); const b = Object.entries(BREUK).find(([, v]) => Math.abs(v - rest) < .035); return b ? (heel || '') + b[0] : String(Math.max(Math.round(n * 10) / 10, .1)).replace('.', ',') }
function schaal(t, f) {
  if (f === 1) return t
  const vlak = t.replace(/[⁰¹²³⁴⁵⁶⁷⁸⁹]/g, c => '⁰¹²³⁴⁵⁶⁷⁸⁹'.indexOf(c)).replace(/[₀-₉]/g, c => c.charCodeAt(0) - 0x2080).replace(/⁄/g, '/')
  return vlak.replace(new RegExp(`^(\\s*(?:ca\\.?|circa|ongeveer|about)?\\s*)(${GETAL})(?:(\\s*(?:-|–|tot|to)\\s*)(${GETAL}))?(?![\\d%/.,])`, 'i'), (_, voor, a, streep, b) => voor + mooi(waarde(a) * f) + (b ? streep + mooi(waarde(b) * f) : ''))
}
async function kleiner(f) {
  const u = URL.createObjectURL(f)
  try {
    const i = new Image(); i.src = u; await i.decode(); const s = Math.min(1600 / Math.max(i.naturalWidth, i.naturalHeight), 1), c = document.createElement('canvas'); c.width = Math.round(i.naturalWidth * s); c.height = Math.round(i.naturalHeight * s); c.getContext('2d').drawImage(i, 0, 0, c.width, c.height)
    return await new Promise((ja, nee) => c.toBlob(b => b ? ja(b) : nee(), 'image/jpeg', .85))
  } catch { throw new Error('Deze foto kan ik niet lezen.') } finally { URL.revokeObjectURL(u) }
}
/** Een foto kiezen of maken, en meteen bij het recept zetten. */
function fotoKnop(x, klaar) {
  const t = h('span', {}, x.foto ? '📷 Andere foto' : '📷 Voeg een foto toe')
  return h('label.knop.licht', {}, t, h('input.verstopt', { type: 'file', accept: 'image/*', onchange: async e => {
    const f = e.target.files[0]; e.target.value = ''; if (!f) return; const eerst = t.textContent; t.textContent = 'Foto opslaan…'
    try { const r = await fetch(met('/api/recept/nieuwefoto?naam=' + encodeURIComponent(x.slug)), { method: 'POST', headers: { 'Content-Type': 'image/jpeg' }, body: await kleiner(f) }); if (!r.ok) throw new Error((await r.json().catch(() => ({}))).fout || 'Er ging iets mis.'); meld('De foto staat erbij.'); haalRecepten(); klaar() } catch (y) { t.textContent = eerst; meld(y.message) }
  } }))
}
async function receptBlad(slug, voor) {
  let x; try { x = await vraag('/api/recept?naam=' + encodeURIComponent(slug)) } catch (e) { return meld(e.message) }
  let n = voor || x.personen; const basis = x.personen, deel = () => basis ? n / basis : 1
  const hok = x.nodig.map(() => h('input', { type: 'checkbox' })), regel = x.nodig.map(g => h('span', {}, g.tekst)), k = h('button.knop', { disabled: '' }, 'Zet in Picnic'), tel = () => { const n = hok.filter(c => c.checked).length; k.disabled = !n; k.textContent = n ? `Zet ${n} in Picnic` : 'Zet in Picnic' }
  const aantal = h('b', { 'aria-live': 'polite' }), zet = m => { n = Math.min(Math.max(m, 1), 50); aantal.textContent = n === 1 ? '1 persoon' : `${n} personen`; regel.forEach((r, i) => { r.textContent = schaal(x.nodig[i].tekst, deel()) }) }
  k.onclick = async () => { if (await doe('picnic', { producten: x.nodig.filter((_, i) => hok[i].checked).map(g => g.product) }, 'Het gaat in de wagen. Kijk zo even of het klopt.')) dicht() }
  blad(x.foto && h('img.receptfoto', { src: receptFoto(x), alt: '' }), h('h2', {}, x.naam), x.tijd && h('p.stil', {}, x.tijd), h('label.soort', {}, 'Soort', h('select', { onchange: async e => { try { await vraag('/api/recept/soort', { slug: x.slug, soort: e.target.value }); meld(`Staat nu bij ${e.target.value.toLowerCase()}.`); haalRecepten() } catch (f) { e.target.value = x.soort; meld(f.message) } } }, (kookboek?.soorten || [x.soort]).map(s => h('option', { selected: s === x.soort }, s)))),
    basis ? h('div.teller', {}, h('button', { 'aria-label': 'Minder personen', onclick: () => zet(n - 1) }, '−'), aantal, h('button', { 'aria-label': 'Meer personen', onclick: () => zet(n + 1) }, '+')) : null,
    h('div.knoppen', {}, fotoKnop(x, () => receptBlad(slug, n))),
    x.nodig.length ? [h('h3', {}, 'Nodig'), h('p.stil', { style: { fontSize: '14px' } }, 'Vink aan wat je niet in huis hebt.'), x.nodig.map((g, i) => h('label.nodig', {}, hok[i], regel[i])), h('div.knoppen', {}, k)] : null,
    x.stappen.length ? [h('h3', {}, 'Zo maak je het'), h('ol.stappen', {}, x.stappen.map(s => h('li', {}, s)))] : null,
    h('div.knoppen', {}, x.link && h('a.knop.licht', { href: x.link, target: '_blank', rel: 'noreferrer' }, 'Bekijk de site'), h('button.knop.licht', { onclick: dicht }, 'Sluit')))
  laag.querySelector('.hoek').prepend(h('button.kruis', { type: 'button', 'aria-label': 'Bewerk dit recept', onclick: () => bewerkBlad(x, n, deel()) }, '✏️'))
  if (basis) zet(n); hok.forEach(c => c.addEventListener('change', tel)); laag.firstChild.scrollTop = 0
}
const leeg = link => ({ slug: '', naam: '', tijd: '', personen: 0, link, nodig: [], stappen: [] })
/** Haalt uit gekopieerde tekst de ingrediënten en stappen. Je kijkt het daarna zelf na. */
function ontleed(t) {
  const r = t.split('\n').map(s => s.replace(/^[\s•▢☐*·-]+(?=\S)/, '').replace(/\s+/g, ' ').trim()).filter(Boolean), zoek = (re, van = 0) => r.findIndex((s, i) => i >= van && s.length < 45 && re.test(s))
  const a = zoek(/^(ingredi[eë]nten|ingredients|dit heb je nodig|benodigdheden|nodig)\b/i), b = zoek(/^(bereiding|bereidingswijze|aan de slag|zo maak je|instructies|werkwijze|instructions|directions|method|preparation)/i, a + 1), c = b < 0 ? -1 : zoek(/^(voedingswaarden?|voeding|nutrition|tips?|variatietip|combinatietip|bewaartip|reacties|beoordelingen|comments|notes|ook lekker|meer recepten|dit vind je)\b/i, b + 1)
  const maat = new RegExp(`^${GETAL}\\s*(gram|gr|g|kg|ml|cl|dl|l|liter|el|tl|eetlepels?|theelepels?|stuks?|teen|teentjes?|blik(je)?s?|zak(je)?s?|pak(je)?s?|bos(je)?s?|takjes?|snuf(je)?)?$`, 'i'), ruis = /^(\d+\s*(personen|pers\.?|porties|servings?)|personen|min(der)?|plus|meer|[-+]|voeg .*toe.*|zet .*lijst.*|alles selecteren|bestel.*|bekijk.*|aanbieding|bonus)$/i
  const nodig = []; let los = ''; for (const s of a < 0 ? [] : r.slice(a + 1, b < 0 ? undefined : b)) { if (ruis.test(s)) continue; if (maat.test(s)) { los = s; continue } nodig.push(los ? `${los} ${s}` : s); los = '' }
  const stappen = b < 0 ? [] : r.slice(b + 1, c < 0 ? undefined : c).filter(s => !/^(stap\s*)?\d+\.?$/i.test(s) && s.length > 3).map(s => s.replace(/^(stap\s*)?\d+[.):]\s*/i, ''))
  const p = t.match(/(\d+)\s*(personen|pers\b|porties|servings)/i), m = t.match(/(\d+)\s*(min\b|minuten|minutes)/i)
  return { naam: a > 0 ? r.slice(0, a).find(s => s.length > 5 && s.length < 90 && !/\d+\s*(min|pers|kcal|uur)|^(home|recepten|menu|inloggen|zoeken|allerhande)/i.test(s)) || '' : '', nodig: nodig.slice(0, 60), stappen: stappen.slice(0, 40), personen: p?.[1] || '', tijd: m ? `${m[1]} minuten` : '' }
}
function bewerkBlad(x, n, deel) {
  const veld = (id, naam, e, uitleg) => { e.id = id; return [h('label', { for: id }, naam), uitleg && h('p.stil', { style: { fontSize: '14px', margin: '0 0 6px' } }, uitleg), e] }
  const nodig = x.nodig.map(g => schaal(g.tekst, deel)), hoog = (l, breed) => Math.min(Math.max(l.reduce((s, t) => s + Math.ceil((t.length + 1) / breed), 1), 4), 16)
  const naam = h('input', { type: 'text', maxlength: '150' }), pers = h('input', { type: 'number', inputmode: 'numeric', min: '0', max: '50' }), tijd = h('input', { type: 'text', maxlength: '60', placeholder: 'Bijvoorbeeld 30 minuten' })
  const ing = h('textarea', { rows: String(hoog(nodig, 34)) }), stap = h('textarea', { rows: String(hoog(x.stappen.flatMap(s => [s, '']), 34)) }), k = h('button.knop', { type: 'submit' }, 'Bewaar')
  naam.value = x.naam; pers.value = n || ''; tijd.value = x.tijd; ing.value = nodig.join('\n'); stap.value = x.stappen.map(s => s.replace(/\n\s*\n/g, '\n')).join('\n\n')
  const eerst = [ing.value, stap.value], nieuw = !x.slug, plak = nieuw && h('textarea', { rows: '3', placeholder: 'Plak hier alles tegelijk', oninput: () => { const o = ontleed(plak.value); if (!o.nodig.length && !o.stappen.length) return; naam.value ||= o.naam; pers.value ||= o.personen; tijd.value ||= o.tijd; ing.value = o.nodig.join('\n'); stap.value = o.stappen.join('\n\n'); for (const [v, l] of [[ing, o.nodig], [stap, o.stappen.flatMap(s => [s, ''])]]) v.rows = hoog(l, 34); meld('Ingevuld. Kijk even of het klopt.') } })
  blad(h('form', { onsubmit: async e => {
    e.preventDefault(); k.disabled = true; if (nieuw) k.textContent = 'Bewaren en vertalen…'
    const b = { slug: x.slug, naam: naam.value, personen: Number(pers.value) || 0, tijd: tijd.value, link: nieuw ? x.link : undefined }
    if (deel !== 1 || ing.value !== eerst[0]) b.nodig = ing.value.split('\n')
    if (stap.value !== eerst[1]) b.stappen = stap.value.split(/\n\s*\n/)
    try { const r = await vraag('/api/recept/bewaar', b); meld('Bewaard.'); haalRecepten(); receptBlad(r.slug) } catch (y) { k.disabled = false; k.textContent = 'Bewaar'; meld(y.message) }
  } }, h('h2', {}, nieuw ? 'Nieuw recept' : 'Recept bewerken'), nieuw && veld('rx', 'Tekst van de pagina', plak, 'Open het recept, houd de tekst ingedrukt, kies Selecteer alles en Kopieer. Ik verdeel het over de vakken hieronder.'), nieuw && x.link && h('p', {}, h('a', { href: x.link, target: '_blank', rel: 'noreferrer' }, 'Open het recept')), veld('rn', 'Titel', naam), veld('rp', 'Personen', pers), veld('rt', 'Tijd', tijd), veld('ri', 'Ingrediënten', ing, 'Elk ingrediënt op een eigen regel.'), veld('rs', 'Zo maak je het', stap, 'Laat een lege regel tussen de stappen.'),
  h('div.knoppen', {}, k, h('button.knop.licht', { type: 'button', onclick: () => nieuw ? dicht() : receptBlad(x.slug, n) }, 'Annuleer'))))
  document.activeElement?.blur(); laag.firstChild.scrollTop = 0
}

// De spellen die jullie op twee telefoons spelen
const ander_ = () => d.wie === 'm' ? 'a' : 'm', telling = x => x && (x.m || x.a) ? h('p.stil', { style: { marginTop: '12px' } }, `Gewonnen: ${naam('m')} ${x.m || 0}, ${naam('a')} ${x.a || 0}.`) : null
const stopKnop = (actie, af) => h('button.knop.klein.licht', { onclick: () => (af || confirm('Dit spel stoppen?')) && doe(actie, { wat: 'stop' }) }, af ? 'Klaar' : 'Stop')
const puntenrij = p => h('div.teams', {}, ['m', 'a'].map(w => h('span', {}, h('i', { style: { background: `var(--${w})` } }), `${naam(w)} ${p[w]}`)))
const winst = (uit, gelijk = 'Gelijkspel.') => h('p.tekenwoord', {}, uit === 'gelijk' ? gelijk : uit === 'samen' ? 'Samen gelukt!' : uit === 'verloren' ? 'Niet gelukt.' : `${naam(uit)} wint!`)

function kentkaart() {
  const s = d.kent, begin = () => doe('kent', { wat: 'nieuw', ...(s ? { toch: true } : {}) })
  if (!s) return kaart('Wie kent wie', h('p', {}, 'Een vraag over een van jullie twee. De een kiest wat klopt, de ander raadt wat dat was. Tien rondes, om de beurt.'), h('div.knoppen', {}, h('button.knop', { onclick: begin }, 'Begin')), telling(d.kentstand))
  const schil = (...k) => h('section.kaart', { class: `kaart${s.fase === 'einde' ? '' : ` over over-${s.over}`}` }, h('h2', {}, 'Wie kent wie', stopKnop('kent', s.fase === 'einde')), ...k), ik = s.over === d.wie, rader = s.over === 'm' ? 'a' : 'm', open = s.fase === 'uitslag'
  if (s.fase === 'einde') return schil(winst(s.uit, 'Gelijk. Jullie kennen elkaar even goed.'), puntenrij(s.punten), prijsregel('kent'), h('div.knoppen', {}, h('button.knop', { onclick: begin }, 'Nog een keer')), telling(d.kentstand))
  return schil(h('div.overwie', {}, h('b', {}, ik ? `Over jou, ${naam(s.over)}` : `Over ${naam(s.over)}`), h('small', {}, `Ronde ${s.ronde} van ${s.rondes}`)), h('p.vraagtekst', {}, s.vraag), h('p.stil', { style: { marginBottom: '12px' } }, open ? s.eigen === s.gok ? `Goed! Een punt voor ${naam(rader)}.` : 'Mis. Daar moeten jullie het over hebben.' : s.mijn !== null ? s.klaar ? '' : `Nu ${naam(ander_())} nog.` : ik ? 'Wat past het best bij jou? Eerlijk zijn.' : `Wat denk je dat ${naam(s.over)} kiest?`),
    h('div.antwoorden', {}, s.opties.map((o, i) => h('button', { class: open ? i === s.eigen ? 'goed' : i === s.gok ? 'mis' : '' : i === s.mijn ? 'gekozen' : '', disabled: open || null, 'aria-pressed': String(i === s.mijn), onclick: () => doe('kent', { wat: 'kies', i, nr: s.nr }) }, h('b', {}, o), open && (i === s.eigen || i === s.gok) && h('small', {}, [i === s.eigen && `${naam(s.over)} koos dit`, i === s.gok && `${naam(rader)} gokte dit`].filter(Boolean).join(', '))))),
    open && h('div.knoppen', {}, h('button.knop', { onclick: () => doe('kent', { wat: 'volgende', nr: s.nr }) }, s.ronde >= s.rondes ? 'Naar de uitslag' : 'Volgende vraag')), puntenrij(s.punten))
}

let boot = 0
const zeevakken = b => Array.from({ length: b.n }, (_, i) => b.v ? (b.y + i) * 10 + b.x : b.y * 10 + b.x + i), zeevak = c => 'ABCDEFGHIJ'[c % 10] + (Math.floor(c / 10) + 1)
function zeebord(boten, schoten, tik, eig = {}) {
  const schip = new Map(boten.flatMap((b, i) => zeevakken(b).map(c => [c, i]))), sch = new Map(schoten.map(x => [x.c, x.raak])), zonk = new Set((eig.zonk || []).flatMap(zeevakken))
  return h('div.zee', { class: `zee${eig.klein ? ' kleintje' : ''}`, role: 'group', 'aria-label': eig.naam }, Array.from({ length: 100 }, (_, c) => { const s = sch.get(c), b = schip.has(c), k = [b && 'schip', s === true && 'raak', zonk.has(c) && 'zonk', s === false && 'plons', eig.kies !== undefined && schip.get(c) === eig.kies && 'keus', eig.net === c && 'net'].filter(Boolean).join(' '), t = zonk.has(c) ? '☠' : s === true ? '✕' : s === false ? '•' : ''; return tik ? h('button', { class: k, 'aria-label': `${zeevak(c)}${s === true ? ', raak' : s === false ? ', mis' : b ? ', boot' : ''}`, disabled: (!eig.leg && s !== undefined) || null, onclick: () => tik(c, schip.get(c)) }, t) : h('span', { class: k }, t) }))
}
let losgelaten = 0
/// Een boot verslepen met je vinger. Hij springt van vakje naar vakje en wordt rood waar hij niet past.
function sleepbaar(bord, s, leg) {
  const vak = e => { const r = bord.getBoundingClientRect(); return [Math.floor((e.clientX - r.left) / r.width * 10), Math.floor((e.clientY - r.top) / r.height * 10)] }, cel = [...bord.children]
  bord.style.touchAction = 'none'
  bord.addEventListener('pointerdown', e => {
    const [vx, vy] = vak(e), i = s.boten.findIndex(b => zeevakken(b).includes(vy * 10 + vx)); if (i < 0 || sleept) return
    const b = s.boten[i], dx = vx - b.x, dy = vy - b.y, bezet = new Set(s.boten.filter((_, j) => j !== i).flatMap(zeevakken)); let nu_ = { ...b }, bewoog = false, goed = true
    sleept = true
    const toon = () => cel.forEach((c, k) => { const er = zeevakken(nu_).includes(k); c.className = er ? goed ? 'schip keus' : 'schip fout' : bezet.has(k) ? 'schip' : '' })
    const beweeg = f => { const [x, y] = vak(f), n = { ...b, x: Math.min(Math.max(x - dx, 0), b.v ? 9 : 10 - b.n), y: Math.min(Math.max(y - dy, 0), b.v ? 10 - b.n : 9) }; if (n.x === nu_.x && n.y === nu_.y) return; if (!bewoog) { bewoog = true; boot = i; try { bord.setPointerCapture(e.pointerId) } catch { /* muis */ } } nu_ = n; goed = zeevakken(n).every(c => !bezet.has(c)); toon() }
    const los = () => { removeEventListener('pointermove', beweeg); removeEventListener('pointerup', los); removeEventListener('pointercancel', los); sleept = false; if (!bewoog) { if (uitgesteld) setTimeout(na_, 50); return } uitgesteld = false; losgelaten = Date.now(); if (goed && (nu_.x !== b.x || nu_.y !== b.y)) { Object.assign(s.boten[i], nu_); leg(i, nu_.x, nu_.y, b.v) } else { if (!goed) meld('Daar ligt al een boot.'); teken() } }
    addEventListener('pointermove', beweeg); addEventListener('pointerup', los); addEventListener('pointercancel', los)
  })
  return bord
}
// Geluid bij een schot. Na de eerste tik op het scherm mag een telefoon geluid maken.
addEventListener('pointerdown', () => { if (plek !== 'spelen') return; try { piep ||= new (window.AudioContext || window.webkitAudioContext)(); if (piep.state !== 'running') piep.resume() } catch { /* dan zonder geluid */ } })
function ruis(lang, van, naar, hard = .5) {
  try {
    const n = Math.round(piep.sampleRate * lang), b = piep.createBuffer(1, n, piep.sampleRate), c = b.getChannelData(0); for (let i = 0; i < n; i++) c[i] = (Math.random() * 2 - 1) * (1 - i / n) ** 2
    const q = piep.createBufferSource(), f = piep.createBiquadFilter(), g = piep.createGain(); q.buffer = b; f.type = 'lowpass'; f.frequency.setValueAtTime(van, piep.currentTime); f.frequency.exponentialRampToValueAtTime(naar, piep.currentTime + lang); g.gain.value = hard; q.connect(f).connect(g).connect(piep.destination); q.start()
  } catch { /* dan zonder geluid */ }
}
/// Eén toon. Tikjes, belletjes en gebrom komen hier allemaal vandaan.
function toon(hoog, lang, soort = 'sine', hard = .2, naar) { if (!piep) return; try { const o = piep.createOscillator(), g = piep.createGain(), t = piep.currentTime; o.type = soort; o.frequency.setValueAtTime(hoog, t); if (naar) o.frequency.exponentialRampToValueAtTime(naar, t + lang); g.gain.setValueAtTime(hard, t); g.gain.exponentialRampToValueAtTime(.0008, t + lang); o.connect(g).connect(piep.destination); o.start(); o.stop(t + lang) } catch { /* dan zonder geluid */ } }
/// Dobbelstenen: geratel in de hand, en dan een voor een op tafel.
function rammel(n = 5) { if (!piep) return; for (let i = 0; i < 5; i++) setTimeout(() => ruis(.03, 2200, 900, .05 + Math.random() * .04), i * 55 + Math.random() * 25); for (let i = 0; i < n; i++) setTimeout(() => { ruis(.05, 1300, 300, .14); toon(190 + Math.random() * 90, .045, 'sine', .05) }, 320 + i * 65 + Math.random() * 40) }
const potlood = () => { for (let i = 0; i < 4; i++) setTimeout(() => ruis(.07, 5200, 2600, .14), i * 85) }, klapgeluid = () => { ruis(.05, 1700, 300, .4); toon(190, .05, 'triangle', .12) }
const schotgeluid = l => { if (!piep) return; if (l.zonk) { ruis(1.4, 900, 60, .9); [392, 330, 262, 196].forEach((t, i) => setTimeout(() => toeter(t, .5), 250 + i * 230)) } else if (l.raak) ruis(.55, 1400, 90, .8); else ruis(.35, 3200, 700, .18) }
/// Wat er sinds de vorige keer veranderde: een schot bij Zeeslag, of jij bent ineens aan de beurt.
let schoten_ = null, wasBeurt = null
function spelgeluid(aanBeurt) {
  const z = d.zee, n = spelkeus === 'zee' && z ? z.nr : null
  if (n !== null && schoten_ !== null && n === schoten_ + 1 && z.laatst) schotgeluid(z.laatst)
  schoten_ = n
  if (piep && aanBeurt && wasBeurt === `${spelkeus}:false`) setTimeout(() => { toeter(660, .18); setTimeout(() => toeter(880, .3), 150) }, spelkeus === 'zee' ? 600 : 0)
  wasBeurt = `${spelkeus}:${!!aanBeurt}`
}
function zeekaart() {
  const s = d.zee, o = ander_(), begin = () => doe('zee', { wat: 'nieuw', ...(s ? { toch: true } : {}) })
  if (!s) return kaart('Zeeslag', h('p', {}, 'Verstop je vijf boten en schiet die van de ander uit het water. Raak? Dan mag je nog een keer.'), h('div.knoppen', {}, h('button.knop', { onclick: begin }, 'Begin')), telling(d.zeestand))
  const schil = (...k) => h('section.kaart', {}, h('h2', {}, 'Zeeslag', stopKnop('zee', s.fase === 'einde')), ...k)
  if (s.fase === 'zetten') {
    if (s.klaar[d.wie]) return schil(h('p', { style: { fontWeight: 650 } }, `Jouw vloot ligt klaar. ${naam(o)} is nog aan het schuiven.`), zeebord(s.boten, [], null, { naam: 'Jouw boten' }))
    const leg = (i, x, y, v) => doe('zee', { wat: 'leg', i, x, y, v }), net_ = () => Date.now() - losgelaten < 350
    // Draaien om het eigen midden, en past dat niet, dan een plek ernaast.
    const draai = i => { boot = i; const b = s.boten[i], v = !b.v, m = Math.floor((b.n - 1) / 2), bezet = new Set(s.boten.filter((_, j) => j !== i).flatMap(zeevakken)), klem = (x, y) => ({ n: b.n, v, x: Math.min(Math.max(x, 0), v ? 9 : 10 - b.n), y: Math.min(Math.max(y, 0), v ? 10 - b.n : 9) }); const x = b.v ? b.x - m : b.x + m, y = b.v ? b.y + m : b.y - m, p = [[0, 0], [1, 0], [-1, 0], [0, 1], [0, -1], [1, 1], [-1, -1], [2, 0], [-2, 0], [0, 2], [0, -2]].map(([q, r]) => klem(x + q, y + r)).find(k => zeevakken(k).every(c => !bezet.has(c))); if (p) leg(i, p.x, p.y, v); else { meld('Hier is geen ruimte om te draaien.'); teken() } }
    return schil(h('p', {}, 'Waar verstop je ze? Sleep een boot naar zijn plek. Een tik draait hem.'), sleepbaar(zeebord(s.boten, [], (c, i) => { if (net_()) return; if (i === undefined) leg(boot, c % 10, Math.floor(c / 10), s.boten[boot].v); else draai(i) }, { naam: 'Jouw boten', kies: boot, leg: true }), s, leg),
      h('div.knoppen', {}, h('button.knop.licht', { onclick: () => doe('zee', { wat: 'schud' }) }, 'Schud'), h('button.knop', { onclick: () => doe('zee', { wat: 'klaar' }) }, 'Zo liggen ze goed')), s.klaar[o] && h('p.stil', { style: { marginTop: '10px' } }, `${naam(o)} is al klaar.`))
  }
  const l = s.laatst, mijn = s.beurt === d.wie, bericht = l ? `${l.w === d.wie ? 'Jij schoot' : `${naam(l.w)} schoot`} op ${zeevak(l.vak)}: ${l.zonk ? `gezonken! Een boot van ${l.zonk}.` : l.raak ? 'raak!' : 'plons.'}` : 'De eerste kogel is altijd spannend.'
  const vloot = w => h('div.vloot', { 'aria-label': `Boten van ${naam(w)}` }, (() => { const weg = s.gezonken[w].map(b => b.n); return [5, 4, 3, 3, 2].map(n => { const i = weg.indexOf(n); if (i >= 0) weg.splice(i, 1); return h('span', { class: i >= 0 ? 'onder' : '', 'aria-label': `Boot van ${n}${i >= 0 ? ', gezonken' : ''}` }, Array.from({ length: n }, () => h('i'))) }) })())
  return schil(s.fase === 'einde' ? [winst(s.uit), prijsregel('zee')] : null, l?.zonk ? h('div.zonkbord', { role: 'status' }, h('b', {}, l.w === d.wie ? '💥 Gezonken!' : '💥 Jouw boot is gezonken!'), h('span', {}, l.w === d.wie ? `De hele boot van ${l.zonk} ligt op de bodem.${s.uit ? '' : ' Je mag nog een keer.'}` : `${naam(l.w)} haalde je hele boot van ${l.zonk} naar beneden.`)) : h('p', { class: l?.raak ? 'raakregel' : 'stil', 'aria-live': 'polite' }, bericht),
    h('h3.plek', {}, `De zee van ${naam(o)}, nog ${s.over[o]} ${s.over[o] === 1 ? 'boot' : 'boten'}`), vloot(o), zeebord(s.weg, s.mijn, mijn ? c => doe('zee', { wat: 'schiet', vak: c }) : null, { naam: `De zee van ${naam(o)}`, net: l?.w === d.wie ? l.vak : undefined, zonk: s.gezonken[o] }),
    h('h3.plek', {}, `Jouw zee, nog ${s.over[d.wie]} ${s.over[d.wie] === 1 ? 'boot' : 'boten'}`), vloot(d.wie), zeebord(s.boten, s.hun, null, { klein: true, zonk: s.gezonken[d.wie], naam: 'Jouw zee', net: l && l.w !== d.wie ? l.vak : undefined }), s.fase === 'einde' && h('div.knoppen', {}, h('button.knop', { onclick: begin }, 'Nog een keer')), telling(d.zeestand))
}

let tikt = '', tiktnr = 0
async function woordTik(k) {
  const s = d?.woord; if (!s || s.klaar || s.uit) return
  if (k === 'weg') tikt = tikt.slice(0, -1); else if (k === 'klaar') { if (tikt.length < 5) return meld('Vijf letters.'); if (await doe('woordduel', { wat: 'raad', woord: tikt, nr: s.nr })) tikt = ''; return teken() } else if (tikt.length < 5) tikt += k
  teken()
}
addEventListener('keydown', e => { if (plek !== 'spelen' || spelkeus !== 'woord' || !laag.hidden || e.metaKey || e.ctrlKey || e.altKey || !d?.woord || d.woord.klaar) return; const k = e.key === 'Enter' ? 'klaar' : e.key === 'Backspace' ? 'weg' : /^[a-z]$/i.test(e.key) ? e.key.toLowerCase() : null; if (k) { e.preventDefault(); woordTik(k) } })
function woordkaart() {
  const s = d.woord, o = ander_(), begin = () => { tikt = ''; doe('woordduel', { wat: 'nieuw', ...(s ? { toch: true } : {}) }) }
  if (!s) return kaart('Woordduel', h('p', {}, 'Jullie zoeken allebei hetzelfde woord van vijf letters, in zes keer. Groen staat goed, geel zit er wel in maar ergens anders. Van de ander zie je alleen de kleuren.'), h('div.knoppen', {}, h('button.knop', { onclick: begin }, 'Begin')), telling(d.woordstand))
  if (tiktnr !== s.nr) { tiktnr = s.nr; tikt = '' }
  const kleur = {}; for (const r of s.mijn) [...r.t].forEach((l, i) => { kleur[l] = Math.max(kleur[l] ?? 0, r.k[i]) })
  const rij = (r, open) => h('div.woordrij', {}, Array.from({ length: 5 }, (_, i) => h('i', { class: r ? `k${r.k[i]}` : open?.[i] ? 'tik' : '' }, r ? r.t?.[i] || '' : open?.[i] || ''))), rijen = (l, open) => Array.from({ length: s.keren }, (_, i) => rij(l[i], i === l.length ? open : null))
  const toets = k => h('button', { class: k === 'klaar' || k === 'weg' ? 'breed' : kleur[k] !== undefined ? `k${kleur[k]}` : '', 'aria-label': k === 'weg' ? 'Wis' : k === 'klaar' ? 'Klaar' : k, onclick: () => woordTik(k) }, k === 'klaar' ? '✓' : k === 'weg' ? '⌫' : k)
  return h('section.kaart.woordduel', {}, h('h2', {}, 'Woordduel', s.uit ? stopKnop('woordduel', true) : stopKnop('woordduel')),
    s.uit ? [winst(s.uit, 'Gelijk. Even slim.'), h('p', { style: { textAlign: 'center', marginBottom: '10px' } }, `Het woord was ${s.woord}.`), prijsregel('woord')] : h('p.stil', { style: { marginBottom: '10px' } }, s.klaar ? `Het was ${s.woord}. ${naam(o)} is nog bezig, dus mond dicht.` : s.hunklaar ? `${naam(o)} is al klaar. Geen druk.` : 'Wie heeft de minste beurten nodig?'),
    h('div.duel', {}, h('div', {}, rijen(s.mijn, s.klaar ? '' : tikt), h('small', {}, 'Jij')), h('div.tegen', {}, rijen(s.hun, ''), h('small', {}, naam(o)))),
    !s.klaar && !s.uit && h('div.toetsen', {}, ['qwertyuiop', 'asdfghjkl'].map(r => h('div', {}, [...r].map(toets))), h('div', {}, toets('klaar'), [...'zxcvbnm'].map(toets), toets('weg'))), s.uit && h('div.knoppen', {}, h('button.knop', { disabled: s.verder || null, onclick: () => doe('woordduel', { wat: 'nieuw' }) }, s.verder ? `Wachten op ${naam(o)}…` : 'Volgend woord')), s.uit && s.hunverder && !s.verder && h('p.stil', { style: { textAlign: 'center' } }, `${naam(o)} is klaar voor het volgende woord.`), telling(d.woordstand))
}

let quizTikker
function quizkaart(soort) {
  clearInterval(quizTikker)
  const s = d.quiz?.soort === soort ? d.quiz : null, muziek = soort === 'muziek', titel = muziek ? 'Muziekquiz' : 'Filmquiz', stand_ = muziek ? d.muziekquizstand : d.filmquizstand, zet = (wat, eig = {}) => doe('quiz', { wat, nr: d.quiz?.nr, ...eig })
  const begin = lijst => { if (d.quiz && d.quiz.fase !== 'einde' && !confirm(`Er loopt nog een ${d.quiz.soort}quiz. Die stoppen?`)) return; doe('quiz', { wat: 'nieuw', soort, toch: true, ...(lijst ? { lijst } : {}) }, muziek ? 'De JBL Bar gaat aan. Even geduld.' : undefined) }
  const regels = h('p.stil', { style: { marginTop: '8px' } }, 'Tien vragen. Goed is twee punten, en wie het eerst goed antwoordt krijgt er een bij.')
  if (!s || s.fase === 'einde') {
    const uit = s && [winst(s.uit), puntenrij(s.punten)], eigen = (d.muzieklijsten || []).filter(l => l.eigen)
    if (!muziek) return kaart(s ? ['Filmquiz', stopKnop('quiz', true)] : 'Filmquiz', uit || [h('p', {}, 'Over de films die jullie zelf in huis hebben. Herken de poster, het verhaal, de spelers of het jaar.'), regels], h('div.knoppen', {}, h('button.knop', { onclick: () => begin() }, s ? 'Nog een keer' : 'Begin')), telling(stand_))
    return kaart(s ? ['Muziekquiz', stopKnop('quiz', true)] : 'Muziekquiz', uit || [h('p', {}, 'Echte nummers van Spotify op de JBL Bar. De bar gaat vanzelf aan.'), regels], h('h3.plek', { style: { marginBottom: '10px' } }, 'Kies wat je wilt horen'), h('div.genres', {}, (d.muzieklijsten || []).map(l => h('button', { onclick: () => begin(l.id) }, h('span', { 'aria-hidden': 'true' }, l.icoon), l.naam))),
      h('div.knoppen', {}, h('button.knop.licht', { onclick: () => formulier('Eigen lijst van Spotify', [['naam', 'Hoe noemen jullie hem?'], ['link', 'Link van de afspeellijst']], 'muzieklijst', {}, 'Staat erbij.') }, 'Eigen lijst erbij'), eigen.length > 0 && h('button.knop.licht', { onclick: () => blad(h('h2', {}, 'Eigen lijsten'), eigen.map(l => h('div.rij', {}, h('div.tekst', {}, h('b', {}, l.naam)), h('button.knop.klein.licht', { onclick: () => { dicht(); doe('muzieklijstweg', { id: l.id }, 'Weggehaald.') } }, 'Haal weg')))) }, 'Lijsten beheren')), telling(stand_))
  }
  const schil = (...k) => h('section.kaart.quiz', {}, h('h2', {}, titel, stopKnop('quiz')), ...k, muziek && h('div.knoppen', {}, h('button.knop.klein.licht', { onclick: () => knopje('spel_zachter') }, 'Zachter'), h('button.knop.klein.licht', { onclick: () => knopje('spel_harder') }, 'Harder')))
  if (s.fase === 'wacht') return schil(s.mis ? [h('p', {}, s.mis), h('div.knoppen', {}, h('button.knop', { onclick: () => zet('opnieuw') }, 'Probeer opnieuw'))] : h('p', { style: { textAlign: 'center', padding: '26px 0 8px', fontWeight: 650 } }, s.ronde ? '🎵 Het volgende nummer komt eraan…' : '🎵 De JBL Bar wordt wakker…'), !s.mis && h('p.stil', { style: { textAlign: 'center', paddingBottom: '18px' } }, s.ronde ? 'Oren open.' : 'Dit duurt een halve minuut, en bij traag internet iets langer.'))
  const v = s.vraag, open = s.fase === 'uitslag', o = ander_(); let tijd = null
  if (!open) { const eind = Date.now() + s.over, klok = h('span.klok', { role: 'timer' }), streep = h('i'), loop = () => { const r = Math.max(eind - Date.now(), 0); klok.textContent = Math.ceil(r / 1000); streep.style.width = `${r / s.tijd * 100}%`; klok.classList.toggle('haast', r < 10000); if (!r) { clearInterval(quizTikker); setTimeout(async () => { try { d = await vraag('/api/alles'); teken() } catch { /* zo weer */ } }, 400) } }; loop(); quizTikker = setInterval(loop, 250); tijd = h('div.tijd', {}, h('div.balkje', {}, streep), klok) }
  return schil(h('p.stil', {}, `Vraag ${s.ronde} van ${s.rondes}${muziek ? `, ${s.lijstnaam}` : ''}`), tijd, h('p.vraagtekst', {}, v.v), v.beeld && h('div.raadfoto', { class: `raadfoto${v.scherp ? ' scherp' : ''}` }, h('img', { src: met(`/api/poster?quiz=${s.nr}`), alt: v.scherp ? v.meer : 'Een wazige filmposter' })), v.tekst && h('p.verhaaltje', {}, v.tekst),
    h('div.antwoorden', {}, v.o.map((t, i) => h('button', { class: open ? i === v.goed ? 'goed' : i === s.mijn || i === s.hun ? 'mis' : '' : i === s.mijn ? 'gekozen' : '', disabled: open || s.mijn !== null || null, onclick: () => zet('kies', { i }) }, h('b', {}, t), open && (i === s.mijn || i === s.hun) && h('small', {}, [i === s.mijn && 'jij', i === s.hun && naam(o)].filter(Boolean).join(' en '))))),
    open ? [h('p', { style: { fontWeight: 650, marginTop: '12px', overflowWrap: 'anywhere' } }, `${muziek ? '🎵 ' : ''}${v.meer}`), h('p.stil', {}, ['m', 'a'].map(w => `${naam(w)} ${s.erbij[w] ? `+${s.erbij[w]}` : 'niets'}`).join(', ')), h('div.knoppen', {}, h('button.knop', { onclick: () => zet('volgende') }, s.ronde >= s.rondes ? 'Naar de uitslag' : muziek ? 'Volgend nummer' : 'Volgende vraag'))] : s.mijn !== null ? h('p.stil', { style: { marginTop: '12px' } }, `Genoteerd. Nu ${naam(o)} nog.`) : s.klaar ? h('p.stil', { style: { marginTop: '12px' } }, `${naam(o)} heeft al gekozen.`) : null, puntenrij(s.punten))
}

// Katten
const datum = t => nl({ day: 'numeric', month: 'long', year: 'numeric' }, t)
function kattenkaart() {
  if (!d.katten) return null
  const zorg = k => { const z = k.zorg[0]; return k.alarm ? 'Let op het gewicht' : !z ? '' : z.nog < 0 ? `${z.naam} is te laat` : z.nog <= 21 ? `${z.naam} ${z.nog === 0 ? 'vandaag' : `over ${z.nog} ${z.nog === 1 ? 'dag' : 'dagen'}`}` : '' }
  return kaart('De katten', !d.katten.length && h('p.stil', {}, 'Bewaar hier het paspoort, het chipnummer, de prikken, het gewicht en de verzekering. Jullie zien allebei hetzelfde.'), d.katten.map(k => h('button.rij', { onclick: () => katBlad(k.id) }, katfoto(k), h('div.tekst', {}, h('b', {}, k.naam), h('span.stil', {}, [k.leeftijd, k.gewichten.length ? `${getal(k.gewichten.at(-1).kilo)} kilo` : ''].filter(Boolean).join(', ') || 'Tik om aan te vullen'), zorg(k) && h('div.bijna', {}, zorg(k))), h('span', { 'aria-hidden': 'true' }, '›'))), h('div.knoppen', {}, h('button.knop.licht', { onclick: () => katForm({ verzekeraar: 'Ohra' }) }, 'Kat toevoegen')), artsDeel())
}
const katfoto = (k, groot) => k.foto ? h('img', { class: groot ? 'katfoto groot' : 'katfoto', src: met(`/api/kat/foto?id=${k.id}&v=${k.foto}`), alt: '' }) : h('span.icoon', { 'aria-hidden': 'true' }, '🐈')
const katForm = k => formulier(k.id ? 'Gegevens aanpassen' : 'Kat toevoegen', [['naam', 'Naam'], ['geboren', 'Geboren op', 'date'], ['ras', 'Ras en kleur'], ['chip', 'Chipnummer'], ['paspoort', 'Paspoortnummer'], ['verzekeraar', 'Verzekerd bij'], ['polis', 'Polisnummer'], ['notitie', 'Goed om te weten', 'textarea']], 'kat', { ...k, wat: 'bewaar' }, 'Bewaard.', undefined, v => ({ wat: 'bewaar', id: k.id, naam: v.naam, geboren: v.geboren, ras: v.ras, chip: v.chip, paspoort: v.paspoort, verzekeraar: v.verzekeraar, polis: v.polis, notitie: v.notitie }))
async function bestandNaar(pad, body, soort, zeg) { try { const r = await fetch(met(pad), { method: 'POST', headers: { 'Content-Type': soort }, body }); if (!r.ok) throw new Error((await r.json().catch(() => ({}))).fout || 'Er ging iets mis.'); d = await vraag('/api/alles'); meld(zeg); teken(); return true } catch (e) { meld(e.message); return false } }
/** De pdf openen. Op de iPhone via het deelvenster, want een pdf midden in een webapp heeft daar geen terugknop. */
async function polisOpen(k, e) {
  const knop = e.currentTarget, t = knop.textContent; knop.textContent = 'Openen…'
  try {
    const r = await fetch(met(`/api/kat/polis?id=${k.id}`)); if (!r.ok) throw new Error('De polis is niet te openen.'); const b = await r.blob(), f = new File([b], `Polis ${k.naam}.pdf`, { type: 'application/pdf' })
    if (navigator.standalone && navigator.canShare?.({ files: [f] })) { knop.textContent = 'Bekijk of bewaar'; knop.onclick = null; try { await navigator.share({ files: [f] }) } catch (x) { if (x.name === 'NotAllowedError') meld('Tik nog een keer.') } } else if (!window.open(met(`/api/kat/polis?id=${k.id}`), '_blank')) location.href = met(`/api/kat/polis?id=${k.id}`)
  } catch (x) { meld(x.message) } knop.textContent = t
}
function katBlad(id) {
  const k = d.katten.find(k => k.id === id); if (!k) return dicht()
  const verder = async p => { if (await p) katBlad(id) }, kat = (eig, zeg) => verder(doe('kat', { id, ...eig }, zeg)), feit = (n, v, kopie) => v ? h('div.feit', {}, h('span.stil', {}, n), kopie ? h('button', { 'aria-label': `${n} ${v}, kopieer`, onclick: async () => { try { await navigator.clipboard.writeText(v); meld('Gekopieerd.') } catch { meld(v) } } }, v, ' ⧉') : h('b', {}, v)) : null
  const kies = (tekst, accept, pak) => h('label.knop.licht.klein', {}, tekst, h('input.verstopt', { type: 'file', accept, onchange: async e => { const f = e.target.files[0]; e.target.value = ''; if (f) verder(pak(f)) } }))
  const g = k.gewichten, lo = Math.min(...g.map(x => x.kilo)), hi = Math.max(...g.map(x => x.kilo)), zorgForm = z => { const f = h('form', { onsubmit: e => { e.preventDefault(); const v = Object.fromEntries(new FormData(f)); kat({ wat: 'zorg', zorg: z.id, ...v }, 'Genoteerd.') } }, h('h2', {}, z.id ? z.naam : 'Zorg toevoegen'), !z.id && h('div.chips', {}, [['Inenting', 12], ['Ontwormen', 3], ['Vlooienmiddel', 1], ['Controle dierenarts', 12]].map(([n, m]) => h('button', { type: 'button', onclick: () => { f.elements.naam.value = n; f.elements.maanden.value = m } }, n))), h('label', { for: 'zn' }, 'Wat'), h('input', { id: 'zn', name: 'naam', value: z.naam || '', maxlength: '60' }), h('label', { for: 'zl' }, 'Voor het laatst gedaan op'), h('input', { id: 'zl', name: 'laatst', type: 'date', value: z.laatst || d.vandaag, max: d.vandaag }), h('label', { for: 'zm' }, 'Opnieuw na hoeveel maanden'), h('input', { id: 'zm', name: 'maanden', inputmode: 'numeric', value: String(z.maanden || 12) }), h('div.knoppen', {}, h('button.knop', { type: 'submit' }, 'Bewaar'), z.id && h('button.knop.licht', { type: 'button', onclick: () => kat({ wat: 'zorgweg', zorg: z.id }, 'Weggehaald.') }, 'Haal weg'), h('button.knop.licht', { type: 'button', onclick: () => katBlad(id) }, 'Terug'))); blad(f) }
  blad(k.foto ? katfoto(k, true) : null, h('h2', { style: { marginBottom: '2px' } }, k.naam), h('p.stil', {}, [k.ras, k.leeftijd, k.geboren && `geboren op ${datum(k.geboren)}`].filter(Boolean).join(', ')), k.alarm && h('p.laat', { style: { marginTop: '10px' } }, k.alarm),
    h('h3', {}, 'Paspoort'), feit('Chipnummer', k.chip, true), feit('Paspoortnummer', k.paspoort, true), !k.chip && !k.paspoort && h('p.stil', {}, 'Nog niet ingevuld.'), k.notitie && h('p', { style: { marginTop: '8px', whiteSpace: 'pre-wrap', overflowWrap: 'anywhere' } }, k.notitie),
    h('h3', {}, 'Verzekering'), feit('Verzekerd bij', k.verzekeraar), feit('Polisnummer', k.polis, true), !k.polis && h('p.stil', {}, 'Nog geen polisnummer.'),
    h('div.knoppen', { style: { marginTop: '10px' } }, k.pdf && h('button.knop.klein', { onclick: e => polisOpen(k, e) }, '📄 Open de polis'), kies(k.pdf ? 'Andere pdf' : '📄 Polis als pdf erbij', 'application/pdf,.pdf', f => bestandNaar(`/api/kat/polis?id=${id}&naam=${encodeURIComponent(f.name)}`, f, 'application/pdf', 'De polis is bewaard.'))), k.pdf && h('p.stil', { style: { fontSize: '14px', marginTop: '6px', overflowWrap: 'anywhere' } }, `${k.pdf.naam}, toegevoegd op ${nl({ day: 'numeric', month: 'long' }, k.pdf.op)}. `, h('button', { style: { textDecoration: 'underline' }, onclick: () => confirm('De pdf weghalen?') && kat({ wat: 'pdfweg' }, 'Weggehaald.') }, 'Haal weg')),
    h('h3', {}, 'Gewicht'), g.length > 1 && h('div.gewichten', { role: 'img', 'aria-label': `Van ${lo} tot ${hi} kilo` }, g.slice(-14).map(x => h('i', { style: { height: `${25 + (hi > lo ? (x.kilo - lo) / (hi - lo) : .5) * 75}%` } }))), g.slice(-4).reverse().map(x => h('div.feit', {}, h('span.stil', {}, datum(x.op)), h('span', {}, h('b', {}, `${getal(x.kilo)} kilo `), h('button', { 'aria-label': `Meting van ${datum(x.op)} weg`, style: { padding: '4px 8px' }, onclick: () => confirm('Deze meting weghalen?') && kat({ wat: 'gewichtweg', op: x.op }) }, '✕')))),
    (() => { const i = h('input', { inputmode: 'decimal', placeholder: 'Kilo, zoals 4,3', 'aria-label': 'Nieuw gewicht in kilo' }); return h('form.erbij', { onsubmit: e => { e.preventDefault(); if (i.value.trim()) kat({ wat: 'gewicht', kilo: i.value }, 'Gewogen.') } }, i, h('button.knop', { type: 'submit', 'aria-label': 'Voeg gewicht toe' }, '+')) })(),
    h('h3', {}, 'Zorg'), k.zorg.map(z => h('div.rij', {}, h('button.tekst', { style: { textAlign: 'left' }, onclick: () => zorgForm(z) }, h('b', {}, z.naam), h('span', { class: z.nog < 0 ? 'laat' : 'stil' }, z.nog < 0 ? `Had op ${datum(z.op)} gemoeten` : z.nog === 0 ? 'Vandaag' : `Weer op ${datum(z.op)}`)), h('button.knop.klein.licht', { onclick: () => kat({ wat: 'zorg', zorg: z.id, naam: z.naam, maanden: z.maanden, laatst: d.vandaag }, 'Gedaan. De kat is het er niet mee eens.') }, 'Gedaan'))), h('div.knoppen', {}, h('button.knop.klein.licht', { onclick: () => zorgForm({}) }, 'Prik of controle toevoegen')),
    h('div.knoppen', { style: { marginTop: '22px' } }, h('button.knop', { onclick: () => katForm(k) }, 'Pas gegevens aan'), kies(k.foto ? '📷 Andere foto' : '📷 Foto erbij', 'image/*', async f => bestandNaar(`/api/kat/foto?id=${id}`, await kleiner(f).catch(() => new Blob()), 'image/jpeg', 'Wat een model.'))), h('div.knoppen', {}, h('button.knop.klein.licht.laat', { onclick: () => confirm(`Alles van ${k.naam} weghalen, ook de foto en de polis? Dit kan niet terug.`) && (dicht(), doe('kat', { id, wat: 'weg' }, 'Weggehaald.')) }, 'Verwijder deze kat')))
}
function artsDeel() {
  const x = d.dierenarts, form = () => formulier('Dierenarts', [['naam', 'Naam'], ['telefoon', 'Telefoon', 'tel'], ['spoed', 'Spoednummer', 'tel'], ['adres', 'Adres'], ['tijden', 'Open', 'textarea'], ['site', 'Website', 'url']], 'dierenarts', x || {}, 'Bewaard.'), bel = t => 'tel:' + t.replace(/[^\d+]/g, '')
  if (!x) return h('div.vraagje', {}, h('b', {}, 'Dierenarts'), h('div.knoppen', {}, h('button.knop.licht', { onclick: form }, 'Vul de dierenarts in')))
  return h('div.vraagje', {}, h('div.regel', {}, h('b', {}, `🩺 ${x.naam}`), h('button', { class: 'stil', style: { textDecoration: 'underline', padding: '6px' }, onclick: form }, 'Wijzig')), x.adres && h('p.stil', {}, x.adres), x.tijden && h('p.stil', { style: { whiteSpace: 'pre-line', marginTop: '6px' } }, x.tijden),
    h('div.knoppen', {}, x.telefoon && h('a.knop', { href: bel(x.telefoon) }, '📞 Bel'), x.spoed && h('a.knop', { href: bel(x.spoed) }, '🚑 Spoed'), x.adres && h('a.knop.licht', { href: 'https://maps.apple.com/?daddr=' + encodeURIComponent(x.adres), target: '_blank', rel: 'noopener' }, 'Route'), x.site && h('a.knop.licht', { href: x.site, target: '_blank', rel: 'noopener' }, 'Website')), x.telefoon && h('p.stil', { style: { marginTop: '8px' } }, x.telefoon))
}

// Uitjes
function uitjes() {
  const open = d.uitjes.filter(u => !u.geweest), was = d.uitjes.filter(u => u.geweest)
  const rij = u => { const c = Object.values(u.cijfers || {}); return h('button.rij', { onclick: () => uitjeBlad(u) }, h('span.icoon', { 'aria-hidden': 'true' }, u.emoji || (u.soort === 'Eten' ? '🍽️' : u.soort === 'Reis' ? '🧳' : u.soort === 'Cultuur' ? '🏛️' : '📍')), h('div.tekst', {}, h('b', {}, u.naam), h('span.stil', {}, u.geweest ? `Geweest op ${nl({ day: 'numeric', month: 'long' }, u.geweest)}` : u.notitie || u.adres || u.soort)), c.length ? h('b', {}, (c.reduce((a, b) => a + b, 0) / c.length).toFixed(1).replace('.', ',')) : null) }
  return [
    kaart('Verras ons', verras ? h('div', {}, h('h3', { style: { fontSize: '21px' } }, verras.titel), h('p', { style: { margin: '7px 0' } }, verras.tekst), h('p.stil', {}, `${wanneer(verras.op)}${verras.weer ? `, ${verras.weer.max} graden en ${verras.weer.regen}% kans op regen` : ''}. ${verras.tip}`)) : h('p.stil', {}, 'Kiest een dagje uit dat past bij het weer en jullie vrije dagen. Tegenspraak is mogelijk maar zinloos.'),
      h('div.knoppen', {}, h('button.knop', { onclick: async () => { try { verras = await vraag('/api/verras'); teken() } catch (e) { meld(e.message) } } }, verras ? 'Iets anders' : 'Verras ons'), verras && h('button.knop.licht', { onclick: () => doe('aftellen', { titel: verras.titel, op: verras.op, icoon: '🎒' }, 'Afgesproken. Het aftellen loopt.') }, 'Doen we'))),
    kaart('Willen we nog doen', !open.length && h('p.stil', {}, 'Nog leeg. Iemand moet de eerste zijn.'), open.map(rij), h('div.knoppen', {}, h('button.knop.licht', { onclick: () => uitjeForm({}) }, 'Voeg een activiteit toe'))),
    was.length ? kaart('Geweest', was.map(rij)) : null]
}
const uitjeForm = u => formulier(u.id ? 'Activiteit aanpassen' : 'Nieuwe activiteit', [['naam', 'Hoe heet het?'], ['emoji', 'Emoji (leeg is vanzelf)', 'emoji'], ['soort', 'Wat is het?', ['Eten', 'Uitje', 'Cultuur', 'Reis']], ['adres', 'Waar is het? (mag leeg)'], ['link', 'Link (mag leeg)', 'url'], ['notitie', 'Waarom willen jullie erheen? (mag leeg)', 'textarea'], ['binnen', 'Ook leuk als het regent', 'checkbox']], 'uitje', u, 'Staat erop.', u.id && (() => doe('uitjeweg', { id: u.id })))
const uitjeBlad = u => blad(h('h2', {}, u.naam), u.adres && h('p', {}, u.adres), u.notitie && h('p.stil', { style: { marginTop: '8px' } }, u.notitie),
  h('div.knoppen', {}, u.link && h('a.knop.licht', { href: u.link, target: '_blank', rel: 'noopener noreferrer', style: { textDecoration: 'none' } }, 'Open de site'), h('a.knop.licht', { href: `https://maps.apple.com/?q=${encodeURIComponent(u.adres || u.naam)}`, target: '_blank', rel: 'noopener noreferrer', style: { textDecoration: 'none' } }, 'Op de kaart')),
  !tablet && [h('label', {}, 'Jouw cijfer'), h('div.chips', {}, [4, 5, 6, 7, 8, 9, 10].map(n => h('button', { 'aria-pressed': String(u.cijfers?.[d.wie] === n), onclick: () => { dicht(); if (u.cijfers?.[d.wie] === n) return doe('cijfer', { id: u.id, cijfer: null }, 'Je cijfer is weg.'); doe('cijfer', { id: u.id, cijfer: n }, n > 7 ? 'Die gaan we onthouden.' : 'Streng, maar eerlijk.') } }, n))), u.cijfers?.[d.wie] && h('p.stil', { style: { fontSize: '14px', marginTop: '6px' } }, 'Tik nog eens op je cijfer om het weg te halen.'), u.geweest && h('div.knoppen', {}, h('button.knop.licht', { onclick: () => { if (Object.keys(u.cijfers || {}).some(w => w !== d.wie) && !confirm('Het cijfer van de ander gaat dan ook weg. Doorgaan?')) return; dicht(); doe('nietgeweest', { id: u.id }, 'Staat weer op de lijst.') } }, '↩️ Toch nog niet geweest')), h('div.knoppen', {}, h('button.knop.licht', { onclick: () => uitjeForm(u) }, 'Pas aan'), h('button.knop.licht', { onclick: dicht }, 'Sluit'))])

// Rad
let hoek = 0
// Spelen: één spel tegelijk in beeld
let spelkeus = ''
/// De server weet welke spellen er zijn. Hier staat alleen in welk groepje ze horen.
let spellen = []
const SPELGROEP = [['Samen tegen het spel', ['code', 'kamer', 'bom']], ['Op het bord', ['vier', 'mens', 'zee', 'bke', 'memory']], ['Woorden en getallen', ['letters', 'rummi', 'woord', 'galg', 'keer']], ['Dobbelen, bluffen en kaarten', ['yahtzee', 'bluf', 'pesten']], ['Snel en slim', ['snel', 'kaart', 'hoger', 'muziek', 'film']], ['Elkaar kennen', ['kent', 'golf', 'wieben', 'schets', 'dertig']], ['En verder', ['moord', 'rad']]]
let nieuwe_ = null; const nieuwe = () => nieuwe_ ||= maakSpellen({ d: () => d, h, svgel, naam, ander_, doe, winst, telling, stopKnop, prijsregel, toon, wijsje, rammel, klap: klapgeluid, teken, meld, vraag, blad, dicht, met, steen, ververs, sleept: v => { sleept = v; if (!v) na_() } })
function spelen() {
  spellen = d.spellen.map(x => [x.id, x.emoji, x.naam, x.detail])
  const loopt = spel && !spel.geen, y = d.yahtzee, s = d.schets, g = d.galg
  const beurt = { moord: loopt, yahtzee: y && y.beurt === d.wie, schets: s && (s.fase === 'woord' ? s.tekenaar === d.wie : s.fase === 'bezig'), dertig: d.dertig && ((d.dertig.fase === 'klaar' && d.dertig.uitlegger === d.wie) || (d.dertig.fase === 'bezig' && d.dertig.uitlegger === d.wie) || (d.dertig.fase === 'tel' && (d.dertig.uitlegger === d.wie) !== d.dertig.duo)), galg: g && !g.uit && g.van && g.van !== d.wie }
  const k = d.kent, z = d.zee, o = d.woord, q = d.quiz, wacht = soort => q?.soort === soort && ((q.fase === 'vraag' && q.mijn === null) || q.fase === 'uitslag')
  Object.assign(beurt, { kent: k && (k.fase === 'uitslag' || (k.fase === 'kies' && k.mijn === null)), zee: z && (z.beurt === d.wie || (z.fase === 'zetten' && !z.klaar[d.wie])), woord: o && (o.uit ? !o.verder : !o.klaar), film: wacht('film'), muziek: wacht('muziek') || (q?.soort === 'muziek' && q.fase === 'wacht') })
  for (const n of ['golf', 'keer', 'pesten', 'wieben', 'bke', ...Object.keys(nieuwe())]) beurt[n] = !!d.aanzet?.includes(n)
  const pr = d.prijzen
  if (!spellen.some(x => x[0] === spelkeus)) return [huisapp && h('button.terug', { onclick: () => huisapp.postMessage('terug') }, '‹ HomeHub'), pr && h('button.prijstegel', { onclick: () => { spelkeus = 'prijzen'; teken(); scrollTo(0, 0) } }, h('span', { 'aria-hidden': 'true' }, '🏆'), h('div', {}, h('b', {}, 'Prijzenkast'), h('small', {}, `${naam('m')} ${pr.punten.m} - ${pr.punten.a} ${naam('a')}`), openstaand() || pr.spullen[d.wie]?.kistjes ? h('small', {}, [openstaand() && `🪙 ${openstaand()} te claimen`, pr.spullen[d.wie]?.kistjes && `🧰 ${kistjes(pr.spullen[d.wie].kistjes)}`].filter(Boolean).join(', ')) : pr.bonnen.some(b => b.w === d.wie && !b.gebruikt) ? h('small', {}, '🎁 Je hebt een bon liggen') : null, h('small', {}, (n => n ? `🎯 Nog ${n} ${n === 1 ? 'uitdaging' : 'uitdagingen'} voor vandaag` : '🎯 Alle uitdagingen van vandaag gehaald')(pr.uitdagingen.filter(u => u.soort === 'dag' && !u.klaar[d.wie]).length)))), SPELGROEP.map(([kop, ids]) => [h('h2.spelkopje', {}, kop), h('div.speltegels', {}, ids.map(id => spellen.find(x => x[0] === id)).filter(Boolean).map(([id, i, n, t]) => h('button', { onclick: () => { spelkeus = id; teken(); scrollTo(0, 0); if (id === 'moord') haalSpel() } }, h('span', { 'aria-hidden': 'true' }, i), h('b', {}, n.replace('ngskamer', 'ngs\u00adkamer')), h('small', { class: beurt[id] ? 'bijna' : '' }, beurt[id] ? 'Jij bent aan zet' : t))))])]
  const wacht_ = { yahtzee: y && !y.uit, zee: z && !z.uit, kent: k && k.fase !== 'einde', woord: !!o, galg: g && !g.uit && !!g.van, schets: s && s.fase !== 'einde', dertig: d.dertig && d.dertig.fase !== 'einde' && d.dertig.duo, golf: d.golf && !d.golf.uit, keer: d.keer && !d.keer.uit, pesten: d.pesten && !d.pesten.uit, wieben: d.wieben && !d.wieben.uit, bke: d.bke && !d.bke.uit, ...Object.fromEntries(Object.keys(nieuwe()).map(n => [n, d[n] && !d[n].uit])) }[spelkeus], ben = !!beurt[spelkeus]
  spelgeluid(wacht_ && ben)
  const wie_ = tablet ? '' : naam(ander_()), beurtbalk = wacht_ && !tablet ? h('div', { class: `beurtbalk${ben ? ' jij' : ''}`, role: 'status' }, ben ? spelkeus === 'zee' && z.fase === 'zetten' ? '👉 Leg je boten neer' : spelkeus === 'schets' && s.fase === 'bezig' ? s.tekenaar === d.wie ? '✏️ Teken maar' : '👀 Wat wordt het?' : { bom: '💣 Praten maar', kamer: '🗝️ Samen zoeken', kaart: '📍 Jouw plekken', hoger: '↕️ Jouw vragen', snel: '⚡ Doe mee', rummi: '👉 Jij mag leggen' }[spelkeus] || '👉 Jij bent aan de beurt' : spelkeus === 'zee' && z.fase === 'zetten' ? `⏳ ${wie_} legt nog boten neer` : spelkeus === 'dertig' && d.dertig.fase === 'bezig' ? '🗣️ Raden maar!' : ['kaart', 'hoger', 'snel'].includes(spelkeus) ? `⏳ ${wie_} is nog bezig` : `⏳ ${wie_} is aan de beurt`) : null
  return [h('div.spelkop', {}, h('button.terug', { onclick: () => { spelkeus = ''; teken(); scrollTo(0, 0) } }, beurtbalk ? '‹' : '‹ Alle spellen', beurtbalk && h('span.verstopt', {}, 'Alle spellen'), Object.entries(beurt).some(([id, x]) => x && id !== spelkeus) && h('i', { 'aria-label': 'Er wacht nog een spel op je' })), beurtbalk),
    (g => g && !wacht_ && Date.now() - g.op < 864e5 && !d[spelkeus]?.uit ? h('p.stopregel', {}, `🛑 ${naam(g.w)} stopte het vorige potje om ${klokje(g.op)}.`) : null)(d.gestopt?.[spelkeus]),
    { yahtzee: yahtzeekaart, schets: schetskaart, dertig: dertigkaart, galg: galgkaart, moord: spelkaart, rad: radkaart, kent: kentkaart, zee: zeekaart, woord: woordkaart, golf: golfkaart, keer: keerkaart, pesten: pestkaart, wieben: wiebenkaart, bke: bkekaart, ...nieuwe(), prijzen: prijskaart, film: () => quizkaart('film'), muziek: () => quizkaart('muziek') }[spelkeus]()]
}

// Na een potje: wie krijgt wat?
const medaille = id => d.prijzen?.soorten.find(s => s.id === id)
/// Gewonnen punten haal je zelf op. Dat is de helft van de lol.
async function claim(id) { const r = await doe('bon', { wat: 'claim', ...(id ? { id } : {}) }); if (!r) return; laag.querySelectorAll('.claim').forEach(x => x.remove()); confetti(r.n >= 10); wijsje([[784, 0, .1], [988, 90, .1], [1319, 180, .3]]); meld(`+${r.n} ${r.n === 1 ? 'punt' : 'punten'}!${r.bonnen ? ` En je mag ${r.bonnen === 1 ? 'een prijs' : `${r.bonnen} prijzen`} kiezen.` : ''}`) }
const openstaand = () => (d.prijzen?.open?.[d.wie] || []).reduce((n, x) => n + x.n, 0), kistjes = n => `${n} ${n === 1 ? 'kistje' : 'kistjes'}`
const claimknop = () => { const n = openstaand(); return n ? h('button.knop.claim', { onclick: () => claim() }, `🪙 Claim ${n} ${n === 1 ? 'punt' : 'punten'}`) : null }
async function kistOpen() {
  const r = await doe('bon', { wat: 'kist' }); if (!r?.kist) return
  const k = r.kist; wijsje([[523, 0, .1], [659, 100, .1], [784, 200, .1], [1047, 320, .4]]); if (k.soort !== 'sticker' || k.vol) confetti(!!k.vol)
  blad(h('div.kistuit', {}, h('span', { 'aria-hidden': 'true' }, k.e), h('h2', {}, { sticker: 'Een sticker', punten: 'Punten', dubbel: 'Dubbelaar', titel: 'Een titel' }[k.soort]), h('p', {}, k.t), h('div.knoppen', {}, h('button.knop', { onclick: dicht }, 'Leuk'), d.prijzen.spullen[d.wie].kistjes > 0 && h('button.knop.licht', { onclick: () => { dicht(); kistOpen() } }, 'Volgende kistje'))))
}
function beloningen() {
  const p = d.prijzen, ik = d.wie, o = ander_(), s = p.spullen[ik], l = p.open[ik], n = Object.keys(s.stickers).length, spelvan = t => spellen.find(x => x[0] === t)
  return [h('section.kaart.belon', {}, h('h2', {}, '🎉 Jouw beloningen'),
    l.length ? [l.slice(-5).reverse().map(x => { const q = spelvan(x.t); return h('div.rij', {}, h('span.icoon', { 'aria-hidden': 'true' }, q ? q[1] : x.e || '🪙'), h('div.tekst', {}, h('b', {}, q ? q[2] : x.t)), h('button.knop.klein', { 'aria-label': `Claim ${x.n} punten`, onclick: () => claim(x.id) }, `+${x.n}`)) }), l.length > 5 && h('p.stil', {}, `En nog ${l.length - 5} eerdere.`), claimknop()] : h('p.stil', {}, 'Geen punten om op te halen. Tijd voor een potje.'),
    h('div.spul', {}, h('button', { disabled: !s.kistjes || null, onclick: kistOpen }, h('span', { 'aria-hidden': 'true' }, '🧰'), h('b', {}, s.kistjes ? kistjes(s.kistjes) : 'Geen kistjes'), h('small', {}, s.kistjes ? 'Tik om te openen' : 'Bij vijf medailles, een nieuw niveau of alle uitdagingen')),
      h('button', { disabled: !(s.dubbel || s.aan) || null, 'aria-pressed': String(s.aan), onclick: () => doe('bon', { wat: 'dubbel' }, s.aan ? 'Bewaard voor later.' : 'Staat klaar. Je volgende winst telt dubbel.') }, h('span', { 'aria-hidden': 'true' }, '⏫'), h('b', {}, s.aan ? 'Dubbelaar staat aan' : s.dubbel ? `${s.dubbel} ${s.dubbel === 1 ? 'dubbelaar' : 'dubbelaars'}` : 'Geen dubbelaar'), h('small', {}, s.aan ? 'Tik om te bewaren' : s.dubbel ? 'Je volgende winst telt dubbel' : 'Zit soms in een kistje'))),
    p.wacht[ik] ? h('p.stil', {}, `Er ${p.wacht[ik] === 1 ? 'ligt nog een medaille' : `liggen nog ${p.wacht[ik]} medailles`} klaar. Je krijgt er hooguit twee per potje.`) : null,
    s.titels.length ? h('label.soort', {}, 'Titel', h('select', { onchange: e => doe('bon', { wat: 'titel', titel: e.target.value || null }) }, h('option', { value: '', selected: !s.titel }, 'Geen'), s.titels.map(t => h('option', { value: t, selected: t === s.titel }, t)))) : null),
  h('section.kaart', {}, h('details.dossier', { style: { marginTop: 0 }, open: !!open.album, ontoggle: e => { open.album = e.target.open } }, h('summary', {}, `📒 Stickeralbum: ${n} van 48`), h('p.stil', {}, `${naam(o)} heeft er ${Object.keys(p.spullen[o].stickers).length}. Een volle serie is een grote prijs waard.`),
    p.album.map(a => h('div.serie', {}, h('b', {}, a.n, h('small', {}, ` ${a.l.filter(x => s.stickers[x]).length} van 8`)), h('div', {}, a.l.map(x => h('span', { class: s.stickers[x] ? '' : 'mist', 'aria-label': s.stickers[x] ? x : 'Nog niet' }, s.stickers[x] ? x : '?', s.stickers[x] > 1 && h('i', {}, s.stickers[x]))))))))]
}
function prijsregel(spel) {
  const l = d.prijzen?.laatst; if (!l || l.spel !== spel || Date.now() - l.op > 36e5) return null
  return h('div.prijsregel', {}, h('p', {}, l.uit === 'gelijk' ? 'Allebei een punt.' : l.uit === 'samen' ? l.erbij.m === l.erbij.a ? `Jullie krijgen allebei ${l.erbij.m} punten.` : `${naam('m')} krijgt ${l.erbij.m} punten, ${naam('a')} krijgt er ${l.erbij.a}.` : l.uit === 'verloren' ? 'Allebei een punt voor de moeite.' : `${naam(l.uit)} krijgt ${l.erbij[l.uit]} ${l.erbij[l.uit] === 1 ? 'punt' : 'punten'}${l.reeks > 2 ? `, en is ${l.reeks} keer op rij de beste` : ''}.`),
    ['m', 'a'].map(w => { const s = l.medailles.filter(m => m.w === w).map(m => medaille(m.id)).filter(Boolean); return !s.length ? null : s.length === 1 ? h('p', {}, `${s[0].e} ${naam(w)} verdient de medaille ${s[0].n.replace(/[!.]$/, '')}!`) : h('p', {}, `${naam(w)} verdient ${s.length} medailles: ${s.slice(0, 5).map(x => `${x.e} ${x.n.replace(/[!.]$/, '')}`).join(', ')}${s.length > 5 ? ` en nog ${s.length - 5}` : ''}.`) }), (l.gehaald || []).map(u => h('p', {}, `${u.e} ${naam(u.w)} haalt een uitdaging: ${u.t.toLowerCase()}. +${u.punten}`)), l.dubbel?.length ? h('p', {}, `⏫ De dubbelaar van ${l.dubbel.map(naam).join(' en ')} telde mee!`) : null, claimknop(), h('button.tekst', { onclick: () => { spelkeus = 'prijzen'; teken(); scrollTo(0, 0) } }, 'Naar de prijzenkast'))
}

// Golflengte: een grote radiowijzer die je met je vinger draait. De ander ziet hem live meedraaien.
const svgel = (t, a = {}, ...k) => { const e = document.createElementNS('http://www.w3.org/2000/svg', t); for (const [n, x] of Object.entries(a)) e.setAttribute(n, x); e.append(...k); return e }
let meter_ = null, hintTekst = '', golfnr = 0, golfGehoord = null
const rustig = matchMedia('(prefers-reduced-motion: reduce)').matches
function golfmeter(s, mag) {
  const sleutel = `${s.nr}|${s.fase}|${s.doel}|${mag}`; if (meter_?.sleutel === sleutel) { if (!mag) meter_.naar(s.wijzer); return meter_.node }
  const MX = 160, MY = 164, pt = (p, r) => { const g = Math.PI * (1 - p / 100); return `${(MX + Math.cos(g) * r).toFixed(2)} ${(MY - Math.sin(g) * r).toFixed(2)}` }, taart = (a, b, r) => `M${MX} ${MY} L${pt(a, r)} A${r} ${r} 0 0 1 ${pt(b, r)} Z`
  const node = svgel('svg', { viewBox: '0 0 320 196', class: `golfmeter${mag ? ' mag' : ''}` }), defs = svgel('defs')
  defs.innerHTML = '<linearGradient id="gm1"><stop offset="0" stop-color="#35c9d6"/><stop offset=".5" stop-color="#9b7bff"/><stop offset="1" stop-color="#ff6b9d"/></linearGradient><radialGradient id="gm2" cx=".5" cy="1" r="1"><stop offset="0" stop-color="#39407c"/><stop offset="1" stop-color="#141937"/></radialGradient><linearGradient id="gm3" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#4a3fa0"/><stop offset="1" stop-color="#2a2466"/></linearGradient><radialGradient id="gm4" cx=".35" cy=".3" r=".9"><stop offset="0" stop-color="#fff"/><stop offset=".45" stop-color="#ffd27a"/><stop offset="1" stop-color="#d98a1d"/></radialGradient><clipPath id="gm5"><path d="M24 164 A136 136 0 0 1 296 164 Z"/></clipPath>'
  const boog = r => svgel('path', { d: `M${MX - r} ${MY} A${r} ${r} 0 0 1 ${MX + r} ${MY}`, fill: 'none' })
  const rand = boog(146); rand.setAttribute('stroke', 'url(#gm1)'); rand.setAttribute('stroke-width', 9); rand.setAttribute('stroke-linecap', 'round')
  const binnen = svgel('g', { 'clip-path': 'url(#gm5)' }, svgel('path', { d: taart(0, 100, 136), fill: 'url(#gm2)' }))
  for (const r of [46, 76, 106]) { const b = boog(r); b.setAttribute('stroke', '#ffffff1c'); b.setAttribute('stroke-width', 1.5); binnen.append(b) }
  if (s.doel !== null) {
    for (const [a, b, kleur, n] of [[-16, -10, '#ffc861', 2], [-10, -4, '#ff9142', 3], [-4, 4, '#2fd39a', 4], [4, 10, '#ff9142', 3], [10, 16, '#ffc861', 2]]) {
      binnen.append(svgel('path', { d: taart(s.doel + a, s.doel + b, 136), fill: kleur, stroke: '#141937', 'stroke-width': 1 })); const t = svgel('text', { 'text-anchor': 'middle', 'dominant-baseline': 'central', fill: '#1c2340', 'font-size': 14, 'font-weight': 800 }), [x, y] = pt(s.doel + (a + b) / 2, 121).split(' '); t.textContent = n; t.setAttribute('transform', `translate(${x} ${y}) rotate(${(s.doel + (a + b) / 2) * 1.8 - 90})`); binnen.append(t)
    }
  }
  const schuift = s.fase === 'uitslag' && golfnr_(s), klep = svgel('g', {}, svgel('path', { d: taart(0, 100, 137), fill: 'url(#gm3)' }))
  for (const r of [40, 64, 88, 112]) { const b = boog(r); b.setAttribute('stroke', '#ffffff2b'); b.setAttribute('stroke-width', 3); b.setAttribute('stroke-dasharray', '2 13'); b.setAttribute('stroke-linecap', 'round'); klep.append(b) }
  if (s.doel === null || schuift) binnen.append(klep)
  const streepjes = svgel('g'); for (let i = 0; i <= 50; i++) { const [a, b] = [pt(i * 2, 134), pt(i * 2, i % 5 ? 129 : 123)].map(x => x.split(' ')); streepjes.append(svgel('line', { x1: a[0], y1: a[1], x2: b[0], y2: b[1], stroke: '#fff', 'stroke-opacity': i % 5 ? .28 : .6, 'stroke-width': i % 5 ? 1 : 2 })) }
  const naald = svgel('g', {}, svgel('path', { d: `M${MX - 4.5} ${MY} L${MX - 1.4} ${MY - 131} L${MX + 1.4} ${MY - 131} L${MX + 4.5} ${MY} Z`, fill: '#ff4d4d' }), svgel('circle', { cx: MX, cy: MY - 104, r: 11, fill: '#ff4d4d', stroke: '#fff', 'stroke-width': 3, class: 'greep' }))
  node.append(defs, rand, binnen, streepjes, naald, svgel('circle', { cx: MX, cy: MY, r: 24, fill: 'url(#gm4)', stroke: '#141937', 'stroke-width': 3 }), svgel('circle', { cx: MX, cy: MY, r: 7, fill: '#141937', 'fill-opacity': .35 }))
  // De wijzer glijdt naar zijn plek en tikt bij elk streepje, zoals een oude radio.
  let nu = s.wijzer, doel = s.wijzer, loopt = false, tik = Math.round(nu / 2)
  const zet = () => { naald.setAttribute('transform', `rotate(${nu * 1.8 - 90} ${MX} ${MY})`); const t = Math.round(nu / 2); if (t !== tik) { tik = t; toon(t % 5 ? 1500 : 1050, .025, 'square', .035) } node.setAttribute('aria-valuenow', Math.round(doel)) }
  const loop = () => { const v = doel - nu; nu = Math.abs(v) < .15 ? doel : nu + v * .32; zet(); if (nu !== doel && node.isConnected) requestAnimationFrame(loop); else { nu = doel; zet(); loopt = false } }
  const naar = v => { doel = Math.min(Math.max(v, 0), 100); if (!loopt && nu !== doel) { loopt = true; requestAnimationFrame(loop) } }
  zet()
  if (schuift) { const weg_ = Date.now(), duur = rustig ? 1 : 1100, schuif = () => { const t = Math.min((Date.now() - weg_) / duur, 1), e = 1 - (1 - t) ** 3; klep.setAttribute('transform', `rotate(${-180 * e} ${MX} ${MY})`); if (t < 1) requestAnimationFrame(schuif); else klep.remove() }; setTimeout(() => requestAnimationFrame(schuif), 30) }
  node.setAttribute('aria-label', `Wijzer van 0 tot 100`); node.setAttribute('role', mag ? 'slider' : 'img')
  if (mag) {
    node.setAttribute('tabindex', '0'); node.setAttribute('aria-valuemin', '0'); node.setAttribute('aria-valuemax', '100')
    let bezig_ = false, laatst = s.wijzer, vinger = null
    const stuur = async () => { if (bezig_ || Math.round(doel) === laatst || d.golf?.nr !== s.nr || d.golf.fase !== 'draai') return; bezig_ = true; laatst = Math.round(doel); try { await vraag('/api/golf', { nr: s.nr, v: laatst }) } catch { /* de eindstand gaat straks toch mee */ } setTimeout(() => { bezig_ = false; stuur() }, 90) }
    const wijs = e => { const r = node.getBoundingClientRect(), sch = r.width / 320, x = e.clientX - r.left - MX * sch, y = MY * sch - (e.clientY - r.top); if (Math.hypot(x, y) < 14 * sch) return; let g = Math.atan2(y, x); if (g < 0) g = x < 0 ? Math.PI : 0; naar((1 - g / Math.PI) * 100); stuur() }
    node.addEventListener('pointerdown', e => { if (vinger !== null) return; e.preventDefault(); vinger = e.pointerId; try { node.setPointerCapture(vinger) } catch { /* muis */ } sleept = true; node.classList.add('vast'); wijs(e) })
    node.addEventListener('pointermove', e => { if (e.pointerId === vinger) { e.preventDefault(); wijs(e) } })
    const los = e => { if (e.pointerId !== vinger) return; vinger = null; node.classList.remove('vast'); stuur(); na_() }; node.addEventListener('pointerup', los); node.addEventListener('pointercancel', los)
    node.addEventListener('keydown', e => { const n = { ArrowLeft: -2, ArrowDown: -2, ArrowRight: 2, ArrowUp: 2 }[e.key]; if (n) { e.preventDefault(); naar(doel + n); stuur() } })
  }
  meter_ = { sleutel, node, naar, waarde: () => Math.round(doel), nr: s.nr }; return node
}
/// Is deze uitslag nieuw voor deze telefoon? Alleen dan schuift de klep open en klinkt er iets.
const golfnr_ = s => golfGehoord !== null && golfGehoord !== s.nr
function golfBij(e) { if (meter_?.nr === e.nr && d?.golf?.nr === e.nr) { d.golf.wijzer = e.v; if (!sleept) meter_.naar(e.v) } }
function confetti(veel) {
  const doos = h('div.confetti', { 'aria-hidden': 'true' }); document.body.append(doos); setTimeout(() => doos.remove(), veel ? 4600 : 2600)
  const stuk = (x, y, i) => { const p = h('i', { style: { left: `${x}%`, top: `${y}%`, background: ['#ffc861', '#2fd39a', '#ff6b9d', '#35c9d6', '#9b7bff'][i % 5] } }); doos.append(p); return p }
  // Staat Verminder beweging aan op de telefoon, dan verschijnt het alleen en vliegt er niets rond.
  if (rustig) { for (let i = 0; i < (veel ? 70 : 35); i++) stuk(Math.random() * 97, Math.random() * 92, i).animate([{ opacity: 0 }, { opacity: 1, offset: .2 }, { opacity: 1, offset: .7 }, { opacity: 0 }], { duration: 2300, fill: 'forwards' }); return }
  const knal = (x, y, n) => { for (let i = 0; i < n; i++) { const g = Math.random() * Math.PI * 2, r = 90 + Math.random() * 190; stuk(x, y, i).animate([{ transform: 'translate(0,0) rotate(0)', opacity: 1 }, { transform: `translate(${Math.cos(g) * r}px,${Math.sin(g) * r - 60}px) rotate(${Math.random() * 500}deg)`, opacity: 1, offset: .45 }, { transform: `translate(${Math.cos(g) * r * 1.15}px,${Math.sin(g) * r + 330}px) rotate(${Math.random() * 1200}deg)`, opacity: 0 }], { duration: 1500 + Math.random() * 900, easing: 'cubic-bezier(.15,.7,.5,1)', fill: 'forwards' }) } }
  knal(50, 34, 46); if (!veel) return
  setTimeout(() => knal(18, 26, 36), 350); setTimeout(() => knal(82, 30, 36), 650)
  for (let i = 0; i < 60; i++) stuk(Math.random() * 100, -4, i).animate([{ transform: 'translateY(0) rotate(0)' }, { transform: `translate(${Math.random() * 80 - 40}px,108vh) rotate(${400 + Math.random() * 900}deg)` }], { duration: 1900 + Math.random() * 1300, delay: 500 + Math.random() * 1000, easing: 'linear', fill: 'both' })
}
/// Confetti voor wie wint, bij elk spel, en voor wie Yahtzee gooit. Alleen op het eigen scherm en maar één keer.
let gevierd = null
/// Stopt de ander een potje, dan zie je dat. In het spel groot, en anders als berichtje onderaan.
const laatstGestopt = () => { try { return Number(localStorage.getItem('gestopt')) || 0 } catch { return Infinity } }
function gestopt() {
  const nieuw = Object.entries(d.gestopt || {}).filter(([, g]) => g.w !== d.wie && g.op > laatstGestopt() && Date.now() - g.op < 432e5).sort((x, y) => y[1].op - x[1].op)[0]; if (!nieuw || !['m', 'a'].includes(d.wie)) return
  const [id, g] = nieuw, q = d.spellen.find(x => x.id === id), t = `${naam(g.w)} ${g.nieuw ? 'begon opnieuw met' : 'stopte'} ${q?.naam || 'het spel'}`; onthoud('gestopt', String(g.op))
  if (plek === 'spelen' && spelkeus === id) blad(h('div.uitslag', {}, h('h2', {}, `${q?.emoji || '🏁'} ${q?.naam || 'Spel'}`), h('p.tekenwoord.klein_', {}, g.nieuw ? `${naam(g.w)} begon opnieuw.` : `${naam(g.w)} heeft dit spel gestopt.`), h('p', {}, `Om ${klokje(g.op)}. ${g.nieuw ? 'Het vorige potje telt niet mee.' : 'Dit potje telt niet mee.'}`), h('div.knoppen', {}, h('button.knop', { onclick: dicht }, 'Oké'))))
  else meld(`${t}.`)
}
const klokje = op => new Date(op).toLocaleTimeString('nl-NL', { hour: '2-digit', minute: '2-digit' })
/// In HomeHub vult een spel het hele scherm. De weg terug staat dan hier.
const huisapp = window.webkit?.messageHandlers?.homehub
/// De uitslag komt bij jullie allebei in beeld en blijft staan tot je hem zelf sluit. Ook als de ander al verder tikt.
const liep = {}
function uitslag() {
  for (const id of ['golf', 'keer', 'pesten', 'wieben', 'bke', ...Object.keys(nieuwe())]) {
    const s = d[id], was = liep[id]; liep[id] = s ? `${s.nr}${s.uit ? '' : ' loopt'}` : ''
    if (!s?.uit || was !== `${s.nr} loopt`) continue
    const q = d.spellen.find(x => x.id === id), t = id === 'kamer' ? s.uit === 'samen' ? s.kamer?.uit : 'De tijd is om. Gelukkig is het maar een spel.' : ''
    blad(h('div.uitslag', {}, h('h2', {}, `${q?.emoji || '🏁'} ${q?.naam || 'Uitslag'}`), winst(s.uit), t && h('p', {}, t), prijsregel(id), h('div.knoppen', {}, h('button.knop.licht', { onclick: () => { dicht(); scrollTo(0, 0) } }, 'Bekijk het spel'))))
  }
}
function feestje() {
  uitslag(); if (!tablet) gestopt()
  const l = d.prijzen?.laatst, t = d.dertig, g = d.galg, y = d.yahtzee, ik = d.wie, nu = {
    win: l && l.uit === ik ? `${l.nr}` : '', team: t && !t.duo && t.fase === 'einde' ? 'x' : '', samen: g && !g.van && g.uit === 'gewonnen' ? 'x' : '',
    yahtzee: !y || y.uit ? '' : y.beurt === ik && y.worp && y.stenen.every(s => s && s === y.stenen[0]) ? `${y.op}-${Object.keys(y.blad[ik]).length}-${y.blad[ik].extra || 0}` : y.laatst?.w === ik && y.laatst.vak === 'yahtzee' && y.laatst.punten ? `${y.op}-eerste` : '',
  }
  const nieuw = gevierd && Object.keys(nu).filter(k => nu[k] && nu[k] !== gevierd[k]); gevierd = { ...gevierd, ...Object.fromEntries(Object.entries(nu).filter(([k, v]) => v || k === 'team' || k === 'samen')) }
  if (!nieuw?.length) return
  const groot = nieuw.some(k => k !== 'yahtzee'); setTimeout(() => { confetti(true); wijsje(groot ? [[523, 0], [659, 120], [784, 240], [1047, 380, .3], [784, 560], [1047, 690, .8]] : [[659, 0], [784, 90], [1047, 180], [1319, 290, .6]]) }, nieuw.includes('yahtzee') ? 750 : spelkeus === 'zee' ? 1300 : 150)
}
const wijsje = (l, soort = 'triangle', hard = .2) => l.forEach(([t, na, lang]) => setTimeout(() => toon(t, lang || .22, soort, hard), na))
function golfuitslag(p) {
  toon(180, .9, 'sawtooth', .05, 620)
  setTimeout(() => { if (p === 4) { wijsje([[523, 0], [659, 110], [784, 220], [1047, 330, .6]]); confetti() } else if (p === 3) wijsje([[523, 0], [659, 130, .4]]); else if (p === 2) wijsje([[440, 0, .35]]); else wijsje([[294, 0, .3], [277, 260, .3], [262, 520, .7]], 'sawtooth', .07) }, rustig ? 50 : 850)
}
function golfkaart() {
  const s = d.golf, begin = () => doe('golf', { wat: 'nieuw', ...(s ? { toch: true } : {}) })
  const schil = (...k) => h('section.kaart.golf', {}, h('h2', {}, 'Golflengte', s && stopKnop('golf', s.fase === 'einde')), ...k)
  if (!s) { golfGehoord = 0; return schil(golfmeter({ nr: 0, fase: 'uit', doel: 62, wijzer: 62 }, false), h('p', {}, 'Een ziet waar het doel ligt tussen twee uitersten, zoals koud en warm, en geeft één hint. De ander draait de wijzer met een vinger. Hoe dichter bij het midden, hoe meer punten.'), h('p.stil', { style: { marginTop: '8px' } }, 'Acht rondes, om de beurt. In de roos is 4 punten, en de hintgever krijgt er dan ook 2.'), h('div.knoppen', {}, h('button.knop', { onclick: begin }, 'Begin')), telling(d.golfstand)) }
  const ik = s.gever === d.wie, rader = s.gever === 'm' ? 'a' : 'm', eigen = t => t.replace('{a}', naam('a')).replace('{m}', naam('m')), [li, re] = s.paar.map(eigen); if (golfnr !== s.nr) { golfnr = s.nr; hintTekst = '' }
  if (s.fase === 'einde') return schil(winst(s.uit, 'Gelijk. Dat heet op één lijn zitten.'), puntenrij(s.punten), prijsregel('golf'), h('div.knoppen', {}, h('button.knop', { onclick: begin }, 'Nog een keer')), telling(d.golfstand))
  const kop = h('div.rondjes', { role: 'img', 'aria-label': `Ronde ${s.ronde} van ${s.rondes}` }, Array.from({ length: s.rondes }, (_, i) => h('i', { class: i + 1 < s.ronde ? 'af' : i + 1 === s.ronde ? 'nu' : '' }))), m = golfmeter(s, s.fase === 'draai' && !ik), uiters = h('div.uiters', {}, h('b', {}, li), h('b', {}, re))
  if (s.fase === 'hint') {
    golfGehoord ??= 0
    if (!ik) return schil(kop, m, uiters, h('p.zegt', {}, `${naam(s.gever)} ziet waar het doel ligt en zoekt een hint.`), puntenrij(s.punten))
    const i = h('input', { type: 'text', maxlength: '60', placeholder: 'Jouw hint', 'aria-label': 'Jouw hint', enterkeyhint: 'send', oninput: () => { hintTekst = i.value } }); i.value = hintTekst
    return schil(kop, m, uiters, h('p.zegt', {}, 'Bedenk iets wat precies op het groene stukje ligt.'), h('form.erbij', { onsubmit: e => { e.preventDefault(); document.activeElement?.blur(); doe('golf', { wat: 'hint', nr: s.nr, tekst: i.value }) } }, i, h('button.knop', { type: 'submit' }, 'Geef')), !s.gewisseld && h('button.knop.klein.licht', { style: { marginTop: '10px' }, onclick: () => doe('golf', { wat: 'ander', nr: s.nr }) }, '🔀 Andere uitersten'), puntenrij(s.punten))
  }
  const hint = h('p.hint_', {}, s.hint)
  if (s.fase === 'draai') {
    golfGehoord ??= 0
    if (ik) return schil(kop, hint, m, uiters, h('p.zegt', {}, `${naam(rader)} draait aan de wijzer. Je kijkt live mee, dus gezicht in de plooi.`), puntenrij(s.punten))
    return schil(kop, hint, m, uiters, h('p.zegt', {}, 'Draai de wijzer met je vinger.'), h('div.knoppen', {}, h('button.knop', { onclick: () => doe('golf', { wat: 'klaar', nr: s.nr, v: meter_.waarde() }) }, 'Hier ligt het')), puntenrij(s.punten))
  }
  const p = s.erbij[rader]; if (golfnr_(s)) golfuitslag(p); golfGehoord = s.nr
  return schil(kop, hint, m, uiters, h('p.tekenwoord.klein_', {}, p === 4 ? '🎯 In de roos!' : p === 3 ? 'Heel dichtbij!' : p ? 'Net erin.' : 'Mis. Andere zender.'), h('p.zegt', {}, `${naam(rader)} krijgt ${p}, ${naam(s.gever)} krijgt ${s.erbij[s.gever]}.`), h('div.knoppen', {}, h('button.knop', { onclick: () => doe('golf', { wat: 'volgende', nr: s.nr }) }, s.ronde >= s.rondes ? 'Naar de uitslag' : 'Volgende ronde')), puntenrij(s.punten))
}

// Boter, kaas en eieren
function bkekaart() {
  const s = d.bke, o = ander_(), begin = gemeen => doe('bke', { wat: 'nieuw', gemeen, ...(s ? { toch: true } : {}) }), keuze = () => h('div.knoppen', {}, h('button.knop', { onclick: () => begin(false) }, 'Gewoon'), h('button.knop.licht', { onclick: () => begin(true) }, 'Gemeen'))
  if (!s) return kaart('Boter, kaas en eieren', h('p', {}, 'Drie op een rij wint.'), h('p.stil', { style: { marginTop: '8px' } }, 'In de gemene variant heb je er nooit meer dan drie. Bij je vierde verdwijnt je oudste, dus gelijkspel bestaat niet.'), keuze(), telling(d.bkestand))
  const mijn = s.beurt === d.wie
  return h('section.kaart.bke', {}, h('h2', {}, s.gemeen ? 'Gemene boter, kaas en eieren' : 'Boter, kaas en eieren', stopKnop('bke', !!s.uit)), s.uit && winst(s.uit, 'Gelijkspel. Natuurlijk.'),
    h('div.drie', { role: 'group', 'aria-label': 'Het bord' }, s.bord.map((v, i) => h('button', { class: [v && `v${v}`, s.lijn?.includes(i) && 'lijn', s.weg === i && 'vaag'].filter(Boolean).join(' '), disabled: !mijn || !!v || null, 'aria-label': `Vakje ${i + 1}${v ? `, ${naam(v)}` : ''}`, onclick: () => doe('bke', { wat: 'zet', nr: s.nr, vak: i }) }, v === 'm' ? '✕' : v === 'a' ? '◯' : ''))),
    h('p.stil', { style: { textAlign: 'center' } }, s.weg !== null && !s.uit ? `Bij deze zet verdwijnt ${mijn ? 'jouw' : 'hun'} vaagste.` : `${naam('m')} is kruisje, ${naam('a')} is rondje.`), s.uit && prijsregel('bke'), s.uit && keuze(), telling(d.bkestand))
}

// Kruis en kleur
const KK = ['#2c8a57', '#f08a1d', '#d8332a', '#2f6fed', '#c0479b'], KN = ['groen', 'oranje', 'rood', 'blauw', 'roze']
function kruisbord(s, w, eig = {}) {
  const b = d.keerbord, al = new Set(s.kruis[w]), ster = new Set(b.sterren), net = s.laatst?.w === w ? new Set(s.laatst.vakken) : new Set()
  return h('div.kkbord', { class: `kkbord${eig.klein ? ' kleintje' : ''}`, role: 'group', 'aria-label': `Bord van ${naam(w)}` }, !eig.klein && [...'ABCDEFGHIJKLMNO'].map((l, x) => h('i.kol', { class: `kol${x === 7 ? ' midden' : ''}` }, l)),
    b.bord.map((k, c) => { const x = al.has(c), kies = eig.keus?.includes(c), t = x ? '✕' : ster.has(c) ? '★' : ''; return h(eig.tik ? 'button' : 'span', { class: [x && 'kruis_', kies && 'kies', net.has(c) && 'net', eig.dof?.has(c) && !x && 'dof'].filter(Boolean).join(' '), style: { background: KK[k] }, ...(eig.tik ? { disabled: x || null, 'aria-label': `${'ABCDEFGHIJKLMNO'[c % 15]}${Math.floor(c / 15) + 1} ${KN[k]}${ster.has(c) ? ', ster' : ''}${x ? ', aangekruist' : ''}`, 'aria-pressed': String(!!kies), onclick: () => eig.tik(c) } : {}) }, t) }),
    !eig.klein && b.kolom.map(([p, q], x) => { const e = s.kolom[x]; return h('i.kol', { class: `kol${e?.[w] ? ' vol' : ''}` }, e && !e[w] && e[w === 'm' ? 'a' : 'm'] ? q : p) }))
}
// Je tikt gewoon vakjes aan. De stenen die daarbij horen, kiest de site zelf.
let kk = { worp: '', k: null, g: null, v: [] }, kkTikker, kkworp = null
const kkburen = c => [c % 15 && c - 1, c % 15 < 14 && c + 1, c > 14 && c - 15, c < 90 && c + 15].filter(x => x !== false && (x !== 0 || c === 1 || c === 15))
function keerhulp(s, ik) {
  const bord = d.keerbord.bord, al = new Set(s.kruis[ik]), over = 8 - s.jokers[ik], vrij = i => s.vrij[i], stenen = (van, n) => [van, van + 1, van + 2].find(i => vrij(i) && s.dob[i] === n)
  const start = c => !al.has(c) && (c % 15 === 7 || kkburen(c).some(n => al.has(n)))
  const kleursteen = k => kk.k !== null ? s.dob[kk.k] === k || (s.dob[kk.k] === 5 && over) ? kk.k : undefined : stenen(0, k) ?? (over ? stenen(0, 5) : undefined)
  const getalsteen = (n, over_) => kk.g !== null ? s.dob[kk.g] === n - 1 || (s.dob[kk.g] === 5 && over_) ? kk.g : undefined : stenen(3, n - 1) ?? (over_ ? stenen(3, 5) : undefined)
  const gebied = c => { const l = [c]; for (let i = 0; i < l.length; i++) for (const n of kkburen(l[i])) if (!l.includes(n) && !al.has(n) && bord[n] === bord[c]) l.push(n); return l }
  const rest = k => over - (s.dob[kleursteen(k)] === 5 ? 1 : 0), past = (k, n) => getalsteen(n, rest(k) > 0), meer = (k, n, tot) => { for (let i = n + 1; i <= Math.min(tot, 5); i++) if (past(k, i) !== undefined) return true; return false }
  return { bord, al, start, kleursteen, past, gebied, meer }
}
function keerkaart() {
  const s = d.keer, o = ander_(), ik = d.wie, begin = () => doe('keer', { wat: 'nieuw', ...(s ? { toch: true } : {}) })
  if (!s) return kaart('Kruis en kleur', h('p', {}, 'Gooi met drie kleurstenen en drie getalstenen. Kruis van één kleur precies zoveel vakjes aan als een getal aangeeft, aan elkaar vast. De stenen kiezen zichzelf.'), h('p.stil', { style: { marginTop: '8px' } }, 'Begin in de middelste kolom (H) en ga vandaar verder. Volle kolommen en volle kleuren geven punten. Elke ster die openblijft kost er 2. Wie twee kleuren vol heeft, eindigt het spel. Een vraagteken is een joker: elke kleur of elk getal naar keuze. Je hebt er 8 per spel, en elke joker die je overhoudt is 1 punt.'), h('div.knoppen', {}, h('button.knop', { onclick: begin }, 'Begin')), telling(d.keerstand))
  const mijn = s.aan === ik, sl = `${s.nr}-${s.worp}-${s.fase}-${s.aan}`; if (kk.worp !== sl) { clearTimeout(kkTikker); kk = { worp: sl, k: null, g: null, v: [] } }
  if (s.worp && s.fase === 'eerste' && kkworp !== null && kkworp !== `${s.nr}-${s.worp}`) { kkworp = `${s.nr}-${s.worp}`; if (!mijn) rammel() } kkworp ??= `${s.nr}-${s.worp}`
  const st = s.stand, tel = h('div.teams', {}, ['m', 'a'].map(w => h('span', {}, h('i', { style: { background: `var(--${w})` } }), `${naam(w)} ${st[w].alles}`))), uitleg = w => h('p.stil', {}, `${naam(w)}: kolommen ${st[w].kolommen}, kleuren ${st[w].kleuren}, sterren ${st[w].ster}, jokers over ${st[w].jokers}.`)
  const schil = (...k) => h('section.kaart.kk', {}, h('h2', {}, 'Kruis en kleur', stopKnop('keer', !!s.uit)), ...k), andere = [h('h3.plek', {}, `Bord van ${naam(o)}`), kruisbord(s, o, { klein: true })]
  if (s.uit) return schil(winst(s.uit), tel, uitleg('m'), uitleg('a'), prijsregel('keer'), kruisbord(s, ik), andere, h('div.knoppen', {}, h('button.knop', { onclick: begin }, 'Nog een keer')), telling(d.keerstand))
  const kiest = mijn && s.dob && s.fase !== 'gooi', u = kiest ? keerhulp(s, ik) : null, kleur = kk.v.length ? u.bord[kk.v[0]] : null, ks = kleur !== null ? u.kleursteen(kleur) : kk.k, gs = kleur !== null ? u.past(kleur, kk.v.length) : kk.g, goed = kk.v.length > 0 && ks !== undefined && gs !== undefined
  const zet = () => { clearTimeout(kkTikker); kk.vol = false; if (goed) { potlood(); doe('keer', { wat: 'kruis', nr: s.nr, worp: s.worp, kleur: ks, getal: gs, vakken: kk.v }) } }
  const na = () => {
    clearTimeout(kkTikker); kk.vol = false
    if (kk.v.length) { const k = u.bord[kk.v[0]], n = kk.v.length, g = u.past(k, n); if (g !== undefined && !u.meer(k, n, u.gebied(kk.v[0]).length)) { kk.vol = true; const mijnzet = { wat: 'kruis', nr: s.nr, worp: s.worp, kleur: u.kleursteen(k), getal: g, vakken: kk.v }, bij = kk.worp; kkTikker = setTimeout(() => { if (kk.worp === bij && kk.vol && kk.v === mijnzet.vakken) { potlood(); doe('keer', mijnzet) } }, 1300) } }
    teken()
  }
  const tik = !mijn ? null : !kiest ? () => meld('Gooi eerst.') : c => {
    const k = u.bord[c]
    if (kk.v.includes(c)) { let v = kk.v.filter(x => x !== c); const b = v.find(u.start); if (b === undefined) v = []; else { const l = [b]; for (let i = 0; i < l.length; i++) for (const n of kkburen(l[i])) if (v.includes(n) && !l.includes(n)) l.push(n); v = l } kk.v = v; toon(420, .05, 'triangle', .08); return na() }
    if (u.kleursteen(k) === undefined) return meld(`${KN[k][0].toUpperCase() + KN[k].slice(1)} kan nu niet.`)
    if (kk.v.length && kleur === k && kkburen(c).some(n => kk.v.includes(n))) { if (!(u.past(k, kk.v.length + 1) !== undefined || u.meer(k, kk.v.length + 1, u.gebied(c).length))) return meld('Meer vakjes kan niet met deze stenen.'); kk.v = [...kk.v, c] } else if (u.start(c)) kk.v = [c]; else return meld('Begin in kolom H of naast een kruisje.')
    toon(560 + kk.v.length * 90, .06, 'triangle', .1); na()
  }
  // Geen tips: het bord laat niet zien waar je kunt kruisen. Dat is het spel.
  const over = 8 - s.jokers[ik], jokers = h('div.kkjokers', { role: 'img', 'aria-label': `Nog ${over} van je 8 jokers` }, Array.from({ length: 8 }, (_, i) => h('i', { class: i < over ? '' : 'op' }, '?')), h('span', {}, `${over} over`))
  const steentje = i => { const v = s.dob[i], isk = i < 3, vrij = s.vrij[i], aan_ = (isk ? ks : gs) === i; return h('button.dob', { class: `dob${isk ? '' : ' getal'}${v === 5 ? ' joker' : ''}`, 'aria-pressed': String(aan_), disabled: !mijn || !vrij || (v === 5 && !over) || null, style: isk && v < 5 ? { background: KK[v], color: '#fff' } : {}, 'aria-label': v === 5 ? isk ? 'Joker, elke kleur' : 'Joker, elk getal' : isk ? KN[v] : String(v + 1), onclick: () => { const w = isk ? 'k' : 'g'; kk[w] = kk[w] === i ? null : i; if (isk && kk.v.length && u.bord[kk.v[0]] !== v && v !== 5) kk.v = []; if (!isk && v < 5 && kk.v.length > v + 1) kk.v = []; na() } }, v === 5 ? '?' : isk ? '' : String(v + 1)) }
  const vertel = !kk.v.length ? s.fase === 'tweede' && s.worp > 3 ? `${naam(o)} koos al. Jij kiest uit wat over is.` : 'Tik je vakjes aan.' : kk.vol ? 'Wordt zo gezet. Toch niet? Tik iets anders aan.' : ''
  return schil(tel, kruisbord(s, ik, { tik, keus: kk.v }), s.dob && h('div.dobs', { class: `dobs${rolt ? ' rolt' : ''}` }, [0, 1, 2, 3, 4, 5].map(steentje)), jokers,
    s.fase === 'gooi' ? mijn ? h('div.knoppen', {}, h('button.knop', { onclick: async () => { rammel(); rolt = true; await doe('keer', { wat: 'gooi', nr: s.nr }); setTimeout(() => { rolt = false }, 450) } }, 'Gooi')) : null
      : mijn ? [h('p.stil', { style: { textAlign: 'center' } }, vertel), h('div.knoppen', {}, h('button.knop', { class: `knop vink${kk.vol ? ' loopt' : ''}`, disabled: !goed || null, 'aria-label': 'Klaar, zet de kruisjes', onclick: zet }, '✓ Klaar'), h('button.knop.licht', { style: { flex: '0 1 90px' }, onclick: () => { clearTimeout(kkTikker); kk.vol = false; if (confirm('Deze worp overslaan?')) doe('keer', { wat: 'pas', nr: s.nr, worp: s.worp }); else teken() } }, 'Pas'))] : null,
    uitleg(ik), andere)
}

// Pesten
const KT = { s: '♠', h: '♥', r: '♦', k: '♣' }, KTN = { s: 'schoppen', h: 'harten', r: 'ruiten', k: 'klaver' }, KW = { 11: 'B', 12: 'V', 13: 'H', 14: 'A' }, KWN = { 11: 'boer', 12: 'vrouw', 13: 'heer', 14: 'aas' }, PTIP = { 0: '+5', 2: '+2', 7: 'nog eens', 8: 'wacht', 11: 'kleur', 14: 'draai' }
const kwaarde = k => k[0] === 'j' ? 0 : Number(k.slice(1)), knaam = k => k[0] === 'j' ? 'joker' : `${KTN[k[0]]} ${KWN[kwaarde(k)] || kwaarde(k)}`
function kaartje(k, eig = {}) {
  const v = kwaarde(k), joker = k[0] === 'j', t = joker ? '★' : KW[v] || String(v), { soort = 'div', klas = '', ...rest } = eig
  return h(soort, { class: `krt ${joker ? 'joker' : 'hr'.includes(k[0]) ? 'rood' : 'zwart'} ${klas}`, 'aria-label': knaam(k), ...rest }, h('span', {}, h('b', {}, t), !joker && h('i', {}, KT[k[0]])), h('em', { 'aria-hidden': 'true' }, joker ? '🃏' : { 11: '🤵', 12: '👸', 13: '🤴' }[v] || KT[k[0]]), PTIP[v] !== undefined && h('small', {}, PTIP[v]))
}
let pestgehoord = null, pestroep = null, pestuitleg = false
const pestregels = () => blad(h('h2', {}, 'Zo werkt pesten'), h('p', {}, 'Leg een kaart van dezelfde kleur of met hetzelfde getal. Kun je niet, dan pak je er een. Wie als eerste alles kwijt is, wint.'), h('div.regels', {}, [['2', 'De ander pakt er 2, of legt er nog een 2 of joker op'], ['7', 'Zeven kleeft: jij mag nog een keer'], ['8', 'Acht wacht: de ander slaat over'], ['B', 'Boer: mag altijd, en jij kiest de kleur'], ['A', 'Aas draait om: met z’n tweeën ben jij weer'], ['★', 'Joker: mag altijd, de ander pakt er 5 en jij kiest de kleur']].map(([k, t]) => h('div', {}, h('b', {}, k), h('span', {}, t)))), h('p', {}, h('b', {}, 'Laatste kaart. '), 'Zeg het als je nog twee kaarten hebt, of snel nadat je er een legde. Vergeten? Dan kan de ander je betrappen en pak je er 2. Vals alarm kost de ander zelf een kaart.'), h('p', { style: { marginTop: '8px' } }, 'Eindigen met een pestkaart mag niet.'), h('div.knoppen', {}, h('button.knop', { onclick: dicht }, 'Duidelijk')))
function pestkaart() {
  const s = d.pesten, o = ander_(), ik = d.wie, begin = () => doe('pesten', { wat: 'nieuw', ...(s ? { toch: true } : {}) })
  const schil = (...k) => h('section.kaart.pest', {}, h('h2', {}, 'Pesten', h('span', { style: { display: 'flex', gap: '8px' } }, h('button.knop.klein.licht', { onclick: pestregels }, 'Regels'), s && stopKnop('pesten', !!s.uit))), ...k)
  if (!s) { pestgehoord = null; return schil(h('div.pestwaaier', {}, ['s2', 'h7', 'j1', 'r11', 'k14'].map((k, i) => kaartje(k, { style: { transform: `rotate(${(i - 2) * 11}deg) translateY(${Math.abs(i - 2) * 7}px)` } }))), h('p', {}, 'Zeven kaarten elk. Leg dezelfde kleur of hetzelfde getal, en maak het de ander zo lastig mogelijk.'), h('p.stil', { style: { marginTop: '8px' } }, 'Vergeet niet om Laatste kaart te zeggen. De ander let op.'), h('div.knoppen', {}, h('button.knop', { onclick: begin }, 'Deel de kaarten')), telling(d.pestenstand)) }
  const mijn = s.beurt === ik, l = s.laatst, stuur = (wat, eig = {}) => doe('pesten', { wat, nr: s.nr, zet: s.zet, ...eig }), sl = `${s.nr}-${s.zet}`, nieuw = pestgehoord !== null && pestgehoord !== sl
  if (nieuw && l) { const straf = l.wat === 'straf' || l.wat === 'betrapt' || l.wat === 'vals'; if (l.wat === 'legt') { klapgeluid(); if ([0, 2].includes(kwaarde(l.kaart))) wijsje([[220, 90, .18], [185, 220, .3]], 'sawtooth', .05) } else if (l.wat !== 'past') for (let i = 0; i < Math.min(l.n || 1, 7); i++) setTimeout(() => ruis(.05, 3000, 900, .13), i * 95); if (straf) wijsje([[294, 300, .2], [247, 480, .35]], 'triangle', .12) } pestgehoord = sl
  const rp = s.geluid ? `${s.nr}-${s.geluid.nr}` : `${s.nr}-`; if (pestroep !== null && pestroep !== rp && s.geluid) wijsje([[784, 0, .12], [988, 110, .2]]); pestroep = rp
  const wat = !l ? 'De kaarten zijn geschud.' : { legt: `${naam(l.w)} legt ${knaam(l.kaart || 'j1')}${l.kleur ? ` en kiest ${KTN[l.kleur]}` : ''}.`, straf: `${naam(l.w)} pakt ${l.n} strafkaarten. Au.`, pakt: `${naam(l.w)} pakt ${l.n ? 'een kaart' : 'niets, want de stapel is op'}.`, past: `${naam(l.w)} past.`, betrapt: `Betrapt! ${naam(l.w === 'm' ? 'a' : 'm')} vergat Laatste kaart te zeggen en pakt er 2.`, vals: `Vals alarm. ${naam(l.w)} pakt zelf een kaart.` }[l.wat]
  if (s.uit) return schil(winst(s.uit), prijsregel('pesten'), h('p.zegt', {}, `${naam(s.uit === 'm' ? 'a' : 'm')} had er nog ${s.over[s.uit === 'm' ? 'a' : 'm'].length}:`), h('div.hand.kijk', {}, s.over[s.uit === 'm' ? 'a' : 'm'].map(k => kaartje(k))), h('div.knoppen', {}, h('button.knop', { onclick: begin }, 'Nog een keer')), telling(d.pestenstand))
  const mag = new Set(s.mag), orde = k => k[0] === 'j' ? 99 : 'shkr'.indexOf(k[0]) * 15 + kwaarde(k), n = s.aantal[o]
  const leg = k => { if (!mijn) return meld(`${naam(o)} is aan de beurt.`); if (!mag.has(k)) return s.hand.length === 1 && PTIP[kwaarde(k)] !== undefined ? meld('Eindigen met een pestkaart mag niet. Pak er een.') : s.straf ? meld(`Leg een 2 of een joker, of pak er ${s.straf}.`) : meld('Die past er niet op.'); if (![0, 11].includes(kwaarde(k))) return stuur('leg', { kaart: k }); blad(h('h2', {}, 'Welke kleur wordt het?'), h('div.kleurkeus', {}, [...'shkr'].map(c => h('button', { class: 'hr'.includes(c) ? 'rood' : 'zwart', onclick: () => { dicht(); stuur('leg', { kaart: k, kleur: c }) } }, h('b', {}, KT[c]), KTN[c], h('small', {}, `Jij hebt er ${s.hand.filter(x => x !== k && x[0] === c).length}`)))), h('div.knoppen', {}, h('button.knop.licht', { onclick: dicht }, 'Toch niet'))) }
  const kanroep = s.hand.length <= 2 && !s.roep[ik]
  return schil(
    h('div.pestander', {}, h('div.ruggen', { role: 'img', 'aria-label': `${naam(o)} heeft ${n} kaarten` }, Array.from({ length: Math.min(n, 14) }, () => h('i'))), h('b', {}, `${naam(o)}: ${n} ${n === 1 ? 'kaart' : 'kaarten'}`), s.roep[o] && n <= 2 && h('span.roept', {}, 'Laatste kaart!')),
    h('div.pesttafel', { class: `pesttafel${s.straf ? ' straf' : ''}` }, h('button.krt.rug', { disabled: !mijn || !!s.gepakt || null, 'aria-label': s.straf ? `Pak ${s.straf} kaarten` : 'Pak een kaart', onclick: () => stuur('pak') }, h('span.verstopt', {}, 'Stapel'), h('strong', {}, s.straf && mijn ? `+${s.straf}` : ''), h('small', {}, s.stok)), kaartje(s.top, { klas: nieuw && l?.wat === 'legt' ? 'valt' : '' }), h('div.nukleur', { class: `nukleur ${'hr'.includes(s.kleur) ? 'rood' : 'zwart'}`, 'aria-label': `De kleur is ${KTN[s.kleur]}` }, KT[s.kleur], h('small', {}, KTN[s.kleur]))),
    h('p.zegt', { 'aria-live': 'polite' }, wat, mijn && h('span.stil', {}, s.straf ? ` Leg een 2 of joker, of pak er ${s.straf}.` : s.gepakt ? ' Deze mag je meteen leggen.' : !mag.size ? ' Jij kunt niet, dus pak er een.' : '')),
    h('div.hand', { class: `hand${mijn ? ' beurt' : ''}${s.hand.length > 15 ? ' vol' : ''}` }, [...s.hand].sort((a, b) => orde(a) - orde(b)).map(k => kaartje(k, { soort: 'button', klas: mijn && mag.has(k) ? 'mag' : mijn ? 'dof' : '', onclick: () => leg(k) }))),
    h('div.knoppen', {}, mijn && (s.gepakt ? h('button.knop.licht', { onclick: () => stuur('pas') }, 'Houden en passen') : h('button.knop', { class: `knop${mag.size ? ' licht' : ''}`, onclick: () => stuur('pak') }, s.straf ? `Pak er ${s.straf}` : 'Pak een kaart')), kanroep && h('button.knop.roepknop', { onclick: () => stuur('roep') }, 'Laatste kaart!'), s.kans && n === 1 && h('button.knop.betrap', { onclick: () => stuur('betrap') }, '👀 Betrapt!')))
}

// Wie ben ik?
let wbgehoord = null, wbtekst = ''
function wiebenkaart() {
  const s = d.wieben, o = ander_(), ik = d.wie, begin = () => doe('wieben', { wat: 'nieuw', ...(s ? { toch: true } : {}) })
  const schil = (...k) => h('section.kaart.wb', {}, h('h2', {}, 'Wie ben ik?', s && stopKnop('wieben', !!s.uit)), ...k), strook = (kop, wie, klas = '') => h('div.hoofdband', { class: `hoofdband ${klas}` }, h('small', {}, kop), h('b', {}, wie))
  if (!s) return schil(strook('Jij bent', '?'), h('p', {}, 'Jullie zijn allebei iemand of iets, maar alleen de ander weet wat. Stel hardop vragen waar je ja of nee op kunt zeggen.'), h('p.stil', { style: { marginTop: '8px' } }, 'De ander tikt het antwoord aan. Bij ja mag je door, bij nee is de beurt voorbij. Naast elkaar of via de telefoon werkt allebei.'), h('div.knoppen', {}, h('button.knop', { onclick: begin }, 'Begin')), telling(d.wiebenstand))
  const l = s.laatst, sl = `${s.nr}-${s.zet}-${s.fase}-${s.beurt}`; if (wbgehoord !== sl) { if (wbgehoord && l) { if (l.goed) { /* het feestje klinkt al */ } else if (l.antwoord === 'ja') wijsje([[660, 0, .12], [880, 120, .25]]); else if (l.antwoord === 'beetje') wijsje([[520, 0, .2]]); else wijsje([[330, 0, .15], [247, 150, .3]]) } wbgehoord = sl }
  if (s.uit) return schil(winst(s.uit), ['m', 'a'].map(w => strook(`${naam(w)} was`, s.wie[w], w === s.uit ? 'goud' : '')), h('p.zegt', {}, `${naam(s.uit)} had ${s.vragen[s.uit]} ${s.vragen[s.uit] === 1 ? 'vraag' : 'vragen'} nodig.`), prijsregel('wieben'), h('div.knoppen', {}, h('button.knop', { onclick: begin }, 'Nog een keer')), telling(d.wiebenstand))
  const zin = l && h('p', { class: `wihzin ${l.antwoord === 'ja' ? 'ja' : 'nee'}`, 'aria-live': 'polite' }, h('b', {}, l.antwoord ? { ja: 'Ja', nee: 'Nee', beetje: 'Een beetje' }[l.antwoord] : 'Mis'), l.antwoord ? ` voor ${naam(l.w)}.` : ` ${naam(l.w)} is niet ${l.gok}.`), stand_ = h('p.stil', { style: { textAlign: 'center' } }, `Vragen: ${naam('m')} ${s.vragen.m}, ${naam('a')} ${s.vragen.a}.`)
  const ander = strook(`${naam(o)} is`, s.wie[o])
  if (s.fase === 'gok') return s.beurt === ik ? schil(strook('Jij denkt', s.gok), h('p.zegt', {}, `${naam(o)} kijkt of het goed is.`)) : schil(ander, strook(`${naam(o)} zegt`, s.gok, 'goud'), h('p.zegt', {}, 'Keur je dat goed?'), h('div.knoppen', {}, h('button.knop', { onclick: () => doe('wieben', { wat: 'oordeel', nr: s.nr, goed: true }) }, 'Ja, goed'), h('button.knop.licht', { onclick: () => doe('wieben', { wat: 'oordeel', nr: s.nr, goed: false }) }, 'Nee, fout')))
  if (s.beurt !== ik) return schil(zin, ander, h('p.zegt', {}, `${naam(o)} stelt je een vraag. Wat is het antwoord?`), h('div.knoppen', {}, [['ja', 'Ja', ''], ['beetje', 'Een beetje', ' licht'], ['nee', 'Nee', '']].map(([is, t, k]) => h('button.knop', { class: `knop antw_ ${is}${k}`, onclick: () => doe('wieben', { wat: 'antwoord', nr: s.nr, zet: s.zet, is }) }, t))), !s.vragen[o] && h('button.knop.klein.licht', { style: { margin: '12px auto 0', display: 'flex' }, onclick: () => doe('wieben', { wat: 'ander', nr: s.nr }) }, '🔀 Iemand anders'), stand_)
  const i = h('input', { type: 'text', maxlength: '40', placeholder: 'Ik ben...', 'aria-label': 'Wie denk je te zijn?', enterkeyhint: 'send', oninput: () => { wbtekst = i.value } }); i.value = wbtekst
  return schil(zin, strook('Jij bent', '?', 'goud'), h('p.zegt', {}, `Stel ${naam(o)} hardop een vraag.`), h('form.erbij', { onsubmit: async e => { e.preventDefault(); if (!i.value.trim()) return; document.activeElement?.blur(); const t = i.value; wbtekst = ''; await doe('wieben', { wat: 'gok', nr: s.nr, tekst: t }) } }, i, h('button.knop', { type: 'submit' }, 'Raad')), h('div', { style: { marginTop: '14px' } }, ander), stand_)
}

// Prijzenkast
const vouw = (k, kop, ...in_) => h('details.dossier.vouw', { open: !!open[k], ontoggle: e => { if (e.target === e.currentTarget) open[k] = e.target.open } }, h('summary', {}, kop), in_)
function prijskaart() {
  spellen = d.spellen.map(x => [x.id, x.emoji, x.naam, x.detail])
  const p = d.prijzen, ik = d.wie, naamspel = id => spellen.find(s => s[0] === id)?.[2] || (id === 'gezicht' ? 'Wie is het?' : id), teller = (x, kop) => { const som = Math.max(x.m + x.a, 1); return h('div.stand_', {}, h('div', {}, h('b', {}, x.m), h('span', {}, kop), h('b', {}, x.a)), h('div.streep_', {}, h('i', { style: { width: `${x.m / som * 100}%` } })), h('div', {}, h('small', {}, naam('m')), h('small', {}, naam('a')))) }
  const maandnaam = m => nl({ month: 'long' }, m + '-15'), voor_ = p.punten.m === p.punten.a ? null : p.punten.m > p.punten.a ? 'm' : 'a', nog = p.perbon - p.punten[ik] % p.perbon, open_ = p.bonnen.filter(b => !b.gedaan), i = h('input', { type: 'text', maxlength: '80', placeholder: 'Bijvoorbeeld: een zelfgebakken taart', 'aria-label': 'Eigen idee voor een waardebon' })
  const bon = b => { const van = b.w, a = van === 'm' ? 'a' : 'm'
    if (!b.tekst) return h('div.bon', { class: `bon${b.groot ? ' groot' : ''}` }, h('b', {}, b.groot ? '🎀 Grote prijs' : 'Nieuwe waardebon'), van === ik ? [h('small', {}, 'Kies er één. De andere twee ben je kwijt.'), h('div.bonkeus', {}, b.keuze.map((t, i) => h('button', { onclick: () => confirm(`"${t}" wordt het?`) && doe('bon', { wat: 'kies', id: b.id, i }, 'Die is voor jou.') }, t)))] : h('small', {}, `${naam(van)} mag nog kiezen.`))
    return h('div.bon', { class: `bon${b.gebruikt ? ' ingewisseld' : ''}${b.groot ? ' groot' : ''}` }, h('b', {}, b.groot && '🎀 ', b.tekst), h('small', {}, b.gebruikt ? `${naam(van)} wisselde hem in. ${naam(a)} is aan zet.` : `Voor ${naam(van)}, te krijgen van ${naam(a)}`), van === ik && !b.gebruikt ? h('button.knop.klein', { onclick: () => confirm(`"${b.tekst}" nu inwisselen?`) && doe('bon', { wat: 'wissel', id: b.id }, 'Ingewisseld. Nu is het wachten.') }, 'Wissel in') : b.gebruikt ? h('button.knop.klein.licht', { onclick: () => doe('bon', { wat: 'gedaan', id: b.id }, 'Afgevinkt.') }, 'Gedaan') : null) }
  return [beloningen(), h('section.kaart', {}, h('h2', {}, 'Prijzenkast'), teller(p.punten, 'punten'), h('p.stil', { style: { marginTop: '8px' } }, voor_ ? `${naam(voor_)} staat ${Math.abs(p.punten.m - p.punten.a)} ${Math.abs(p.punten.m - p.punten.a) === 1 ? 'punt' : 'punten'} voor.${p.reeks.n > 1 ? ` ${naam(p.reeks.w)} won de laatste ${p.reeks.n} potjes.` : ''}` : 'Helemaal gelijk. Dat kan zo niet blijven.'), h('div.rangen', {}, ['m', 'a'].map(w => { const r = p.rang[w]; return h('div', {}, h('small', {}, `${naam(w)}, niveau ${r.nr}`), h('b', {}, r.naam), p.spullen[w].titel && h('small.titel_', {}, `🎗️ ${p.spullen[w].titel}`), h('div.balkje', {}, h('i', { style: { background: `var(--${w})`, width: `${r.tot ? (p.punten[w] - r.van) / (r.tot - r.van) * 100 : 100}%` } })), h('small', {}, r.tot ? `Nog ${r.tot - p.punten[w]} tot ${r.hierna}` : 'Hoger kan niet')) }))),
    h('section.kaart', {}, h('h2', {}, '🎯 Uitdagingen'), h('p.stil', {}, 'Voor jullie allebei dezelfde. Ze tellen vanzelf mee als je speelt.'), [['dag', 'Vandaag'], ['week', 'Deze week']].map(([soort, kop]) => [h('h3.plek', {}, kop), p.uitdagingen.filter(u => u.soort === soort).map(u => h('div.uitd', { class: `uitd${u.klaar[ik] ? ' klaar' : ''}` }, h('span', { 'aria-hidden': 'true' }, u.e), h('div', {}, h('b', {}, u.t), ['m', 'a'].map(w => h('div.uitdver', {}, h('small', {}, naam(w)), h('div.balkje', {}, h('i', { style: { background: `var(--${w})`, width: `${u.ver[w] / u.n * 100}%` } })), h('small', {}, u.klaar[w] ? '✓' : u.n > 1 ? `${u.ver[w]}/${u.n}` : '')))), h('em', {}, `+${u.punten}`)))]), h('p.stil', { style: { marginTop: '10px' } }, `Gehaald: ${naam('m')} ${p.uitgedaagd.m}, ${naam('a')} ${p.uitgedaagd.a}.`)),
    h('section.kaart', {}, h('h2', {}, `🏆 Beker van ${maandnaam(d.vandaag.slice(0, 7))}`), teller(p.maand, 'deze maand'), h('p.stil', { style: { marginTop: '8px' } }, 'Wie aan het eind van de maand de meeste punten heeft, wint de beker.'), p.bekers.length ? h('p', { style: { marginTop: '8px' } }, p.bekers.map(b => `${maandnaam(b.m)}: ${b.w === 'gelijk' ? 'gedeeld' : naam(b.w)}`).join(', ')) : null),
    h('section.kaart', {}, h('h2', {}, '🎁 Waardebonnen'), h('p.stil', { style: { marginBottom: '8px' } }, `Elke ${p.perbon} punten kies je een bon uit drie, en bij elke honderd een grote prijs. Jij hebt nog ${nog} ${nog === 1 ? 'punt' : 'punten'} nodig.`), open_.length ? open_.map(bon) : h('p', {}, 'Nog geen bonnen. Dus ook nog geen ontbijt op bed.'), h('details.dossier', { ontoggle: e => { open.bonnen = e.target.open }, open: !!open.bonnen }, h('summary', {}, `Eigen ideeën (${p.eigen.length})`), p.eigen.map(t => h('div.rij', {}, h('div.tekst', {}, t), h('button.knop.klein.licht', { 'aria-label': `Haal ${t} weg`, onclick: () => doe('bon', { wat: 'ideeweg', tekst: t }) }, 'Weg'))), h('form.erbij', { onsubmit: async e => { e.preventDefault(); if (i.value.trim() && await doe('bon', { wat: 'idee', tekst: i.value }, 'Zit in de grabbelton.')) i.value = '' } }, i, h('button.knop', { type: 'submit' }, 'Erbij')))),
    h('section.kaart', {}, h('h2', {}, '🏅 Medailles'), h('div.teams', {}, ['m', 'a'].map(w => h('span', {}, h('i', { style: { background: `var(--${w})` } }), `${naam(w)} ${p.soorten.filter(s => p.medailles[w][s.id]).length} van ${p.soorten.length}`))), (() => { const l = ['m', 'a'].flatMap(w => p.soorten.filter(s => p.medailles[w][s.id]).map(s => ({ s, w, op: p.medailles[w][s.id] }))).sort((x, y) => y.op - x.op).slice(0, 4); return l.length ? [h('h3.plek', {}, 'Laatst verdiend'), l.map(({ s, w }) => h('div.rij', {}, h('span.icoon', { 'aria-hidden': 'true' }, s.e), h('div.tekst', {}, h('b', {}, s.n), h('span.stil', {}, s.u)), h('span.medtel', {}, h('i', { style: { background: `var(--${w})` } }, naam(w)))))] : null })(), vouw('allemed', 'Alle medailles', [...new Set(p.soorten.map(s => s.groep))].map(groep => { const l = p.soorten.filter(s => s.groep === groep), van = w => l.filter(s => p.medailles[w][s.id]).length, k = 'med' + groep; return h('details.dossier', { open: !!open[k], ontoggle: e => { open[k] = e.target.open } }, h('summary', {}, groep, h('span.medtel', {}, ['m', 'a'].map(w => h('i', { style: { background: `var(--${w})` }, 'aria-label': `${naam(w)} ${van(w)} van ${l.length}` }, van(w))), h('small', {}, `van ${l.length}`))), h('div.medailles', {}, l.map(s => { const wie = ['m', 'a'].filter(w => p.medailles[w][s.id]); return h('div', { class: wie.length ? 'van' : '' }, h('span', { 'aria-hidden': 'true' }, s.e), h('b', {}, s.n), h('small', {}, s.u), h('small.wie', {}, wie.length ? wie.map(w => h('i', { style: { background: `var(--${w})` } }, naam(w))) : s.geheim ? '' : 'Nog van niemand')) }))) }))),
    h('section.kaart', {}, vouw('perspel', 'Per spel', h('table.perspel', {}, h('thead', {}, h('tr', {}, h('th', {}, 'Spel'), h('th', {}, naam('m')), h('th', {}, naam('a')), h('th', {}, 'Waard'))), h('tbody', {}, Object.keys(p.waarde).sort((a, b) => { const q = k => { const s = p.per[k]; return s ? s.m + s.a + (s.gelijk || 0) + (s.samen || 0) + (s.verloren || 0) : 0 }; return q(b) - q(a) }).map(k => { const s_ = p.per[k] || {}, s = { m: (s_.m || 0) + (s_.samen || 0), a: (s_.a || 0) + (s_.samen || 0) }; return h('tr', {}, h('th', { scope: 'row' }, naamspel(k)), h('td', { class: s.m > s.a ? 'best' : '' }, s.m), h('td', { class: s.a > s.m ? 'best' : '' }, s.a), h('td.stil', {}, p.waarde[k])) }))))),
    p.log.length ? h('section.kaart', {}, vouw('potjes', 'Laatste potjes', p.log.map(l => h('div.rij', {}, h('div.tekst', {}, h('b', {}, naamspel(l.spel)), h('span.stil', {}, wanneerom(l.op))), h('b', {}, l.uit === 'gelijk' ? 'Gelijk' : l.uit === 'samen' ? `Samen +${l.erbij.m}` : l.uit === 'verloren' ? 'Niet gelukt' : `${naam(l.uit)} +${l.erbij[l.uit]}`))))) : null]
}

// Yahtzee
const VAK = [['een', 'Enen', '⚀'], ['twee', 'Tweeën', '⚁'], ['drie', 'Drieën', '⚂'], ['vier', 'Vieren', '⚃'], ['vijf', 'Vijven', '⚄'], ['zes', 'Zessen', '⚅'], ['drieg', 'Drie gelijk'], ['vierg', 'Vier gelijk'], ['full', 'Full house'], ['klein', 'Kleine straat'], ['groot', 'Grote straat'], ['yahtzee', 'Yahtzee'], ['kans', 'Kans']]
const OOG = [[], [4], [0, 8], [0, 4, 8], [0, 2, 6, 8], [0, 2, 4, 6, 8], [0, 2, 3, 5, 6, 8]]
let rolt = false, houd = { spel: '', worp: 0, vast: [] }, ygegooid = null
const steen = (n, eig = {}) => h('button.steen', eig, Array.from({ length: 9 }, (_, i) => h('i', { class: OOG[n].includes(i) ? 'oog' : '' })))
function yahtzeekaart() {
  const y = d.yahtzee, ik = d.wie, ander = ik === 'm' ? 'a' : 'm', s = d.yahtzeestand || {}, begin = toch => doe('yahtzee', { wat: 'nieuw', ...(toch ? { toch } : {}) })
  const tussen = s.m || s.a ? h('p.stil', { style: { marginTop: '10px' } }, `Gewonnen: ${naam('m')} ${s.m || 0}, ${naam('a')} ${s.a || 0}${s.record ? `. Hoogste score: ${s.record.punten}${s.record.wie ? ` van ${naam(s.record.wie)}` : ''}` : ''}.`) : null
  if (!y) return kaart('Yahtzee', h('p', {}, 'Om de beurt drie keer gooien en een vak kiezen. Je ziet live wat de ander doet.'), h('div.knoppen', {}, h('button.knop', { onclick: () => begin() }, 'Begin een spel')), tussen)
  const mijn = y.beurt === ik, t = y.totaal, laatst = y.laatst
  const vakrij = ([k, n, teken_]) => { const kan = mijn && y.kan[k] !== undefined; return h('tr', {}, h('th', { scope: 'row' }, teken_ && h('span', { 'aria-hidden': 'true' }, teken_ + ' '), n), ['m', 'a'].map(w => { const v = y.blad[w][k], net = laatst?.w === w && laatst.vak === k; return h('td', { class: net ? 'net' : '' }, v !== undefined ? String(v) : w === ik && kan ? h('button', { 'aria-label': `${n}: ${y.kan[k]} punten`, class: y.kan[k] ? '' : 'nul', onclick: () => (y.kan[k] > 0 || confirm(`Nul punten bij ${n}. Zeker weten?`)) && doe('yahtzee', { wat: 'kies', vak: k }) }, y.kan[k]) : '') })) }
  const som = (n, f, klas) => h('tr', { class: klas }, h('th', { scope: 'row' }, n), ['m', 'a'].map(w => h('td', {}, String(f(t[w])))))
  const kop = y.uit ? y.uit === 'gelijk' ? 'Gelijkspel. Allebei gewonnen, of allebei verloren.' : `${naam(y.uit)} wint met ${t[y.uit].alles} tegen ${t[y.uit === 'm' ? 'a' : 'm'].alles}.` : mijn ? y.worp === 0 ? 'Jij bent. Gooi maar.' : y.klaarMetGooien ? y.worp && y.stenen.every(x => x === y.stenen[0]) ? y.blad[ik].yahtzee === 50 ? 'Weer Yahtzee! 100 extra. Kies nog een vak.' : 'Yahtzee! Kies een vak.' : 'Kies een vak.' : 'Tik wat je houdt, of kies een vak.' : `${naam(ander)} is aan de beurt${y.worp ? `, worp ${y.worp} van 3` : ''}.`
  const melding = laatst && !y.worp && !y.uit ? h('p.stil', {}, laatst.vak === 'yahtzee' && laatst.punten ? `${naam(laatst.w)} gooide Yahtzee! 50 punten.` : `${naam(laatst.w)}: ${VAK.find(v => v[0] === laatst.vak)[1].toLowerCase()}, ${laatst.punten} punten${laatst.extra ? `, plus ${laatst.extra} voor weer een Yahtzee` : ''}.`) : null
  const tel_ = y.stenen[0] > 0
  // Welke stenen blijven liggen, weet je eigen telefoon het eerst. Een antwoord van de server dat nog onderweg was, mag dat niet terugdraaien.
  const beurtnu = `${y.op}-${y.beurt}-${Object.keys(y.blad.m).length + Object.keys(y.blad.a).length}`
  if (houd.spel !== beurtnu) houd = { spel: beurtnu, worp: y.worp, vast: [...y.vast] }
  // Binnen een beurt blijft je keuze staan, ook na de tweede en de derde worp.
  else if (y.worp > houd.worp) { if (!houd.worp || y.vast.every(Boolean)) houd.vast = [...y.vast]; houd.worp = y.worp }
  const gegooid = y.worp ? `${beurtnu}-${y.worp}` : ygegooid ?? ''; if (gegooid !== ygegooid) { if (ygegooid !== null && !mijn) { rammel(5 - y.vast.filter(Boolean).length); rolt = true; setTimeout(() => { rolt = false }, 450) } ygegooid = gegooid }
  const vast = mijn ? houd.vast : y.vast, kies_ = i => { if (rolt) return; toon(houd.vast[i] ? 380 : 620, .05, 'triangle', .1); houd.vast = houd.vast.map((v, j) => j === i ? !v : v); teken(); doe('yahtzee', { wat: 'vast', worp: y.worp, alle: houd.vast }) }
  return h('section.kaart.yahtzee', {}, h('h2', {}, 'Yahtzee', h('span', { style: { display: 'flex', gap: '8px' } }, h('button.knop.klein.licht', { onclick: () => (y.uit || !laatst || confirm('Dit spel stoppen en opnieuw beginnen?')) && begin(true) }, 'Nieuw'), stopKnop('yahtzee', !!y.uit))),
    h('p', { style: { fontWeight: 650 }, 'aria-live': 'polite' }, kop), y.uit && prijsregel('yahtzee'), melding,
    h('table', {}, h('thead', {}, h('tr', {}, h('td'), ['m', 'a'].map(w => h('th', { scope: 'col', class: y.beurt === w ? 'beurt' : '' }, naam(w))))), h('tbody', {}, VAK.slice(0, 6).map(vakrij), som('Bonus vanaf 63', x => x.bonus ? '35' : `${x.boven}/63`, 'sub'), VAK.slice(6).map(vakrij), t.m.extra || t.a.extra ? som('Extra yahtzees', x => x.extra, 'sub') : null, som('Totaal', x => y.uit ? x.alles : '?', 'som'))), tussen,
    !y.uit && h('div.worp', {}, h('div.stenen', { class: `stenen${rolt ? ' rolt' : ''}` }, y.stenen.map((n, i) => steen(n, { disabled: !mijn || !tel_ || y.klaarMetGooien || null, 'aria-pressed': String(vast[i]), 'aria-label': n ? `${n}${vast[i] ? ', blijft liggen' : ''}` : 'Nog niet gegooid', onclick: () => kies_(i) }))),
      mijn ? h('button.knop.breed', { disabled: y.klaarMetGooien || null, onclick: async () => { if (rolt) return; if (!(y.worp && houd.vast.every(Boolean))) rammel(y.worp ? 5 - houd.vast.filter(Boolean).length : 5); rolt = true; await doe('yahtzee', { wat: 'gooi', worp: y.worp, alle: houd.vast }); setTimeout(() => { rolt = false }, 450) } }, y.klaarMetGooien ? 'Kies een vak hierboven' : y.worp ? `${vast.some(Boolean) ? `Houd er ${vast.filter(Boolean).length}, gooi de rest` : 'Gooi alles opnieuw'} (nog ${3 - y.worp})` : 'Gooi de stenen') : h('p.stil', { style: { textAlign: 'center' } }, y.worp ? 'Je ziet wat er gebeurt.' : 'Even wachten op de worp.')))
}

// Teken en raad
const KLEUR = ['#1c2340', '#e0352b', '#f08a1d', '#f2c500', '#2c8a57', '#2f6fed', '#8a4fd0', '#ffffff'], KLEURNAAM = ['Zwart', 'Rood', 'Oranje', 'Geel', 'Groen', 'Blauw', 'Paars', 'Gum'], DIK = [7, 18, 44]
let blad_ = { nr: 0, lijnen: [] }, pen = { k: 0, d: 0 }, doek = null, schetsTikker, gokTekst = ''
function trek(l, van = 0) {
  if (!doek?.isConnected) return
  const c = doek.getContext('2d'), m = doek.width / 1000, p = l.p; c.strokeStyle = c.fillStyle = KLEUR[l.k]; c.lineWidth = DIK[l.d] * m; c.lineCap = c.lineJoin = 'round'
  const i = Math.max(van - 2, 0); c.beginPath(); c.moveTo(p[i] * m, p[i + 1] * m); if (p.length - i <= 2) c.lineTo(p[i] * m + .1, p[i + 1] * m); for (let j = i + 2; j < p.length; j += 2) c.lineTo(p[j] * m, p[j + 1] * m); c.stroke()
}
function hertrek() { if (!doek) return; const c = doek.getContext('2d'); c.fillStyle = '#fff'; c.fillRect(0, 0, doek.width, doek.height); blad_.lijnen.forEach(l => trek(l)) }
/// Een stukje lijn van de ander, rechtstreeks op het doek.
function schetsBij(e) {
  if (!d?.schets || d.schets.tekenaar === d.wie) return
  if (e.nr !== blad_.nr) blad_ = { nr: e.nr, lijnen: [] }
  if (e.wat) { blad_.lijnen.length = Math.min(blad_.lijnen.length, e.n ?? 0); return hertrek() }
  if (e.i > blad_.lijnen.length) return haalSchets()
  const l = blad_.lijnen[e.i] ||= { k: e.k, d: e.d, p: [] }, van = l.p.length; if (e.vanaf !== undefined && e.vanaf !== van) return haalSchets(); l.p.push(...e.p); trek(l, van)
}
/// Geraden, of de tijd is om. De tekenaar stopt meteen, ook midden in een streep.
async function schetsUit(nr) {
  if (d?.schets?.nr !== nr || d.schets.fase !== 'bezig') return
  try { const n = doenr, vers = await vraag('/api/alles'); if (n !== doenr) return ververs(); if (vers.schets?.nr === nr && vers.schets.fase === 'bezig') return; d = vers; uitrij = []; sleept = uitgesteld = false; if (plek === 'spelen' && spelkeus === 'schets') { if (document.activeElement?.matches('.schets input')) document.activeElement.blur(); gokTekst = ''; teken() } } catch { ververs() }
}
async function haalSchets() { try { const r = await vraag('/api/schets'); if (r.nr === d.schets?.nr && d.schets.tekenaar !== d.wie || !blad_.lijnen.length) { blad_ = { nr: r.nr, lijnen: r.lijnen }; hertrek() } } catch { /* zo weer */ } }
// Versturen: steeds één bericht tegelijk, met alles erin wat intussen getekend is. Zo loopt de ander nooit verder achter dan één heen en weer.
let uitrij = [], pompt = false
async function pomp() {
  if (pompt) return; pompt = true
  let mis = 0
  try {
    while (uitrij.length) {
      const x = uitrij[0]; let bericht = x
      if (x.lijn) { const p = x.lijn.p.slice(x.gestuurd, x.gestuurd + 390); if (!p.length) { if (x.lijn.af) { uitrij.shift(); continue } break } bericht = { nr: x.nr, i: x.i, k: x.lijn.k, d: x.lijn.d, vanaf: x.gestuurd, p } }
      try { await vraag('/api/schets', bericht); mis = 0; if (x.lijn) x.gestuurd += bericht.p.length; else uitrij.shift() } catch (e) { if (++mis === 2) schetsUit(x.nr); if (mis > 6 || d?.schets?.nr !== x.nr || d.schets.fase !== 'bezig') { uitrij = []; break } await new Promise(k => setTimeout(k, 150 * mis)) }
    }
  } finally { pompt = false }
}
const stuurLijn = x => { uitrij.push(x); pomp() }
let uitgesteld = false
const na_ = () => { sleept = false; if (uitgesteld) { uitgesteld = false; teken() } }
function tekendoek(s) {
  // Zolang het dezelfde ronde is, blijft het dezelfde vel. Een nieuw vel midden in een streep gaf losse lijnen.
  const wie = `${s.nr}|${s.fase === 'bezig'}|${s.tekenaar === d.wie}`; if (doek?.dataset.wie === wie) return doek
  const c = doek = h('canvas.doek', { width: 800, height: 800, role: 'img', 'aria-label': 'Tekening' }); c.dataset.wie = wie
  if (blad_.nr !== s.nr) { uitrij = []; blad_ = { nr: s.nr, lijnen: [] }; if (s.fase !== 'woord') haalSchets() }
  requestAnimationFrame(hertrek)
  if (s.tekenaar !== d.wie || s.fase !== 'bezig') return c
  let lijn = null
  const punt = e => { const r = c.getBoundingClientRect(); if (!c.isConnected || r.width < 20) return null; return [Math.round(Math.min(Math.max((e.clientX - r.left) / r.width * 1000, 0), 1000)), Math.round(Math.min(Math.max((e.clientY - r.top) / r.height * 1000, 0), 1000))] }
  c.addEventListener('pointerdown', e => { if (lijn) return; e.preventDefault(); try { c.setPointerCapture(e.pointerId) } catch { /* muis */ } const p = punt(e); if (!p) return; sleept = true; lijn = { k: pen.k, d: pen.k === 7 ? 2 : pen.d, p }; const i = blad_.lijnen.length; blad_.lijnen.push(lijn); trek(lijn); stuurLijn({ nr: s.nr, i, lijn, gestuurd: 0 }) })
  c.addEventListener('pointermove', e => { if (!lijn) return; e.preventDefault(); const doel = punt(e); if (!doel) return; const a = [lijn.p.at(-2), lijn.p.at(-1)], marge = 60
    for (const x of e.getCoalescedEvents?.().length ? e.getCoalescedEvents() : [e]) {
      // Sommige iPhones geven bij de tussenpunten een verkeerde plek. Wat niet tussen hier en daar ligt, telt niet.
      const p = punt(x), l = lijn.p; if (!p || [0, 1].some(n => p[n] < Math.min(a[n], doel[n]) - marge || p[n] > Math.max(a[n], doel[n]) + marge)) continue
      if (Math.hypot(p[0] - l.at(-2), p[1] - l.at(-1)) < 4) continue; const van = l.length; l.push(...p); trek(lijn, van)
    }
    pomp() })
  const los = () => { if (!lijn) return; lijn.af = true; lijn = null; pomp(); na_() }
  c.addEventListener('pointerup', los); c.addEventListener('pointercancel', los); c.addEventListener('touchmove', e => e.preventDefault(), { passive: false })
  return c
}
function schetskaart() {
  clearInterval(schetsTikker)
  const s = d.schets, zet = (wat, eig = {}) => doe('schets', { wat, ...eig }), st = s?.stand || {}, tussen = st.m || st.a ? h('p.stil', { style: { marginTop: '10px' } }, `Spellen gewonnen: ${naam('m')} ${st.m || 0}, ${naam('a')} ${st.a || 0}.`) : null
  if (!s) return kaart('Teken en raad', h('p', {}, 'Jij krijgt een woord en tekent het. De ander ziet de tekening ontstaan en raadt wat het is. Zes rondes, om de beurt.'), h('p.stil', { style: { marginTop: '8px' } }, 'Snel geraden is 3 punten, daarna 2 en dan 1. De tekenaar krijgt er 2 als het wordt geraden.'), h('div.knoppen', {}, h('button.knop', { onclick: () => zet('nieuw') }, 'Ik begin met tekenen')), tussen)
  const ik = s.tekenaar === d.wie, kopje = h('div.schetskop', {}, h('span', {}, `Ronde ${s.ronde} van ${s.rondes}`), h('b', {}, `${naam('m')} ${s.punten.m} - ${s.punten.a} ${naam('a')}`)), stop = h('button.knop.klein.licht', { onclick: () => confirm('Het spel stoppen? De punten van dit spel zijn dan weg.') && zet('stop') }, 'Stop')
  const schil = (...k) => s.fase === 'bezig' ? h('section.kaart.schets.bezig', {}, h('div.schetskop', {}, h('span', {}, `Ronde ${s.ronde}/${s.rondes}`), h('b', {}, `${naam('m')} ${s.punten.m} - ${s.punten.a} ${naam('a')}`), stop), ...k) : h('section.kaart.schets', {}, h('h2', {}, 'Teken en raad', s.fase !== 'einde' && stop), kopje, ...k)
  if (s.fase === 'woord') return schil(ik ? [h('p.stil', { style: { textAlign: 'center' } }, `Teken dit. Niet laten zien aan ${naam(s.rader)}!`), h('p.tekenwoord', {}, s.woord), h('div.knoppen', {}, h('button.knop', { onclick: () => zet('begin') }, 'Begin, de tijd loopt'), !s.gewisseld && h('button.knop.licht', { onclick: () => zet('ander') }, 'Ander woord'))] : h('p', { style: { margin: '14px 0' } }, `${naam(s.tekenaar)} kijkt naar het woord en denkt na. Of doet alsof.`))
  if (s.fase === 'bezig') {
    const eind = Date.now() + s.over, klok = h('span.klok', { role: 'timer' }), streep = h('i'), loop = () => { const r = Math.max(eind - Date.now(), 0); klok.textContent = `${Math.ceil(r / 1000)}`; streep.style.width = `${r / s.tijd * 100}%`; klok.classList.toggle('haast', r < 15000); if (!r) { clearInterval(schetsTikker); if (!sleept) document.activeElement?.blur(); sleept = false; setTimeout(async () => { try { d = await vraag('/api/alles'); teken() } catch { /* zo weer */ } }, 300) } }; loop(); schetsTikker = setInterval(loop, 250)
    const boven = h('div.tijd', {}, h('div.balkje', {}, streep), klok)
    if (ik) return schil(h('p.tekenwoord.klein_', {}, s.woord), boven, tekendoek(s), h('div.kleuren', { role: 'group', 'aria-label': 'Kleur' }, KLEUR.map((k, i) => h('button', { 'aria-label': KLEURNAAM[i], 'aria-pressed': String(pen.k === i), style: { background: k }, onclick: e => { pen.k = i; for (const b of e.currentTarget.parentNode.children) b.setAttribute('aria-pressed', String(b === e.currentTarget)) } }, i === 7 ? '🧽' : ''))),
      h('div.knoppen', {}, h('button.knop.licht', { onclick: e => { pen.d = (pen.d + 1) % 3; e.currentTarget.textContent = ['Dun', 'Dik', 'Heel dik'][pen.d] } }, ['Dun', 'Dik', 'Heel dik'][pen.d]), h('button.knop.licht', { onclick: () => { if (!blad_.lijnen.length) return; blad_.lijnen.pop(); hertrek(); stuurLijn({ nr: s.nr, wat: 'terug', n: blad_.lijnen.length }) } }, 'Terug'), h('button.knop.licht', { onclick: () => { blad_.lijnen = []; hertrek(); stuurLijn({ nr: s.nr, wat: 'wis', n: 0 }) } }, 'Wis')), gokjes(s))
    const i = h('input', { type: 'text', maxlength: '40', placeholder: 'Wat is het?', 'aria-label': 'Wat is het?', autocomplete: 'off', autocapitalize: 'none', enterkeyhint: 'send', oninput: () => { gokTekst = i.value } }); i.value = gokTekst
    return schil(boven, tekendoek(s), h('p.streepjes', { 'aria-label': `${s.letters.replace(/ /g, '').length} letters` }, [...s.letters].map(c => h('i', { class: c === ' ' ? 'leeg' : '' }))), h('form.erbij', { 'data-blijf': '1', onsubmit: async e => { e.preventDefault(); const t = i.value.trim(); if (!t) return; gokTekst = ''; await zet('gok', { tekst: t, nr: s.nr + '-' + s.gokken.length }); if (d.schets?.fase === 'bezig') document.querySelector('.schets input')?.focus() } }, i, h('button.knop', { type: 'submit' }, 'Raad')), gokjes(s))
  }
  const einde = s.fase === 'einde'
  return schil(h('p', { style: { fontWeight: 650, margin: '12px 0 4px' } }, s.geraden ? `${naam(s.rader)} heeft het geraden: ${s.woord}!` : `De tijd is om. Het was: ${s.woord}.`), h('p.stil', {}, s.geraden ? `${naam(s.rader)} krijgt ${s.erbij[s.rader]}, ${naam(s.tekenaar)} krijgt ${s.erbij[s.tekenaar]}.` : 'Geen punten. De kunst was zijn tijd vooruit.'), tekendoek(s),
    einde ? [h('p.tekenwoord.klein_', {}, s.winnaar === 'gelijk' ? 'Gelijkspel!' : `${naam(s.winnaar)} wint!`), prijsregel('schets'), h('div.knoppen', {}, h('button.knop', { onclick: () => zet('nieuw') }, 'Nog een keer')), tussen] : h('div.knoppen', {}, h('button.knop', { onclick: () => zet('volgende', { nr: s.nr }) }, `Volgende: ${naam(s.rader)} tekent`)))
}
const gokjes = s => s.gokken.length ? h('p.gokjes', { 'aria-live': 'polite' }, s.gokken.slice(0, 6).map(g => h('span', { class: g.bijna ? 'bijna' : '' }, g.bijna ? `${g.t}: bijna!` : g.t))) : null

// Dertig seconden
let dertigTikker, piep = null
const TEAMKLEUR = ['#2f6fed', '#d6457a', '#1d8a5f', '#c2741b']
function toeter(hoog, lang) { try { const o = piep.createOscillator(), g = piep.createGain(); o.frequency.value = hoog; g.gain.setValueAtTime(.25, piep.currentTime); g.gain.exponentialRampToValueAtTime(.001, piep.currentTime + lang); o.connect(g).connect(piep.destination); o.start(); o.stop(piep.currentTime + lang) } catch { /* dan zonder geluid */ } }
/** Het bord: een slang van vakjes, met per team een fiche. */
function bord(s) {
  const ns = 'http://www.w3.org/2000/svg', el = (t, a, x) => { const e = document.createElementNS(ns, t); for (const [k, v] of Object.entries(a)) e.setAttribute(k, v); if (x !== undefined) e.textContent = x; return e }
  const b = 7, r = Math.ceil((s.lengte + 1) / b), plek = i => { const y = Math.floor(i / b), x = y % 2 ? b - 1 - i % b : i % b; return [x * 48 + 26, (r - 1 - y) * 48 + 26] }, svg = el('svg', { viewBox: `0 0 ${b * 48 + 4} ${r * 48 + 4}`, class: 'bord', role: 'img', 'aria-label': s.teams.map(t => `${t.naam} staat op ${t.plek} van ${s.lengte}`).join(', ') })
  svg.append(el('polyline', { points: Array.from({ length: s.lengte + 1 }, (_, i) => plek(i).join(',')).join(' '), class: 'pad' }))
  for (let i = 0; i <= s.lengte; i++) { const [x, y] = plek(i); svg.append(el('circle', { cx: x, cy: y, r: 19, class: i === 0 || i === s.lengte ? 'vak eind' : 'vak' }), el('text', { x, y: y + (i && i < s.lengte ? 4.5 : 5), class: 'nr' }, i === 0 ? 'Start' : i === s.lengte ? '🏁' : i)) }
  s.teams.forEach((t, n) => { const [x, y] = plek(t.plek), samen = s.teams.map((u, j) => [u, j]).filter(([u]) => u.plek === t.plek).map(u => u[1]), k = samen.indexOf(n), uit = samen.length > 1 ? 9 : 0, hoek = k / samen.length * Math.PI * 2; svg.append(el('circle', { cx: x + Math.cos(hoek) * uit, cy: y + Math.sin(hoek) * uit, r: samen.length > 1 ? 10 : 14, fill: TEAMKLEUR[n], class: 'fiche' }), el('text', { x: x + Math.cos(hoek) * uit, y: y + Math.sin(hoek) * uit + 4.5, class: 'ficheletter' }, [...t.naam][0]?.toUpperCase() || '')) })
  return svg
}
function dertigBlad() {
  const v = [0, 1, 2, 3].map(i => h('input', { type: 'text', maxlength: '20', id: 'dt' + i, 'aria-label': `Team ${i + 1}`, placeholder: i < 2 ? `Team ${i + 1}` : `Team ${i + 1} (mag leeg)`, style: { marginTop: '8px' } })), st = h('input', { type: 'checkbox', id: 'ds' })
  blad(h('form', { onsubmit: async e => { e.preventDefault(); if (await doe('dertig', { wat: 'nieuw', teams: v.map(x => x.value.trim()).filter(Boolean), steen: st.checked, toch: true })) dicht() } }, h('h2', {}, 'Spelen met teams'), h('p.stil', {}, 'Voor als er visite is. Geef de telefoon door aan wie uitlegt.'), v, h('label', { style: { display: 'flex', gap: '12px', alignItems: 'center', margin: '16px 0' } }, st, 'Met dobbelsteen: na elke beurt gaan er 0, 1 of 2 stappen af'), h('div.knoppen', {}, h('button.knop', { type: 'submit' }, 'Begin'), h('button.knop.licht', { type: 'button', onclick: dicht }, 'Annuleer'))))
}
function dertigkaart() {
  clearInterval(dertigTikker)
  const s = d.dertig, zet = (wat, eig = {}) => doe('dertig', { wat, nr: d.dertig?.nr, ...eig }), x = s?.stand || {}, begin = () => doe('dertig', { wat: 'nieuw', toch: true }), tussen = x.m || x.a ? h('p.stil', { style: { marginTop: '10px' } }, `Gewonnen: ${naam('m')} ${x.m || 0}, ${naam('a')} ${x.a || 0}.`) : null
  if (!s) return kaart('30 seconden', h('p', {}, 'Je krijgt vijf woorden en een halve minuut. Omschrijf ze zonder het woord zelf, een deel ervan of een vertaling te noemen.'), h('p.stil', { style: { marginTop: '8px' } }, 'Elk goed geraden woord is een stap op het bord. Met zijn tweeën krijgt degene die raadt de stappen. Wie het eerst bij de vlag is, wint.'), h('div.knoppen', {}, h('button.knop', { onclick: begin }, 'Wij tweeën'), h('button.knop.licht', { onclick: dertigBlad }, 'Met teams')), tussen)
  const t = s.teams[s.beurt], ik = s.uitlegger === d.wie, l = s.laatst, aantal = s.goed?.filter(Boolean).length || 0
  const stop = h('button.knop.klein.licht', { onclick: () => confirm('Dit spel stoppen?') && doe('dertig', { wat: 'stop' }) }, 'Stop'), schil = (...k) => h('section.kaart.dertig', {}, h('h2', {}, '30 seconden', stop), ...k)
  const woorden = s.kaart && h('div.woordkaart', {}, s.kaart.map((k, i) => h('button', { 'aria-pressed': String(s.goed[i]), disabled: !ik || null, onclick: () => { s.goed[i] = !s.goed[i]; teken(); doe('dertig', { wat: 'goed', nr: s.nr, i, goed: s.goed[i] }) } }, h('span', {}, h('b', {}, k.t), h('small', {}, k.c)), h('i', { 'aria-hidden': 'true' }, s.goed[i] ? '✓' : ''))))
  if (s.fase === 'bezig') {
    const eind = Date.now() + s.over, klok = h('div.grootklok', { role: 'timer' }), streep = h('i'); let vorig = 99
    const loop = () => { const r = Math.max(eind - Date.now(), 0), n = Math.ceil(r / 1000); klok.textContent = n; streep.style.width = `${r / s.tijd * 100}%`; klok.classList.toggle('haast', n <= 5); if (n !== vorig && piep) { if (n <= 5 && n > 0) toeter(660, .12); if (n === 0) toeter(330, .9) } vorig = n; if (!r) { clearInterval(dertigTikker); setTimeout(async () => { try { d = await vraag('/api/alles'); teken() } catch { /* zo weer */ } }, 250) } }; loop(); dertigTikker = setInterval(loop, 200)
    return schil(klok, h('div.balkje', {}, streep), ik ? [h('p.stil', { style: { textAlign: 'center', margin: '10px 0' } }, 'Tik aan wat goed is geraden.'), woorden] : [h('p', { style: { textAlign: 'center', fontWeight: 650, margin: '16px 0 4px' } }, `Raden maar! ${naam(s.uitlegger)} legt uit.`), h('p.stil', { style: { textAlign: 'center' } }, `${aantal} van de 5 goed`)])
  }
  if (s.fase === 'tel') return schil(h('p', { style: { fontWeight: 650, margin: '4px 0 10px' } }, aantal === 5 ? 'Alle vijf goed!' : 'De tijd is om.'), woorden, h('p.stil', { style: { marginTop: '12px' } }, !ik ? `${aantal} van de 5 goed. Kijk rustig wat je had en druk dan door. Klopt er iets niet, dan kan ${naam(s.uitlegger)} het nog aanpassen.` : s.duo ? `Klopt het? Je kunt nog iets aan- of uitzetten. ${t.naam} kijkt mee en drukt door.` : 'Klopt het? Je kunt nog iets aan- of uitzetten.'),
    (s.duo ? !ik : ik) && h('div.knoppen', {}, h('button.knop', { onclick: () => zet('loop') }, s.duo ? 'Gezien, verder' : `${aantal} goed, ${t.naam} loopt`)))
  const verslag_ = l && h('p.stil', { style: { margin: '8px 0' } }, `${s.teams[l.team].naam} had er ${l.goed} goed${s.steen ? `, de dobbelsteen haalde er ${l.min} af` : ''} en ging van ${l.van || 'start'} naar ${l.naar === s.lengte ? 'de finish' : l.naar || 'start'}.`)
  if (s.fase === 'einde') return schil(h('p.tekenwoord', {}, `${s.teams[s.winnaar].naam} wint! 🏁`), s.duo && prijsregel('dertig'), verslag_, bord(s), h('div.knoppen', {}, h('button.knop', { onclick: () => s.duo ? begin() : doe('dertig', { wat: 'nieuw', teams: s.teams.map(y => y.naam), steen: s.steen }) }, 'Nog een keer')), tussen)
  return schil(h('div.teams', {}, s.teams.map((y, n) => h('span', { class: n === s.beurt ? 'nu' : '' }, h('i', { style: { background: TEAMKLEUR[n] } }), `${y.naam} ${y.plek}`))), verslag_, bord(s), h('p', { style: { fontWeight: 650, margin: '12px 0 0' } }, s.duo ? ik ? `Jij legt uit, ${t.naam} raadt.` : `${naam(s.uitlegger)} legt uit, jij raadt.` : `${t.naam} is aan de beurt. Geef de telefoon aan wie uitlegt.`),
    !s.duo || ik ? h('div.knoppen', {}, h('button.knop', { onclick: () => { try { piep ||= new (window.AudioContext || window.webkitAudioContext)(); piep.resume() } catch { /* dan zonder geluid */ } zet('begin') } }, 'Toon de kaart en start de tijd')) : h('p.stil', {}, 'Zet je schrap.'))
}

// Galgje met een kat in plaats van een galg
async function galg(eig, zeg) { const r = await doe('galg', eig, zeg); if (!r) { try { d = await vraag('/api/alles'); teken() } catch { /* zo weer */ } } return r }
function galgkaart() {
  const g = d.galg, ander = d.wie === 'm' ? 'a' : 'm', s = g?.stand || {}, uitslag = [s.m && `${naam('m')} ${s.m}`, s.a && `${naam('a')} ${s.a}`, s.samen && `samen ${s.samen}`, s.kat && `de kat ${s.kat}`].filter(Boolean).join(', ')
  const knoppen = h('div.knoppen', {}, h('button.knop', { onclick: () => galg({ wat: 'nieuw' }) }, g?.uit ? 'Nog een woord' : 'Raad een woord'), h('button.knop.licht', { onclick: woordBlad }, `Bedenk er een voor ${naam(ander)}`))
  if (!g) return kaart('Galgje', h('p', {}, 'Raad het woord, letter voor letter. Bij elke foute letter sluipt de kat dichter naar de vis.'), h('p.stil', { style: { marginTop: '8px' } }, 'Raad samen een woord van het huis, of bedenk er stiekem een voor de ander.'), knoppen)
  const kat = Math.min(g.fout / g.max, 1), mag = !g.uit && g.van !== d.wie, fout = g.letters.filter(l => !g.vakjes.some(v => plat(v) === l.l)).map(l => l.l), tonen = new Set(g.letters.map(l => l.l))
  return kaart('Galgje', h('p.stil', {}, `${g.van ? `${naam(g.van)} bedacht een woord. Hint` : 'Thema'}: ${g.thema}`),
    h('div.sluip', { role: 'img', 'aria-label': `${g.fout} van ${g.max} fout` }, h('span.vis', { style: g.uit === 'verloren' ? { opacity: 0 } : {} }, '🐟'), h('span.kat', { style: { left: `calc(${kat * 100}% - ${kat * 62}px)` } }, g.uit === 'verloren' ? '😸' : '🐈')),
    h('div.woord', { 'aria-label': 'Het woord' }, woordDelen(g.vakjes).map(w => h('span.deel', {}, w.map(v => /^[ '-]$/.test(v) ? h('i.los', {}, v) : h('i', { class: v ? 'vol' : '' }, v || '\u00a0'))))),
    g.uit ? [h('p', { style: { fontWeight: 650, margin: '12px 0 4px' } }, g.uit === 'gewonnen' ? `Geraden${g.van ? ` door ${naam(g.wie)}` : ''}. De vis is veilig.` : `De kat heeft de vis. Het was: ${g.woord}.`), uitslag && h('p.stil', {}, `Stand: ${uitslag}`), knoppen]
      : mag ? [h('div.letters', {}, [...'abcdefghijklmnopqrstuvwxyz'].map(l => h('button', { disabled: tonen.has(l) || null, class: tonen.has(l) ? fout.includes(l) ? 'mis' : 'raak' : '', 'aria-label': `Letter ${l}`, onclick: () => galg({ wat: 'letter', letter: l }) }, l))), h('div.knoppen', {}, h('button.knop.licht', { onclick: gokBlad }, 'Ik weet het!'), h('button.knop.licht', { onclick: () => confirm('Dit woord weggooien?') && galg({ wat: 'weg' }) }, 'Stop'))]
      : [h('p.stil', { style: { marginTop: '12px' } }, `Het woord is ${g.woord}. ${naam(ander)} is aan zet. Gezicht in de plooi.`), h('div.knoppen', {}, h('button.knop.licht', { onclick: () => confirm('Dit woord weggooien?') && galg({ wat: 'weg' }) }, 'Stop'))])
}
const plat = t => t.normalize('NFD').replace(/\p{M}/gu, '').toLowerCase()
const woordDelen = v => v.reduce((r, c) => { if (c === ' ') r.push([]); else r.at(-1).push(c); return r }, [[]])
function woordBlad() {
  const w = h('input', { id: 'gw', type: 'text', maxlength: '28', autocomplete: 'off', autocapitalize: 'none', spellcheck: false }), t = h('input', { id: 'gt', type: 'text', maxlength: '60', placeholder: 'Bijvoorbeeld: iets in de keuken', autocomplete: 'off' })
  blad(h('form', { onsubmit: async e => { e.preventDefault(); if (await galg({ wat: 'nieuw', woord: w.value, hint: t.value, toch: true }, 'Het woord ligt klaar.')) dicht() } }, h('h2', {}, `Een woord voor ${naam(d.wie === 'm' ? 'a' : 'm')}`), h('label', { for: 'gw' }, 'Het woord'), w, h('label', { for: 'gt' }, 'Hint'), t, h('div.knoppen', {}, h('button.knop', { type: 'submit' }, 'Leg klaar'), h('button.knop.licht', { type: 'button', onclick: dicht }, 'Annuleer'))))
}
function gokBlad() { const w = h('input', { id: 'go', type: 'text', maxlength: '40', autocomplete: 'off', autocapitalize: 'none' }); blad(h('form', { onsubmit: e => { e.preventDefault(); const v = w.value; dicht(); galg({ wat: 'woord', woord: v }) } }, h('h2', {}, 'Wat is het woord?'), w, h('p.stil', { style: { margin: '10px 0' } }, 'Heb je het mis, dan komt de kat een stap dichterbij.'), h('div.knoppen', {}, h('button.knop', { type: 'submit' }, 'Dit is het'), h('button.knop.licht', { type: 'button', onclick: dicht }, 'Toch niet')))) }
/** Alles wat op het rad staat: erbij zetten, eraf halen en weer terugzetten. */
function radLijst(r) {
  const i = h('input', { type: 'text', maxlength: '60', placeholder: 'Zet iets op het rad', 'aria-label': 'Zet iets op het rad', enterkeyhint: 'done', autocomplete: 'off' })
  return h('div', { style: { marginTop: '16px' } }, h('form.erbij', { onsubmit: async e => { e.preventDefault(); const t = i.value.trim(); if (!t) return; i.blur(); await doe('radoptie', { id: r.id, optie: t }, `${t} staat erbij.`) } }, i, h('button.knop', { type: 'submit', 'aria-label': 'Zet erbij' }, '+')),
    h('div.radopties', {}, r.opties.map(o => h('span', { class: r.erbij.includes(o) ? 'zelf' : '' }, o, h('button', { 'aria-label': `Haal ${o} eraf`, onclick: () => doe('radoptie', { id: r.id, optie: o, weg: true }) }, '✕')))), r.weg.length > 0 && h('div.knoppen', {}, h('button.knop.klein.licht', { onclick: () => doe('radterug', { id: r.id }, 'Alles staat er weer op.') }, `Zet alles terug (${r.weg.length})`)))
}
function radkaart() {
  const r = d.raden.find(r => r.id === rad) || d.raden[0]; if (!r) return kaart('Rad van fortuin', h('p.stil', {}, 'Nog geen rad.'))
  const n = Math.max(r.opties.length, 1), kleur = ['#2f6fed', '#d6457a', '#1d8a5f', '#c2541b', '#6a4fd0', '#0f7f93', '#a3741a'], ns = 'http://www.w3.org/2000/svg', s = (t, a, x) => { const e = document.createElementNS(ns, t); for (const [k, v] of Object.entries(a)) e.setAttribute(k, v); if (x) e.textContent = x; return e }
  const svg = s('svg', { viewBox: '-105 -112 210 217', class: 'rad', role: 'img', 'aria-label': r.naam }), g = s('g', { style: `transform:rotate(${hoek}deg);transition:transform 4s cubic-bezier(.12,.75,.12,1)` })
  if (n === 1) g.append(s('circle', { r: 100, fill: kleur[0] }))
  r.opties.forEach((o, i) => { const a = i / n * 2 * Math.PI - Math.PI / 2, b = (i + 1) / n * 2 * Math.PI - Math.PI / 2; if (n > 1) g.append(s('path', { d: `M0 0L${100 * Math.cos(a)} ${100 * Math.sin(a)}A100 100 0 ${n < 2 ? 1 : 0} 1 ${100 * Math.cos(b)} ${100 * Math.sin(b)}Z`, fill: kleur[(i + (i === n - 1 && n % kleur.length === 1 ? 1 : 0)) % kleur.length], stroke: '#fff', 'stroke-width': 1 })); g.append(s('text', { x: 87, y: 0, fill: '#fff', 'font-size': n > 12 ? 7 : n > 8 ? 8.5 : 10.5, 'font-weight': 700, 'text-anchor': 'end', 'dominant-baseline': 'central', transform: `rotate(${(i + .5) / n * 360 - 90})` }, o.length > 17 ? o.slice(0, 16) + '…' : o)) })
  svg.append(g, s('circle', { r: 13, fill: '#fff' }), s('path', { d: 'M-9 -111L9 -111L0 -90Z', fill: '#ffc861', stroke: '#1c2340', 'stroke-width': 1.5 }))
  const laatst = d.gedraaid[r.id], uit = h('div.uitslag', { 'aria-live': 'polite' }, laatst ? laatst.uit : ''), rest = h('div.radrest', {}), naar = x => { rest.replaceChildren(...(tablet || !x || !r.opties.includes(x) ? [] : [h('button.knop.klein.licht', { onclick: () => doe('radoptie', { id: r.id, optie: x, weg: true }, `${x} is van het rad af.`) }, `Haal ${x} eraf`)])) }; naar(laatst?.uit)
  return kaart('Rad van fortuin', h('div.chips', { style: { marginBottom: '12px' } }, d.raden.map(x => h('button', { 'aria-pressed': String(x.id === r.id), onclick: () => { rad = x.id; onthoud('rad', rad); hoek = 0; teken() } }, x.naam))), svg, uit, rest,
    h('div.knoppen', {}, h('button.knop', { disabled: !r.opties.length, onclick: async e => { const k = e.currentTarget; k.disabled = true; try { const x = await vraag('/api/doe', { actie: 'draai', id: r.id, stil: true }); d.gedraaid[r.id] = { uit: x.uit }; uit.textContent = ''; naar(); const doel = 360 - (x.index + .5) / n * 360; hoek += 1800 + ((doel - hoek % 360) + 360) % 360; g.style.transform = `rotate(${hoek}deg)`; setTimeout(() => { uit.textContent = x.uit; naar(x.uit); k.disabled = false }, 4100) } catch (f) { meld(f.message); k.disabled = false } } }, 'Draai'), !tablet && !r.auto && h('button.knop.licht', { onclick: () => radForm(r) }, 'Pas aan')), !tablet && radLijst(r), !tablet && h('div.knoppen', { style: { marginTop: '10px' } }, h('button.knop.licht', { onclick: () => radForm({ opties: [] }) }, 'Nieuw rad')))
}
const radForm = r => formulier(r.id ? 'Rad aanpassen' : 'Nieuw rad', [['naam', 'Wat moet het rad beslissen?'], ['opties', 'De keuzes, elk op een eigen regel', 'textarea']], 'rad', { ...r, opties: r.opties.join('\n') }, 'Het lot is er klaar voor.', r.id && !['afwas', 'eten', 'film'].includes(r.id) && (() => doe('radweg', { id: r.id })), v => ({ ...v, opties: v.opties.split('\n') }))

// Moordspel
let zaakKeus = ''
const open = {}
async function spelTik(wat, eig, zeg) { try { spel = await vraag('/api/spel/' + wat, eig); d?.wie === 'gast' ? gastscherm() : teken(); if (zeg) meld(zeg) } catch (e) { meld(e.message) } }
const FASEN = { lobby: 'Wachten op spelers', proloog: 'Het begin', verhoor: 'Verhoor', wending: 'Nieuws!', stemmen: 'De keuze', einde: 'De ontknoping' }
function spelkaart() {
  const s = spel, zet = (wat, x = {}) => doe('spel', { wat, ...(s?.stap !== undefined ? { stap: s.stap } : {}), ...x }).then(haalSpel)
  if (!s || s.geen) return [kaart('Moordspel', h('p', {}, 'Er is iemand vermoord. Niet echt, rustig maar. Jullie krijgen aanwijzingen, verhoren de verdachten en zoeken samen de dader. Of tegen elkaar.'), h('p.stil', { style: { marginTop: '8px' } }, 'Met 2 tot 8 spelers, ongeveer drie kwartier. De Echo vertelt het verhaal, de JBL Bar doet de muziek en de lampen spelen mee.'), s?.zaken && [h('label', { for: 'zaak' }, 'Welke zaak?'), h('select', { id: 'zaak', onchange: e => { zaakKeus = e.target.value; e.target.blur() } }, h('option', { value: '' }, 'Verras ons'), s.zaken.map(z => h('option', { value: z.id, selected: z.id === zaakKeus }, z.titel + (z.gespeeld ? ' (gespeeld)' : ''))))], h('div.knoppen', {}, h('button.knop', { onclick: () => { const zaak = zaakKeus; zaakKeus = ''; zet('nieuw', { zaak }) } }, 'Begin een spel'), h('button.knop.licht', { onclick: () => zet('nieuw', { zaak: zaakKeus, geluid: false }) }, 'Zonder licht en geluid')), h('div.knoppen', {}, h('button.knop.licht.klein', { onclick: () => doe('spel', { wat: 'proef' }, 'De JBL Bar wordt wakker. Even geduld, dan gaat het onweren.') }, '🔊 Test geluid en licht'))),
    s?.ranglijst?.length ? kaart('Beste speurders', s.ranglijst.map((r, i) => h('div.rij', {}, h('span.icoon', { 'aria-hidden': 'true' }, ['🥇', '🥈', '🥉'][i] || '🔎'), h('div.tekst', {}, h('b', {}, r.naam), h('span.stil', {}, `${r.zaken} ${r.zaken === 1 ? 'zaak' : 'zaken'}`)), h('b', {}, `${r.punten} ${r.punten === 1 ? 'punt' : 'punten'}`)))) : null]
  const ik = s.ik, tekst = t => h('p', { style: { margin: '10px 0', fontWeight: 600, lineHeight: 1.45 } }, t)
  const verd = (kies, gekozen, uitleg) => h('div.verd', { style: { marginTop: '14px' } }, s.verdachten.map(v => h(kies ? 'button' : 'div', kies ? { 'aria-pressed': String(gekozen === v.id), onclick: () => kies(v) } : {}, h('span', { 'aria-hidden': 'true' }, v.icoon), h('b', {}, v.naam), uitleg?.(v) || v.wie)))
  const kop = t => h('h3', { style: { margin: '20px 0 4px' } }, t)
  const oud = ik ? ik.kaarten.slice(0, ik.kaarten.length - ik.nieuw.length) : []
  const mij = ik ? [ik.nieuw.length ? [kop('Nieuw, alleen voor jou'), ik.nieuw.map(k => h('div.kaartje.vers', {}, k))] : null,
    ik.gehoord.filter(g => !g.nu).length ? [kop('Wat jij hoorde bij het verhoor'), ik.gehoord.filter(g => !g.nu).map(g => h('div.kaartje', {}, h('b', {}, `${g.icoon} ${g.naam}: `), `"${g.tekst}"`))] : null,
    oud.length ? h('details.dossier', { open: open.dossier ?? s.fase === 'stemmen', ontoggle: e => { open.dossier = e.target.open } }, h('summary', {}, `Mijn dossier (${oud.length})`), oud.map(k => h('div.kaartje', {}, k))) : null,
    ik.opdracht && s.fase !== 'stemmen' && s.fase !== 'einde' ? h('details.dossier', { open: !!open.geheim, ontoggle: e => { open.geheim = e.target.open } }, h('summary', {}, '🤫 Mijn geheime opdracht'), h('div.kaartje', {}, ik.opdracht)) : null] : null
  const klaar = s.spelers.filter(p => p.klaar).length, volgende = t => s.baas ? h('div.knoppen', {}, h('button.knop', { onclick: () => zet('verder') }, t), h('button.knop.licht', { onclick: () => zet('opnieuw') }, '🔁 Lees nog eens voor')) : h('p.stil', { style: { marginTop: '14px' } }, 'De gastheer of gastvrouw gaat zo verder.')
  const uit = [h('p.stil', {}, s.titel), s.stap >= 0 && h('div.stippen', { role: 'img', 'aria-label': `Deel ${s.stap + 1} van ${s.stappen}` }, Array.from({ length: s.stappen }, (_, i) => h('i', { class: i <= s.stap ? 'aan' : '' })))]
  if (s.fase === 'lobby') {
    uit.push(h('p', { style: { margin: '8px 0' } }, 'Laat je gasten dit openen op hun telefoon:'), h('div.kaartje', { style: { textAlign: 'center' } }, h('div', { style: { overflowWrap: 'anywhere' } }, `${location.host}/spel`), h('div', { style: { font: '800 38px ui-rounded,system-ui', letterSpacing: '.18em' } }, s.code)), h('p.stil', { style: { marginTop: '12px' } }, s.spelers.length ? `Doen mee: ${s.spelers.map(p => p.naam).join(', ')}` : 'Er doet nog niemand mee.'), !ik && h('div.knoppen', {}, h('button.knop', { onclick: () => meedoen() }, 'Ik doe ook mee')), s.baas && s.spelers.length >= 2 && h('div.knoppen', {}, h('button.knop', { onclick: () => zet('start') }, 'Start het spel')), s.baas && s.spelers.length < 2 && h('p.stil', {}, 'Je kunt beginnen zodra er twee spelers zijn.'))
  } else if (s.fase === 'proloog') uit.push(tekst(s.intro), kop('De verdachten'), verd(), mij, volgende('Begin het onderzoek'))
  else if (s.fase === 'ronde') uit.push(tekst(s.verteller), h('p', { style: { lineHeight: 1.45 } }, s.bij), mij, kop('De verdachten'), verd(), volgende(['Naar het verhoor', 'Verder. Er is nieuws', 'Tijd om te kiezen'][s.ronde]))
  else if (s.fase === 'verhoor') {
    const nu = ik ? ik.gehoord.filter(g => g.nu) : []
    uit.push(tekst(s.verteller), nu.length ? nu.map(g => h('div.kaartje.vers', {}, h('b', {}, `${g.icoon} ${g.naam}: `), `"${g.tekst}"`)) : null, ik?.nogHoren > 0 ? [kop(nu.length ? 'Je mag er nog één horen' : ik.nogHoren > 1 ? 'Kies er twee, een voor een' : 'Kies er een'), verd(v => nu.some(g => g.wie === v.id) ? 0 : spelTik('hoor', { wie: v.id }), null, v => nu.some(g => g.wie === v.id) ? 'Al gehoord' : null)] : null, h('p.stil', { style: { marginTop: '12px' } }, `${klaar} van ${s.spelers.length} zijn klaar met verhoren.`), mij, volgende('Volgende ronde'))
  } else if (s.fase === 'wending') uit.push(tekst(s.verteller), ik && [kop('Wie verdenk jij nu?'), h('p.stil', {}, 'Niemand ziet dit. Heb je het nu al goed, dan is dat een extra punt.'), verd(v => spelTik('vermoeden', { wie: v.id }), ik.vermoeden)], h('p.stil', { style: { marginTop: '12px' } }, `${klaar} van ${s.spelers.length} hebben een vermoeden.`), mij, volgende('Naar het tweede verhoor'))
  else if (s.fase === 'stemmen') uit.push(tekst(s.verteller), ik ? verd(v => spelTik('stem', { wie: v.id }), ik.stem) : verd(), h('p.stil', { style: { marginTop: '12px' } }, `${s.spelers.filter(p => p.koos).length} van ${s.spelers.length} hebben gekozen.`), ik?.opdracht && h('div.kaartje', { style: { marginTop: '14px' } }, h('p', {}, 'Jouw geheime opdracht: ', ik.opdracht), h('div.knoppen', {}, h('button.knop.klein', { class: `knop klein${ik.gelukt ? '' : ' licht'}`, 'aria-pressed': String(ik.gelukt), onclick: () => spelTik('opdracht', { gelukt: !ik.gelukt }, ik.gelukt ? 'Eerlijk is eerlijk.' : 'Keurig, een punt extra.') }, ik.gelukt ? '✓ Gelukt' : 'Dit is gelukt'))), mij, s.baas && h('div.knoppen', {}, h('button.knop', { onclick: () => s.spelers.every(p => p.koos) || confirm('Nog niet iedereen heeft gekozen. Toch onthullen?') ? zet('onthul') : 0 }, 'Onthul de dader')))
  else if (s.fase === 'einde') { const v = s.verdachten.find(v => v.id === s.oplossing.dader), top = s.oplossing.scores[0]?.punten
    uit.push(h('div', { style: { textAlign: 'center', margin: '12px 0' } }, h('div', { style: { fontSize: '54px' } }, v.icoon), h('h3', { style: { fontSize: '24px' } }, v.naam)), h('p', { style: { lineHeight: 1.45 } }, s.oplossing.tekst), kop('De eindstand'), s.oplossing.scores.map(p => h('div.rij', {}, h('span.icoon', { 'aria-hidden': 'true' }, p.punten === top && top > 0 ? '🏆' : p.goed ? '🕵️' : '🤷'), h('div.tekst', {}, h('b', {}, p.naam), h('span.stil', {}, [p.goed ? 'Had het goed' : p.koos ? `Dacht aan ${p.koos}` : 'Koos niemand', p.vroeg && 'wist het al vroeg', p.gelukt && `opdracht gelukt: ${p.opdracht}`].filter(Boolean).join(', '))), h('b', {}, String(p.punten)))), h('p.stil', { style: { marginTop: '10px' } }, 'Dader goed: 3 punten. Halverwege al goed: 1. Geheime opdracht gelukt: 1.'), s.baas && h('div.knoppen', {}, h('button.knop.licht', { onclick: () => zet('opnieuw') }, '🔁 Lees nog eens voor'))) }
  if (s.baas && s.geluid) uit.push(h('div.knoppen', {}, h('button.knop.licht.klein', { onclick: () => knopje('spel_zachter') }, '🔉 Muziek zachter'), h('button.knop.licht.klein', { onclick: () => knopje('spel_harder') }, '🔊 Muziek harder')))
  if (s.baas) uit.push(h('div.knoppen', {}, h('button.knop.licht', { onclick: () => s.fase === 'einde' || confirm('Het spel stoppen voor iedereen?') ? zet('stop') : 0 }, s.fase === 'einde' ? 'Klaar' : 'Stop het spel')))
  return kaart(`Moordspel: ${s.fase === 'ronde' ? `ronde ${s.ronde + 1}` : FASEN[s.fase].toLowerCase()}`, uit)
}
const meedoen = () => {
  const i = h('input', { value: naam(d.wie), maxlength: '20', 'aria-label': 'Je naam', enterkeyhint: 'done', autocomplete: 'off' })
  blad(h('form', { onsubmit: async e => { e.preventDefault(); try { spel = await vraag('/api/spel/meedoen', { naam: i.value }); dicht(); teken() } catch (x) { meld(x.message) } } }, h('h2', {}, 'Hoe heet je?'), i, h('div.knoppen', {}, h('button.knop', { type: 'submit' }, 'Doe mee'))))
}
async function haalSpel() { try { spel = await vraag('/api/spel') } catch { spel = null } teken() }

// Bladen
function blad(...k) { laag.replaceChildren(h('div.blad', { role: 'dialog', 'aria-modal': 'true' }, h('div.hoek', {}, h('button.kruis', { type: 'button', 'aria-label': 'Sluit', onclick: dicht }, '✕')), k)); laag.hidden = false; laag.querySelector('input,textarea,button:not(.kruis)')?.focus({ preventScroll: true }) }
// Typ je in een venster, dan schuift het naar boven en past het in de ruimte boven het toetsenbord.
const typvak = e => e?.matches?.('textarea, select, input:not([type=checkbox]):not([type=radio]):not([type=range]):not([type=file])'), vv = window.visualViewport
function boventoets() {
  const typt = !laag.hidden && matchMedia('(pointer: coarse)').matches && !!typvak(document.activeElement) && laag.contains(document.activeElement); laag.classList.toggle('typt', typt)
  laag.style.top = typt && vv ? `${Math.max(vv.offsetTop, 0)}px` : ''; laag.style.height = typt && vv ? `${vv.height}px` : ''; laag.style.bottom = typt && vv ? 'auto' : ''
}
laag.addEventListener('focusin', () => { boventoets(); setTimeout(() => { boventoets(); if (laag.classList.contains('typt')) document.activeElement.scrollIntoView({ block: 'nearest' }) }, 350) }); laag.addEventListener('focusout', () => setTimeout(boventoets, 60)); vv?.addEventListener('resize', boventoets); vv?.addEventListener('scroll', boventoets)
// Het toetsenbord van de iPhone verdwijnt pas als het vak wordt losgelaten. Dus loslaten bij versturen en bij sluiten.
function losVak() { const e = document.activeElement; if (e && /^(INPUT|TEXTAREA|SELECT)$/.test(e.tagName)) e.blur() }
addEventListener('submit', losVak, true)
function dicht() { losVak(); laag.hidden = true; laag.replaceChildren(); boventoets() }
laag.addEventListener('click', e => { if (e.target === laag) dicht() }); addEventListener('keydown', e => { if (e.key === 'Escape') dicht() })
function formulier(titel, velden, actie, begin, zeg, verwijder, om = v => v) {
  const inv = {}, f = h('form', { onsubmit: async e => { e.preventDefault(); const v = { ...begin }; for (const [k, i] of Object.entries(inv)) v[k] = i.type === 'checkbox' ? i.checked : i.value; const r = await doe(actie, om(v), zeg); if (r) dicht() } }, h('h2', {}, titel),
    velden.map(([k, t, soort]) => { const w = begin[k] ?? ''; const i = Array.isArray(soort) ? h('select', { id: 'v' + k }, soort.map(o => h('option', { selected: o === w }, o))) : soort === 'textarea' ? h('textarea', { id: 'v' + k, rows: k === 'opties' ? '7' : '3' }, w) : h('input', { id: 'v' + k, type: soort || 'text', inputmode: soort === 'number' ? 'numeric' : null }); if (soort === 'emoji') { i.type = 'text'; i.value = w; inv[k] = i; const kies = () => rij.querySelectorAll('button').forEach(b => b.setAttribute('aria-pressed', String(b.textContent === i.value))), rij = h('div.chips.emojis', {}, ['🍣', '🍕', '🍷', '☕', '🎡', '🎢', '🐾', '🌳', '🏖️', '🚲', '🎭', '🎵', '🖼️', '🏰', '🛍️', '🧶', '✈️', '🗾'].map(o => h('button', { type: 'button', onclick: () => { i.value = i.value === o ? '' : o; kies() } }, o))); i.placeholder = 'Of kies er een van je toetsenbord'; i.oninput = kies; kies(); return [h('label', { for: 'v' + k }, t), rij, i] } if (soort === 'checkbox') i.checked = !!w; else if (!Array.isArray(soort) && soort !== 'textarea') i.value = w; inv[k] = i; return soort === 'checkbox' ? h('label.vink', {}, i, t) : [h('label', { for: 'v' + k }, t), i] }),
    h('div.knoppen', {}, h('button.knop', { type: 'submit' }, 'Bewaar'), h('button.knop.licht', { type: 'button', onclick: dicht }, 'Annuleer')), verwijder && h('div.knoppen', {}, h('button.knop.licht.laat', { type: 'button', onclick: () => { if (confirm('Echt weg?')) { dicht(); verwijder() } } }, 'Verwijder')))
  blad(f)
}

// Schermen
const tabs = [['vandaag', '✅', 'Vandaag'], ['huis', '🏠', 'Huis'], ['films', '🎬', 'Films'], ['eten', '🍲', 'Eten'], ['uitjes', '📍', 'Uitjes'], ['spelen', '🎲', 'Spelen']]
function groet() { const u = new Date().getHours(), t = u < 6 ? 'Nog wakker' : u < 12 ? 'Goedemorgen' : u < 18 ? 'Goedemiddag' : 'Goedenavond', n = d.klusjes.filter(k => k.nu).length; return `${t}${tablet ? '' : `, ${naam(d.wie)}`}. ${n ? n === 1 ? 'Er wacht 1 klusje.' : `Er wachten ${n} klusjes.` : 'Alles is gedaan.'}` }
/// Tijdens een spel blijft het scherm aan. Ga je ergens anders heen, dan mag de telefoon weer slapen.
let wakker = null, wektBezig = false
async function houdAan() {
  const moet = plek === 'spelen' && !!spelkeus && !document.hidden
  if (!moet) { const w = wakker; wakker = null; w?.release().catch(() => {}); return }
  if (wakker || wektBezig || !navigator.wakeLock) return
  wektBezig = true
  try { const w = await navigator.wakeLock.request('screen'); w.addEventListener('release', () => { if (wakker === w) wakker = null }); wakker = w } catch {} finally { wektBezig = false }
  if (wakker && !(plek === 'spelen' && spelkeus)) houdAan()
}
document.addEventListener('visibilitychange', houdAan); addEventListener('pointerup', () => houdAan())
function teken() {
  houdAan()
  if (!d) return
  // Midden in een streep of met een boot aan je vinger blijft het scherm zoals het is.
  if (sleept && plek === 'spelen') { uitgesteld = true; return }
  const inspel = !tablet && plek === 'spelen'; document.body.classList.toggle('zonderkop', inspel); document.body.classList.toggle('inspel', inspel && !!spelkeus); document.documentElement.classList.toggle('schermvol', inspel && !!spelkeus && spelkeus !== 'prijzen'); document.documentElement.classList.toggle('vast', inspel)
  const y = scrollY, n = d.klusjes.filter(k => k.nu).length
  const inhoud = tablet ? (d.koken ? [kookkaart()] : muur()) : { vandaag, huis, films, eten, uitjes, spelen: spelen }[plek]()
  app.replaceChildren(!tablet && !inspel ? h('header.top', {}, h('div', { style: { maxWidth: '588px', margin: '0 auto' } }, h('h1', {}, d.titel), h('p', {}, groet()))) : '', h('main', {}, inhoud), tablet || (inspel && spelkeus) ? '' : h('nav.onder', { 'aria-label': 'Menu' }, tabs.map(([k, i, t]) => h('button', { 'aria-current': plek === k ? 'page' : null, onclick: () => { plek = k; onthoud('plek', k); teken(); scrollTo(0, 0); if (k === 'spelen') haalSpel(); if (k === 'eten') opEten() } }, h('span', { 'aria-hidden': 'true' }, i), t, k === 'vandaag' && n > 0 && h('i.stip', { style: { fontStyle: 'normal' }, 'aria-label': `${n} klusjes` }, n)))))
  passend()
  scrollTo(0, y)
  if (!tablet) feestje()
}
let extraNodig = null
async function inloggen(fout, oud = {}) {
  if (extraNodig === null) try { extraNodig = (await (await fetch('/api/ingang')).json()).extra } catch { extraNodig = false }
  // Het wachtwoord mag je telefoon onthouden. De pincode is daarom geen wachtwoordvak, anders bewaart hij de verkeerde.
  const i = h('input', { type: 'text', inputmode: 'numeric', autocomplete: 'off', maxlength: '12', 'aria-label': 'Pincode', placeholder: 'Pincode', value: oud.pin || '', style: { webkitTextSecurity: 'disc' } }), x = extraNodig && h('input.naam', { type: 'password', name: 'password', id: 'password', autocomplete: 'current-password', maxlength: '200', 'aria-label': 'Wachtwoord', placeholder: 'Wachtwoord' })
  app.replaceChildren(h('form.in', { method: 'post', action: '/', onsubmit: async e => { e.preventDefault(); try { await vraag('/api/inloggen', { pin: i.value, extra: x ? x.value : undefined }); extraNodig = null; begin() } catch (y) { if (y.info?.extra !== undefined) extraNodig = y.info.extra; inloggen(y.message, { pin: i.value }) } } }, h('div', { style: { fontSize: '54px' } }, '🏠'), h('h1', { style: { font: '700 28px/1.2 ui-rounded,system-ui' } }, document.title), h('p', {}, x ? 'Vul de pincode en het wachtwoord in' : 'Vul de pincode in'), x && h('input.verstopt', { type: 'text', name: 'username', autocomplete: 'username', value: 'samen', tabindex: '-1', 'aria-hidden': 'true', readonly: '' }), i, x, h('div.fout', { role: 'alert' }, fout || ''), h('button.knop', { type: 'submit', style: { background: '#ffc861', color: '#1c2340' } }, 'Naar binnen')))
  i.focus()
}
// Voordeur: meekijken en openen met Face ID
const b64 = b => btoa(String.fromCharCode(...new Uint8Array(b))).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, ''), uit64 = t => Uint8Array.from(atob(t.replace(/-/g, '+').replace(/_/g, '/')), c => c.charCodeAt(0))
const wanneerom = t => `${wanneer(new Intl.DateTimeFormat('en-CA', { timeZone: 'Europe/Amsterdam' }).format(t)).toLowerCase()} om ${nl({ hour: '2-digit', minute: '2-digit' }, t)}`
function deurkaart() {
  const x = d.deur; if (!x) return null
  const nieuw = d.wie === 'm' ? x.telefoons.filter(t => !t.goed) : []
  return kaart('Voordeur', h('p.stil', {}, x.gebeld ? `Laatst aangebeld: ${wanneerom(x.gebeld)}` : 'Kijk wie er staat en doe open.'), h('div.knoppen', {}, h('button.knop', { onclick: deurBlad }, '🚪 Naar de voordeur')),
    nieuw.map(t => h('div.vraagje', {}, h('p', {}, `${naam(t.van)} wil met een telefoon de voordeur kunnen openen. Staat daar code ${t.code}?`), h('div.knoppen', {}, h('button.knop', { onclick: () => doe('deurtelefoon', { nr: t.nr, goed: true }, 'Goedgekeurd.') }, 'Ja, goedkeuren'), h('button.knop.licht', { onclick: () => doe('deurtelefoon', { nr: t.nr, weg: true }, 'Geweigerd.') }, 'Nee')))))
}
/// Een schuif die je helemaal naar rechts moet trekken. Per ongeluk lukt dat niet.
function schuifknop(tekst, klaar) {
  const greep = h('i', { 'aria-hidden': 'true' }, '🔑'), label = h('span', {}, tekst), baan = h('div.schuifknop', { role: 'button', tabindex: '0', 'aria-label': `${tekst}. Of houd Enter twee seconden ingedrukt.` }, label, greep); let start = null, x = 0, bezet = false, toets
  const max = () => baan.clientWidth - greep.offsetWidth - 10, zet = v => { x = Math.min(Math.max(v, 0), max()); greep.style.transform = `translateX(${x}px)`; baan.style.setProperty('--ver', max() ? x / max() : 0) }
  const gaat = async () => { bezet = true; baan.classList.add('klaar'); zet(max()); navigator.vibrate?.(30); try { await klaar(t => { label.textContent = t }) } finally { bezet = false; baan.classList.remove('klaar'); label.textContent = tekst; greep.style.transition = 'transform .25s'; zet(0) } }
  baan.addEventListener('pointerdown', e => { if (bezet || !greep.contains(e.target)) return; e.preventDefault(); start = e.clientX - x; greep.style.transition = 'none'; try { baan.setPointerCapture(e.pointerId) } catch { /* muis */ } })
  baan.addEventListener('pointermove', e => { if (start !== null) zet(e.clientX - start) })
  const los = e => { if (start === null) return; start = null; if (e.type === 'pointerup' && x >= max() * .94) return gaat(); greep.style.transition = 'transform .25s'; zet(0) }
  baan.addEventListener('pointerup', los); baan.addEventListener('pointercancel', los)
  baan.addEventListener('keydown', e => { if (e.key === 'Enter' && !e.repeat && !bezet) toets = setTimeout(gaat, 2000) }); baan.addEventListener('keyup', () => clearTimeout(toets))
  return baan
}
/// De eigen sleutel van deze telefoon. De browser bewaart hem en geeft hem nooit uit handen.
let losse = null
const losbak = () => new Promise((ja, nee) => { const r = indexedDB.open('deur', 1); r.onupgradeneeded = () => r.result.createObjectStore('s'); r.onsuccess = () => ja(r.result); r.onerror = () => nee(r.error) })
const losladen = async () => { const b = await losbak(); return new Promise((ja, nee) => { const r = b.transaction('s').objectStore('s').get(d.wie); r.onsuccess = () => ja(r.result || null); r.onerror = () => nee(r.error) }) }
async function losmaken() {
  const p = await crypto.subtle.generateKey({ name: 'ECDSA', namedCurve: 'P-256' }, false, ['sign', 'verify']), ruw = await crypto.subtle.exportKey('spki', p.publicKey), l = { sleutel: p.privateKey, spki: b64(ruw), id: 'los-' + b64(await crypto.subtle.digest('SHA-256', ruw)) }, b = await losbak()
  await new Promise((ja, nee) => { const t = b.transaction('s', 'readwrite'); t.objectStore('s').put(l, d.wie); t.oncomplete = ja; t.onerror = () => nee(t.error) }); navigator.storage?.persist?.(); return l
}
const losteken = async (l, soort, v) => b64(await crypto.subtle.sign({ name: 'ECDSA', hash: 'SHA-256' }, l.sleutel, new TextEncoder().encode(`${soort}|${v}|${location.host}`)))
function deurBlad() {
  const beeld = h('img', { alt: 'De camera bij de voordeur' }), stip = h('span.live', {}, 'Even wachten…'), onder = h('div', {}), kan = window.isSecureContext && !!window.PublicKeyCredential
  let mis = 0, vraagje = null, druk = false
  blad(h('h2', {}, 'Voordeur'), h('p.stil', {}, d.deur.gebeld ? `Laatst aangebeld: ${wanneerom(d.deur.gebeld)}` : 'Zo ziet het er nu buiten uit.'), h('div.camera', {}, beeld, stip), onder)
  const haal = async () => {
    if (!beeld.isConnected) { URL.revokeObjectURL(beeld.src); return }
    if (!document.hidden) try { const r = await fetch(met('/api/deur/beeld')); if (!r.ok) throw 0; const u = URL.createObjectURL(await r.blob()), oud = beeld.src; beeld.src = u; if (oud) URL.revokeObjectURL(oud); mis = 0; stip.textContent = '● Live' } catch { if (++mis > 2) stip.textContent = 'Geen beeld' }
    setTimeout(haal, mis ? 3000 : 1000)
  }
  haal()
  // De vraag ligt alvast klaar, want de iPhone wil Face ID direct na je tik starten.
  const klaarzetten = async () => { vraagje = null; try { vraagje = (await vraag('/api/deur/vraag', {})).vraag } catch (e) { meld(e.message) } }
  const verder = async () => { try { d = await vraag('/api/alles') } catch { /* zo weer */ } if (onder.isConnected) toon() }
  const toon = () => {
    const mijn = d.deur.telefoons.filter(t => t.van === d.wie), goed = mijn.filter(t => t.goed), wacht = mijn.filter(t => !t.goed)
    if (!kan) return onder.replaceChildren(h('p.stil', { style: { margin: '14px 0' } }, d.wie === 'm' ? 'Openen doe je in HomeHub zelf, bij Deurbel.' : 'Openen kan alleen op anne.martijnhol.nl, met Face ID.'), log())
    const losse_ = d.deur.zonder, eigen = losse_ && losse ? mijn.find(t => t.sleutel === losse.id) : null, oude = goed.filter(t => !t.sleutel.startsWith('los-')), los = losse_ && !(!eigen?.goed && oude.length), magopen = los ? eigen?.goed : oude.length
    const open_ = magopen && schuifknop('Schuif om te openen', async zeg => {
      if (druk) return; if (!vraagje) return klaarzetten(); druk = true; const k = { set textContent(t) { zeg(t) } }, v = vraagje; vraagje = null; k.textContent = los ? 'De deur gaat open…' : 'Even kijken wie je bent…'
      try {
        if (los) { await vraag('/api/deur/open', { vraag: v, id: losse.id, hand: await losteken(losse, 'open', v) }); k.textContent = 'De deur is open'; meld('De deur is open.'); await new Promise(r => setTimeout(r, 4000)); druk = false; await klaarzetten(); verder(); return }
        const c = await navigator.credentials.get({ publicKey: { challenge: uit64(v), rpId: location.hostname, userVerification: 'required', timeout: 60000, allowCredentials: oude.map(t => ({ type: 'public-key', id: uit64(t.sleutel) })) } }); k.textContent = 'De deur gaat open…'
        await vraag('/api/deur/open', { vraag: v, id: c.id, client: b64(c.response.clientDataJSON), gegevens: b64(c.response.authenticatorData), hand: b64(c.response.signature), ...(losse_ ? { stap: await (async () => { losse ||= await losmaken(); return { sleutel: losse.spki, hand: await losteken(losse, 'telefoon', v) } })() } : {}) }); k.textContent = 'De deur is open'; meld('De deur is open.'); await new Promise(r => setTimeout(r, 4000))
      } catch (y) { meld(y.name === 'NotAllowedError' ? 'Afgebroken. De deur blijft dicht.' : y.message) } druk = false; await klaarzetten(); verder()
    })
    const meelos = los && !eigen && h('button.knop', { onclick: async () => {
      if (druk) return; if (!vraagje) return klaarzetten(); druk = true; const v = vraagje; vraagje = null
      try { losse = await losmaken(); await vraag('/api/deur/telefoon', { vraag: v, los: true, sleutel: losse.spki, hand: await losteken(losse, 'telefoon', v) }); meld('Gelukt. Nu nog goedkeuren.') } catch (y) { meld(y.message) } druk = false; await klaarzetten(); verder()
    } }, 'Meld deze telefoon aan voor de deur')
    const meedoen = los ? meelos : !mijn.length && h('button.knop', { onclick: async () => {
      if (druk) return; if (!vraagje) return klaarzetten(); druk = true; const v = vraagje; vraagje = null
      try {
        const c = await navigator.credentials.create({ publicKey: { challenge: uit64(v), rp: { id: location.hostname, name: document.title }, user: { id: new TextEncoder().encode('samen-' + d.wie), name: naam(d.wie), displayName: naam(d.wie) }, pubKeyCredParams: [{ type: 'public-key', alg: -7 }], authenticatorSelection: { authenticatorAttachment: 'platform', userVerification: 'required' }, attestation: 'none', timeout: 60000 } })
        await vraag('/api/deur/telefoon', { vraag: v, id: c.id, client: b64(c.response.clientDataJSON), gegevens: b64(c.response.getAuthenticatorData()), sleutel: b64(c.response.getPublicKey()) }); meld('Gelukt. Nu nog goedkeuren.')
      } catch (y) { meld(y.name === 'NotAllowedError' ? 'Afgebroken.' : y.message) } druk = false; await klaarzetten(); verder()
    } }, 'Stel Face ID in voor de deur')
    onder.replaceChildren(...[open_ || h('div.knoppen', {}, meedoen), (los ? !eigen : !mijn.length) && h('p.stil', {}, `Eenmalig. Daarna keurt ${naam('m')} je telefoon goed in HomeHub.`), !goed.length && wacht.map(t => h('p', { style: { margin: '14px 0' } }, `Nog even wachten: ${naam('m')} moet je telefoon goedkeuren in HomeHub, bij Samen, Huis. Jouw code is ${t.code}.`)), !goed.length && wacht.length ? h('div.knoppen', {}, h('button.knop', { onclick: verder }, 'Kijk of het al mag')) : null, log()].flat(3).filter(x => x))
  }
  const log = () => h('div', {}, d.deur.geopend.length ? [h('h3.plek', {}, 'Geopend via deze site'), d.deur.geopend.map(g => h('p.stil', {}, `${naam(g.w)}, ${wanneerom(g.op)}`))] : null, d.deur.telefoons.filter(t => t.goed).map(t => h('button.tekst', { style: { marginTop: '14px', textDecoration: 'underline' }, onclick: async () => { if (confirm('Deze telefoon kan de deur dan niet meer openen. Doorgaan?')) { await doe('deurtelefoon', { nr: t.nr, weg: true }, 'Weggehaald.'); verder() } } }, `Haal de telefoon van ${naam(t.van)} weg`)))
  toon(); if (kan) { klaarzetten(); if (d.deur.zonder) losladen().then(l => { losse = l; toon() }).catch(() => null) }
}
/** Tweede wachtwoord instellen, wijzigen of weghalen. */
function extraKaart() {
  if (d.extra === undefined) return null
  return kaart('Slot op de deur', h('p.stil', {}, d.extra ? 'Er staat een extra wachtwoord op deze site, naast de pincode.' : 'Zet naast de pincode een extra wachtwoord op deze site. Je telefoon kan het onthouden.'), h('div.knoppen', {}, h('button.knop.licht', { onclick: extraBlad }, d.extra ? 'Wijzig het wachtwoord' : 'Stel een wachtwoord in')))
}
function extraBlad() {
  const m = d.wie === 'm', pin = h('input', { id: 'xp', type: 'text', inputmode: 'numeric', autocomplete: 'off', maxlength: '12', style: { webkitTextSecurity: 'disc' } }), oud = h('input', { id: 'xo', type: 'password', autocomplete: 'current-password', maxlength: '200' }), een = h('input', { id: 'xn', type: 'password', name: 'new-password', autocomplete: 'new-password', maxlength: '200', oninput: () => tel() }), twee = h('input', { id: 'xt', type: 'password', autocomplete: 'new-password', maxlength: '200' }), hoe = h('p.stil', { 'aria-live': 'polite', style: { fontSize: '14px', margin: '6px 0' } })
  const tel = () => { const n = [...een.value].length; hoe.textContent = n >= 12 ? `${n} tekens. Prima.` : `Minstens 12 tekens, je hebt er ${n}. Een zinnetje onthoudt het makkelijkst.` }; tel()
  const stuur = async eig => { try { await vraag('/api/extra', { pin: pin.value, oud: oud.value, ...eig }); dicht(); meld(eig.weg ? 'Het extra wachtwoord is eraf.' : 'Het extra wachtwoord staat erop.'); d = await vraag('/api/alles'); teken() } catch (e) { meld(e.message) } }
  blad(h('form', { method: 'post', action: '/', onsubmit: e => { e.preventDefault(); if (een.value !== twee.value) return meld('De twee wachtwoorden zijn niet gelijk.'); stuur({ nieuw: een.value }) } }, h('h2', {}, 'Extra wachtwoord'), h('input.verstopt', { type: 'text', name: 'username', autocomplete: 'username', value: 'samen', tabindex: '-1', 'aria-hidden': 'true', readonly: '' }),
    !m && [h('label', { for: 'xp' }, 'Je pincode'), pin], !m && d.extra && [h('label', { for: 'xo' }, 'Het wachtwoord van nu'), oud], h('label', { for: 'xn' }, 'Nieuw wachtwoord'), een, hoe, h('label', { for: 'xt' }, 'Nog een keer'), twee, h('p.stil', { style: { margin: '12px 0', fontSize: '14px' } }, `Andere telefoons moeten daarna opnieuw inloggen.${m ? '' : ` Vergeten? ${d.namen.m} kan het in de app weghalen.`}`),
    h('div.knoppen', {}, h('button.knop', { type: 'submit' }, 'Bewaar'), h('button.knop.licht', { type: 'button', onclick: dicht }, 'Annuleer')), d.extra && h('div.knoppen', {}, h('button.knop.licht.laat', { type: 'button', onclick: () => confirm('Alleen de pincode is dan nog genoeg om binnen te komen. Doorgaan?') && stuur({ weg: true }) }, 'Haal het wachtwoord weg'))))
}
/** Een gast bij het moordspel ziet alleen het spel. */
function gastscherm(fout, oud = {}) {
  if (spel && !spel.geen) { d ??= { wie: 'gast', namen: {} }; const k = spelkaart(); app.replaceChildren(h('header.top', {}, h('h1', {}, 'Moordspel'), h('p', {}, spel.ik ? `Jij bent ${spel.ik.naam}. Vertrouw niemand.` : '')), h('main', {}, k)); return }
  const c = h('input', { inputmode: 'numeric', maxlength: '4', 'aria-label': 'Code', value: oud.code || '' }), n = h('input.naam', { maxlength: '20', placeholder: 'Je naam', 'aria-label': 'Je naam', enterkeyhint: 'done', autocomplete: 'off', value: oud.naam || '' })
  app.replaceChildren(h('form.in', { onsubmit: async e => { e.preventDefault(); try { spel = await vraag('/api/spel/meedoen', { code: c.value, naam: n.value }); gastscherm(); live(true) } catch (x) { gastscherm(x.message, { code: c.value, naam: n.value }) } } }, h('div', { style: { fontSize: '54px' } }, '🔎'), h('h1', { style: { font: '700 28px/1.2 ui-rounded,system-ui' } }, 'Moordspel'), h('p', {}, 'Vul de code in die op het scherm staat'), c, n, h('div.fout', { role: 'alert' }, fout || ''), h('button.knop', { style: { background: '#ffc861', color: '#1c2340' } }, 'Doe mee')))
}
let bron, peil
function live(gast) {
  if (gast) { clearInterval(peil); peil = setInterval(async () => { try { const oud = JSON.stringify(spel); spel = await vraag('/api/spel'); if (JSON.stringify(spel) !== oud) { const y = scrollY; gastscherm(); scrollTo(0, y) } } catch { /* zo weer */ } }, 2500); return }
  bron?.close(); bron = new EventSource(met('/api/live')); bron.onmessage = ververs; bron.addEventListener('golf', e => golfBij(JSON.parse(e.data))); bron.addEventListener('schets', e => schetsBij(JSON.parse(e.data))); bron.addEventListener('schetsuit', e => schetsUit(JSON.parse(e.data).nr)); let eerder = false; bron.onopen = () => { if (eerder) ververs(); eerder = true }
}
let rust; const ververs = () => { clearTimeout(rust); rust = setTimeout(async () => { if (!laag.hidden || bezig || sleept || /^(INPUT|TEXTAREA|SELECT)$/.test(document.activeElement?.tagName) && app.contains(document.activeElement) && document.activeElement.type !== 'range') return ververs(); try { const versie = d?.versie, n = doenr, vers = await vraag('/api/alles'); if (n !== doenr || sleept) return ververs(); d = vers; if (tablet && versie && d.versie !== versie) return location.reload(); if (plek === 'spelen' || spel) spel = await vraag('/api/spel').catch(() => null); if (!document.querySelector('.film[style*="none"]')) teken() } catch (e) { if (e.code === 401) inloggen() } }, 350) }
async function begin() {
  try { d = await vraag('/api/alles') } catch (e) {
    if (location.pathname === '/spel') { try { spel = await vraag('/api/spel') } catch { spel = null } d = null; gastscherm(); if (spel && !spel.geen) live(true); return }
    if (e.code === 401) return inloggen()
    app.replaceChildren(h('div.in', {}, h('h1', {}, 'Even geen verbinding'), h('p', {}, 'Ben je thuis op de wifi, of heb je internet?'), h('button.knop', { style: { background: '#ffc861', color: '#1c2340' }, onclick: begin }, 'Probeer opnieuw'))); return
  }
  if (location.pathname === '/spel') { plek = 'spelen'; spelkeus = 'moord' }
  const wil = new URLSearchParams(location.search).get('plek'); if (wil && ['vandaag', 'huis', 'films', 'eten', 'uitjes', 'spelen'].includes(wil)) { plek = wil; const sp = new URLSearchParams(location.search).get('spel'); if (d.spellen.some(x => x.id === sp)) spelkeus = sp; history.replaceState(null, '', '/') }
  if (plek === 'spelen') spel = await vraag('/api/spel').catch(() => null)
  teken(); live(); if (plek === 'eten') opEten()
}
// Omlaag trekken om te verversen. Safari kan dat zelf al, de app op het beginscherm en HomeHub niet.
if (navigator.standalone || matchMedia('(display-mode: standalone)').matches || !/Safari\//.test(navigator.userAgent) || new URLSearchParams(location.search).has('trek')) {
  const wiel = h('div.trek', { 'aria-hidden': 'true' }, h('i')); document.body.append(wiel)
  let y0 = null, x0 = 0, ver = 0, laadt = false
  const zet = (n, los) => { wiel.style.transition = los ? 'transform .25s, opacity .25s' : 'none'; wiel.style.transform = `translate(-50%, ${n}px)`; wiel.style.opacity = Math.min(n / 50, 1); wiel.firstChild.style.transform = laadt ? '' : `rotate(${n * 3}deg)` }
  addEventListener('touchstart', e => { y0 = !laadt && plek !== 'spelen' && scrollY <= 0 && laag.hidden && e.touches.length === 1 && e.target.type !== 'range' ? e.touches[0].clientY : null; x0 = e.touches[0].clientX; ver = 0 }, { passive: true })
  addEventListener('touchmove', e => {
    if (y0 === null) return
    const dy = e.touches[0].clientY - y0, dx = Math.abs(e.touches[0].clientX - x0)
    if (!ver && (dx > Math.abs(dy) || dy < 0)) { if (dx > 6 || dy < -4) y0 = null; return }
    if (dy < 8) return
    ver = Math.min((dy - 8) * .5, 90); if (e.cancelable) e.preventDefault(); zet(ver)
  }, { passive: false })
  const los = async () => {
    if (y0 === null) return
    y0 = null; if (ver < 48) return zet(0, true)
    laadt = true; wiel.classList.add('draait'); zet(58, true)
    try { d = await vraag('/api/alles?vers=1'); if (plek === 'spelen' || spel) spel = await vraag('/api/spel').catch(() => null); if (plek === 'eten') opEten(); teken() } catch (e) { if (e.code === 401) inloggen(); else meld('Verversen lukt niet. Ben je verbonden?') }
    setTimeout(() => { laadt = false; wiel.classList.remove('draait'); zet(0, true) }, 500)
  }
  addEventListener('touchend', los); addEventListener('touchcancel', los)
}
document.addEventListener('visibilitychange', () => { if (!document.hidden && d && d.wie !== 'gast') begin() })
begin()
