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
  if (!x) return [kaart('Even kijken', h('p.stil', {}, 'Ik vraag het huis hoe het erbij staat. Duurt dit lang, trek de pagina dan omlaag.')), labelkaart()]
  const lamp = (k, icoon, naam) => { const l = x[k]; return h('div.lamp', { class: `lamp${l.aan ? ' brandt' : ''}` }, h('button.schakel', { 'aria-pressed': String(l.aan), disabled: l.er ? null : '', onclick: () => knopje(k, !l.aan, y => { y[k].aan = !l.aan }) }, h('span.icoon', { 'aria-hidden': 'true' }, icoon), h('b', {}, naam), h('span', {}, !l.er ? 'Niet bereikbaar' : l.aan ? l.fel ? `Aan, ${l.fel}%` : 'Aan' : 'Uit')), l.aan && l.er && schuif('Felheid', k + '_fel', l.fel || 50, (y, v) => { y[k].fel = v })) }
  const scherm = (k, icoon, naam, extra) => h('div.lamp', { class: `lamp${x[k].aan ? ' brandt' : ''}` }, h('button.schakel', { 'aria-pressed': String(x[k].aan), onclick: () => knopje(k, !x[k].aan, y => { y[k].aan = !x[k].aan }) }, h('span.icoon', { 'aria-hidden': 'true' }, icoon), h('b', {}, naam), h('span', {}, x[k].aan ? 'Aan' : 'Uit')), x[k].aan && extra)
  const m = x.muziek
  return [
    kaart('Haken', h('p.stil', { style: { marginBottom: '12px' } }, x.haken ? 'Het haaklicht staat aan. Tel rustig door.' : 'Fel licht bij de bank, zodat je de steken weer ziet.'), h('div.knoppen', { style: { marginTop: 0 } }, h(x.haken ? 'button.knop.licht' : 'button.knop', { 'aria-pressed': String(x.haken), onclick: () => knopje('haken', true, y => { y.haken = true }) }, '🧶 Anne is aan het haken'), h(x.haken ? 'button.knop' : 'button.knop.licht', { onclick: () => knopje('haken', false, y => { y.haken = false }) }, 'Anne is klaar met haken'))),
    kaart('Licht', h('div.lampen', {}, lamp('woonkamer', '🛋️', 'Woonkamer'), lamp('plafond', '💡', 'Plafondlamp'), lamp('keuken', '🍳', 'Keukenlamp'))),
    m && kaart(m.speelt ? 'Er speelt' : 'Muziek op pauze', h('p', { style: { fontWeight: 650, fontSize: '19px', overflowWrap: 'anywhere' } }, m.titel), h('p.stil', {}, [m.artiest, m.op && `op ${m.op}`].filter(Boolean).join(', ')),
      h('div.speler', {}, h('button', { 'aria-label': 'Vorige', onclick: () => knopje('muziek_vorige') }, '⏮'), h('button.groot', { 'aria-label': m.speelt ? 'Pauze' : 'Speel', onclick: () => knopje('muziek_speel', undefined, y => { y.muziek.speelt = !m.speelt }) }, m.speelt ? '⏸' : '▶'), h('button', { 'aria-label': 'Volgende', onclick: () => knopje('muziek_volgende') }, '⏭')), schuif('Volume', 'muziek_volume', m.volume, (y, v) => { y.muziek.volume = v }, 70)),
    kaart('Tv', h('div.lampen', {}, scherm('tv', '📺', 'Tv', h('div.knoppen', {}, h('button.knop.klein.licht', { onclick: () => knopje('tv_zachter') }, 'Zachter'), h('button.knop.klein.licht', { onclick: () => knopje('tv_harder') }, 'Harder'))),
      scherm('apple', '🍏', 'Apple TV', h('div', {}, x.apple.titel && h('p.stil', { style: { marginTop: '8px', overflowWrap: 'anywhere' } }, x.apple.titel), h('div.knoppen', {}, h('button.knop.klein.licht', { onclick: () => knopje('apple_speel', undefined, y => { y.apple.speelt = !x.apple.speelt }) }, x.apple.speelt ? 'Pauze' : 'Speel')))))),
    labelkaart()]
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
    kaart('Recepten', kookfout ? h('p.laat', {}, kookfout) : !r ? h('p.stil', {}, 'Ik blader door het kookboek.') : !r.gekoppeld ? (r.zelf ? koppelen() : h('p.stil', {}, `Het kookboek is nog niet gekoppeld. ${d.namen.m} moet dat een keer doen.`)) : [h('div.knoppen', { style: { marginTop: 0, marginBottom: '14px' } }, h('button.knop', { onclick: receptErbij }, 'Voeg een recept toe')), !r.recepten.length && h('p.stil', {}, 'Nog geen recepten. Plak een link en je hebt er een.'),
      h('div.recepten', {}, r.recepten.map(x => h('button.recept', { onclick: () => receptBlad(x.slug) }, x.foto ? h('img', { src: receptFoto(x), alt: '', loading: 'lazy' }) : h('span.icoon', { 'aria-hidden': 'true' }, '🍲'), h('b', {}, x.naam), h('span', {}, [x.tijd, x.personen && `${x.personen} personen`].filter(Boolean).join(', ')))))])]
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
  blad(x.foto && h('img.receptfoto', { src: receptFoto(x), alt: '' }), h('h2', {}, x.naam), x.tijd && h('p.stil', {}, x.tijd),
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
// Het toetsenbord van de iPhone verdwijnt pas als het vak wordt losgelaten. Dus loslaten bij versturen en bij sluiten.
function losVak() { const e = document.activeElement; if (e && /^(INPUT|TEXTAREA|SELECT)$/.test(e.tagName)) e.blur() }
addEventListener('submit', losVak, true)
function dicht() { losVak(); laag.hidden = true; laag.replaceChildren() }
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
function teken() {
  if (!d) return
  const y = scrollY, n = d.klusjes.filter(k => k.nu).length
  const inhoud = tablet ? (d.koken ? [kookkaart()] : vandaag()) : { vandaag, huis, films, eten, uitjes, spelen: () => [spelkaart(), spel && !spel.geen ? null : radkaart()] }[plek]()
  app.replaceChildren(h('header.top', {}, h('div', { style: { maxWidth: tablet ? 'none' : '588px', margin: '0 auto' } }, h('h1', {}, d.titel), h('p', {}, groet()))), h('main', {}, inhoud), h('nav.onder', { 'aria-label': 'Menu' }, tabs.map(([k, i, t]) => h('button', { 'aria-current': plek === k ? 'page' : null, onclick: () => { plek = k; onthoud('plek', k); teken(); scrollTo(0, 0); if (k === 'spelen') haalSpel(); if (k === 'eten') opEten() } }, h('span', { 'aria-hidden': 'true' }, i), t, k === 'vandaag' && n > 0 && h('i.stip', { style: { fontStyle: 'normal' }, 'aria-label': `${n} klusjes` }, n)))))
  scrollTo(0, y)
}
function inloggen(fout) {
  const i = h('input', { type: 'password', inputmode: 'numeric', autocomplete: 'off', maxlength: '12', 'aria-label': 'Pincode' })
  app.replaceChildren(h('form.in', { onsubmit: async e => { e.preventDefault(); try { await vraag('/api/inloggen', { pin: i.value }); begin() } catch (x) { inloggen(x.message) } } }, h('div', { style: { fontSize: '54px' } }, '🏠'), h('h1', { style: { font: '700 28px/1.2 ui-rounded,system-ui' } }, document.title), h('p', {}, 'Vul de pincode in'), i, h('div.fout', { role: 'alert' }, fout || ''), h('button.knop', { style: { background: '#ffc861', color: '#1c2340' } }, 'Naar binnen')))
  i.focus()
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
  bron?.close(); bron = new EventSource(met('/api/live')); bron.onmessage = ververs
}
let rust; const ververs = () => { clearTimeout(rust); rust = setTimeout(async () => { if (!laag.hidden || bezig || sleept || /^(INPUT|TEXTAREA|SELECT)$/.test(document.activeElement?.tagName) && app.contains(document.activeElement) && document.activeElement.type !== 'range') return; try { d = await vraag('/api/alles'); if (plek === 'spelen' || spel) spel = await vraag('/api/spel').catch(() => null); if (!document.querySelector('.film[style*="none"]')) teken() } catch (e) { if (e.code === 401) inloggen() } }, 350) }
async function begin() {
  try { d = await vraag('/api/alles') } catch (e) {
    if (location.pathname === '/spel') { try { spel = await vraag('/api/spel') } catch { spel = null } d = null; gastscherm(); if (spel && !spel.geen) live(true); return }
    if (e.code === 401) return inloggen()
    app.replaceChildren(h('div.in', {}, h('h1', {}, 'Even geen verbinding'), h('p', {}, 'Ben je thuis op de wifi, of heb je internet?'), h('button.knop', { style: { background: '#ffc861', color: '#1c2340' }, onclick: begin }, 'Probeer opnieuw'))); return
  }
  if (location.pathname === '/spel') plek = 'spelen'
  const wil = new URLSearchParams(location.search).get('plek'); if (wil && ['vandaag', 'huis', 'films', 'eten', 'uitjes', 'spelen'].includes(wil)) { plek = wil; history.replaceState(null, '', '/') }
  if (plek === 'spelen') spel = await vraag('/api/spel').catch(() => null)
  teken(); live(); if (plek === 'eten') opEten()
}
// Omlaag trekken om te verversen. Safari kan dat zelf al, de app op het beginscherm en HomeHub niet.
if (navigator.standalone || matchMedia('(display-mode: standalone)').matches || !/Safari\//.test(navigator.userAgent) || new URLSearchParams(location.search).has('trek')) {
  const wiel = h('div.trek', { 'aria-hidden': 'true' }, h('i')); document.body.append(wiel)
  let y0 = null, x0 = 0, ver = 0, laadt = false
  const zet = (n, los) => { wiel.style.transition = los ? 'transform .25s, opacity .25s' : 'none'; wiel.style.transform = `translate(-50%, ${n}px)`; wiel.style.opacity = Math.min(n / 50, 1); wiel.firstChild.style.transform = laadt ? '' : `rotate(${n * 3}deg)` }
  addEventListener('touchstart', e => { y0 = !laadt && scrollY <= 0 && laag.hidden && e.touches.length === 1 && e.target.type !== 'range' ? e.touches[0].clientY : null; x0 = e.touches[0].clientX; ver = 0 }, { passive: true })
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
