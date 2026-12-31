// node toets.mjs: controleert de regels zonder iets te versturen.
import fs from 'node:fs'; import os from 'node:os'; import path from 'node:path'; import assert from 'node:assert/strict'
const map = fs.mkdtempSync(path.join(os.tmpdir(), 'samen-'))
fs.writeFileSync(path.join(map, 'instellingen.json'), JSON.stringify({ titel: 'Test x Test', kort: 'Test', namen: { m: 'Mo', a: 'An' }, geheim: 'g', appsleutel: 'app', meldpunt: 'x', thuisnet: '192.168.2.', jellyfin: { adres: 'http://127.0.0.1:9', sleutel: 'x' }, seerr: { adres: 'http://127.0.0.1:9', sleutel: 'x' } }))
process.env.DATA = map; process.env.TEST = '1'
const s = await import('./server.mjs'), { toets } = s
const op = t => { globalThis.klok = Date.parse(t) }
const bij = k => toets.klusjes().find(x => x.id === k)
// Woensdag 30 december 2026
op('2026-12-30T12:00:00+01:00'); toets.zet({})
assert.equal(bij('kattenbak').op, '2027-01-02'); assert.equal(bij('fontein').op, '2027-01-02')
op('2027-01-02T19:05:00+01:00'); assert.ok(bij('kattenbak').nu)
await s.tik(); await s.tik(); assert.deepEqual(globalThis.verstuurd.map(v => v.klus).sort(), ['dweilen', 'fontein', 'kattenbak'])
s.bericht('klaar kattenbak'); s.bericht('klaar kattenbak'); assert.equal(toets.stand().gedaan.length, 1); assert.equal(bij('kattenbak').op, '2027-01-05')
// Zondag: fontein gisteren niet gedaan blijft staan
op('2027-01-03T12:00:00+01:00'); assert.ok(bij('fontein').nu); s.bericht('klaar fontein'); assert.equal(bij('fontein').op, '2027-01-09')
// Dinsdag vergeten: op donderdag nog steeds aan de beurt
op('2027-01-07T12:00:00+01:00'); assert.equal(bij('kattenbak').op, '2027-01-05'); assert.equal(bij('kattenbak').telaat, 2)
s.bericht('morgen kattenbak'); assert.equal(bij('kattenbak').nu, false); op('2027-01-08T12:00:00+01:00'); assert.ok(bij('kattenbak').nu)
// Dweilen op een vrije dag
toets.stand().gedaan.push({ id: 'x', klus: 'dweilen', naam: 'Dweilen', wie: 'a', op: Date.parse('2027-01-04T12:00:00+01:00'), punten: 4 }); toets.stand().vrij = ['2027-01-13', '2027-01-20']; assert.equal(bij('dweilen').op, '2027-01-13')
toets.stand().vrij = []; assert.equal(bij('dweilen').op, '2027-01-16')
// 's Nachts nooit een melding
globalThis.verstuurd = []; op('2027-01-09T23:30:00+01:00'); await s.tik(); op('2027-01-10T03:00:00+01:00'); await s.tik(); assert.equal(globalThis.verstuurd.length, 0)
// Verslag
s.bericht('daad de lampen gedimd'); s.bericht('daad de lampen gedimd'); const v = s.verslag('2027-01-10'); assert.match(v, /2 dingen: de lampen gedimd \(2 keer\)/); assert.equal(s.verslag('2027-02-01'), null)
// Filmlicht
const film = (pauze, ip = '192.168.2.20', soort = 'Movie') => [{ RemoteEndPoint: ip, NowPlayingItem: { Type: soort }, PlayState: { IsPaused: pauze } }]
assert.equal(s.filmlicht(film(false, '100.80.1.2'), 0), null); assert.equal(s.filmlicht(film(false, '192.168.2.9', 'Audio'), 0), null)
{ const x = (id, ip = '172.17.0.1') => ({ Id: 's', RemoteEndPoint: ip, NowPlayingItem: { Id: id, Type: 'Movie' } }), a = (thuis, op) => () => JSON.stringify({ thuis, op })
  assert.equal(s.viaTunnel(x('1'), 1e6, a(false, 1000)), false); assert.equal(s.viaTunnel(x('1'), 1e6, a(true, 900)), false); assert.equal(s.viaTunnel(x('1'), 1e6, a(true, 995)), true)
  assert.equal(s.viaTunnel(x('1'), 9e6, a(false, 9000)), true); assert.equal(s.viaTunnel(x('2'), 9e6, a(false, 9000)), false); assert.equal(s.viaTunnel(x('3', '100.1.1.1'), 1e6, a(true, 1000)), false) }
assert.equal(s.filmlicht(film(false), 1e3).wat, 'dim'); assert.equal(s.filmlicht(film(false), 5e3), null)
assert.equal(s.filmlicht(film(true), 6e3), null); assert.equal(s.filmlicht(film(true), 9.5e3).wat, 'terug'); assert.equal(s.filmlicht(film(false), 12e3).wat, 'dim')
assert.equal(s.filmlicht([], 20e3), null); assert.equal(s.filmlicht(film(false, '192.168.2.20', 'Episode'), 40e3), null); assert.equal(s.filmlicht([], 60e3), null); assert.equal(s.filmlicht([], 91e3).wat, 'terug')
// Verras
toets.stand().uitjes = [{ id: 'u', naam: 'Pannenkoeken', binnen: true }]; const r = s.verras('2027-01-10', { '2027-01-16': { max: 3, regen: 90 } }, toets.stand(), () => 0.1); assert.equal(r.titel, 'Pannenkoeken'); assert.equal(r.op, '2027-01-10')
// Aanmelden en rechten
await new Promise(k => s.server.listen(0, '127.0.0.1', k)); const basis = `http://127.0.0.1:${s.server.address().port}`
const doe = (pad, body, h = {}) => fetch(basis + pad, { method: body ? 'POST' : 'GET', headers: { 'Content-Type': 'application/json', ...h }, body: body && JSON.stringify(body), redirect: 'manual' })
const app = { Authorization: 'Bearer app' }
assert.equal((await doe('/api/alles')).status, 401); assert.equal((await doe('/api/alles', null, { Authorization: 'Bearer nee' })).status, 401); assert.equal((await doe('/api/alles', null, app)).status, 200)
assert.equal((await doe('/api/inloggen', { pin: '1234' })).status, 401); assert.equal((await doe('/api/doe', { actie: 'pin', pin: '25802580' }, app)).status, 200)
const in_ = await doe('/api/inloggen', { pin: '25802580' }); assert.equal(in_.status, 200); const anne = { Cookie: in_.headers.get('set-cookie').split(';')[0] }
const beeld = await (await doe('/api/alles', null, anne)).json(); assert.equal(beeld.wie, 'a'); assert.equal(beeld.pin, undefined)
assert.equal((await doe('/api/doe', { actie: 'pin', pin: '00000000' }, anne)).status, 400); assert.equal((await doe('/api/doe', { actie: 'constructor' }, anne)).status, 404)
assert.equal((await doe('/api/doe', { actie: 'klaar', klus: 'dweilen' }, { ...anne, Origin: 'http://kwaad.nl' })).status, 403)
// Huis en labels
{ s.bericht('huis ' + JSON.stringify({ woonkamer: { aan: false, fel: 0 }, plafond: { aan: true, er: true, fel: 70 }, keuken: {}, haken: false, tv: {}, apple: { titel: 'Film' }, muziek: { speelt: true, titel: 'Lied', artiest: 'X', op: 'JBL', volume: 30 }, vreemd: 1 }))
  let a = await (await doe('/api/alles', null, anne)).json(); assert.equal(a.huis.plafond.fel, 70); assert.equal(a.huis.vreemd, undefined); globalThis.verstuurd = []
  for (const [b, code] of [[{ knop: 'haken', waarde: true }, 200], [{ knop: 'woonkamer_fel', waarde: 400 }, 200], [{ knop: 'muziek_speel' }, 200], [{ knop: 'deur', waarde: true }, 400], [{ knop: 'tv', waarde: 'aan; rm' }, 400], [{ knop: '__proto__', waarde: true }, 400]]) assert.equal((await doe('/api/doe', { actie: 'bedien', ...b }, anne)).status, code)
  assert.deepEqual(globalThis.verstuurd.map(v => v.knop + v.waarde), ['hakenaan', 'woonkamer_fel100', 'muziek_speel']); a = await (await doe('/api/alles', null, anne)).json(); assert.equal(a.huis.haken, true); assert.equal(a.huis.muziek.speelt, false)
  s.bericht('huis {kapot'); assert.equal((await doe('/api/doe', { actie: 'bedien', knop: 'tv', waarde: true })).status, 401)
  const http = await import('node:http'); let kreeg = []; const nep = http.createServer((q, r) => { q.resume(); q.on('end', () => { kreeg.push(q.url); if (q.url === '/print') r.end('{"ok":true,"labels":2}'); else { r.setHeader('X-Labels', '2'); r.setHeader('Content-Type', 'image/png'); r.end('png') } }) }); await new Promise(k => nep.listen(0, '127.0.0.1', k)); toets.inst.labelprinter = `http://127.0.0.1:${nep.address().port}`
  const pdf = (pad, inhoud, h) => fetch(basis + pad, { method: 'POST', headers: { 'Content-Type': 'application/pdf', ...h }, body: inhoud })
  assert.equal((await pdf('/api/label/print', '%PDF-1.7 x', {})).status, 401); assert.equal((await pdf('/api/label/print', 'geen', anne)).status, 400); const v = await pdf('/api/label/voorbeeld?label=2', '%PDF-1.7 x', anne); assert.equal(v.headers.get('x-labels'), '2'); assert.equal((await (await pdf('/api/label/print', '%PDF-1.7 x', anne)).json()).labels, 2); assert.deepEqual(kreeg, ['/preview?label=2', '/print']); nep.close()
  let vol = 0; for (let n = 0; n < 16; n++) vol = (await pdf('/api/label/print', '%PDF-', anne)).status; assert.equal(vol, 429) }
// Picnic en recepten
{ s.bericht('picnic ' + JSON.stringify({ er: true, n: 2, totaal: 4.5, items: ['Melk', '<b>Kaas</b>'] })); assert.equal((await (await doe('/api/alles', null, anne)).json()).picnic.n, 2); globalThis.verstuurd = []
  assert.equal((await doe('/api/doe', { actie: 'picnic', product: ' halfvolle melk {{ x }} ', aantal: 99 }, anne)).status, 200); assert.deepEqual(globalThis.verstuurd[0], { ...globalThis.verstuurd[0], knop: 'picnic_erbij', waarde: 'halfvolle melk x', aantal: 10 })
  assert.equal((await doe('/api/doe', { actie: 'picnic', product: ' 12 ' }, anne)).status, 400)
  const http = await import('node:http'), slug = 'lasagne', nep = http.createServer((q, r) => { let b = ''; q.on('data', c => b += c); q.on('end', () => { const ok = q.headers.authorization === 'Bearer goed'; r.statusCode = ok ? 200 : 401; if (!ok) return r.end('{}'); if (nep.vol && /recipes\/[^?/]+$/.test(q.url) && q.method === 'GET') return r.end(JSON.stringify(nep.vol)); if (q.method === 'PATCH') nep.laatste = JSON.parse(b); if (q.method === 'POST' && q.url === '/api/recipes') return r.end('"soep"'); if (q.url.includes('/users/self')) r.end('{}'); else if (q.url.includes('create/url')) { if (b.includes('niks')) r.statusCode = 400; r.end('"nieuw"') } else if (q.url.includes('/recipes?')) r.end(JSON.stringify({ items: [{ id: 'x', slug, name: 'Lasagne', orgURL: 'https://www.eten.nl/lasagne/' }] })); else r.end(JSON.stringify({ id: 'x', slug, name: 'Lasagne', orgURL: 'javascript:1', recipeIngredient: [{ note: '4 Tablespoons mayonnaise' }, { note: '250 gram verse spinazie, gewassen' }, { display: '2 uien' }], recipeInstructions: [{ text: 'Bak.' }] })) }) }); await new Promise(k => nep.listen(0, '127.0.0.1', k)); toets.inst.mealie = { adres: `http://127.0.0.1:${nep.address().port}` }
  assert.equal((await (await doe('/api/recepten', null, anne)).json()).gekoppeld, false); assert.equal((await doe('/api/koppel', { sleutel: 'goed' }, anne)).status, 404); assert.equal((await doe('/api/koppel', { sleutel: 'fout' }, app)).status, 400); assert.equal((await doe('/api/koppel', { sleutel: 'goed' }, app)).status, 200)
  assert.equal((await doe('/api/recepten', null)).status, 401); assert.equal((await (await doe('/api/recepten', null, anne)).json()).recepten[0].naam, 'Lasagne')
  const x = await (await doe('/api/recept?naam=lasagne', null, anne)).json(); assert.deepEqual(x.nodig.map(g => g.product), ['mayonnaise', 'spinazie', 'uien']); assert.equal(x.link, ''); assert.ok(!JSON.stringify(x).includes('goed'))
  for (const [l, c] of [['http://192.168.2.63/x', 400], ['http://localhost/x', 400], ['http://nas.local/x', 400], ['hoi', 400], ['kijk https://eten.nl/niks', 400], ['Lekker! https://eten.nl/taart', 200]]) assert.equal((await doe('/api/recept', { link: l }, anne)).status, c, l)
  { const b = { slug: 'lasagne', naam: 'Lasagne 2', personen: 6, nodig: ['2 uien', ' 3 tomaten '], stappen: ['Bak.', 'Eet.'] }; assert.equal((await (await doe('/api/recept/bewaar', b, anne)).json()).slug, 'lasagne'); const l = nep.laatste; assert.deepEqual(l.recipeIngredient, [{ display: '2 uien' }, { note: '3 tomaten', quantity: 0 }]); assert.deepEqual(l.recipeInstructions, [{ text: 'Bak.' }, { text: 'Eet.' }]); assert.equal(l.recipeServings, 6)
    assert.equal((await doe('/api/recept/bewaar', { ...b, naam: ' ' }, anne)).status, 400); assert.equal((await doe('/api/recept/bewaar', { ...b, slug: '../x' }, anne)).status, 404); assert.equal((await doe('/api/recept/bewaar', b)).status, 401)
    assert.equal((await doe('/api/recept/bewaar', { naam: 'Soep', nodig: ['1 ui'], link: 'https://www.ah.nl/x' }, anne)).status, 200); assert.equal(nep.laatste.orgURL, 'https://www.ah.nl/x'); assert.equal(nep.laatste.recipeIngredient[0].note, '1 ui')
    const foto = (d, h) => fetch(basis + '/api/recept/nieuwefoto?naam=lasagne', { method: 'POST', body: d, headers: h }); assert.equal((await foto(new Uint8Array([0xff, 0xd8, 1]), anne)).status, 200); assert.equal((await foto('gif', anne)).status, 400); assert.equal((await foto(new Uint8Array([0xff, 0xd8]), {})).status, 401) }
  assert.equal(s.isNederlands('Snijd de ui en bak hem met boter. Voeg de melk toe.'), true); assert.equal(s.isNederlands('Homemade Tartar Sauce 4 Tablespoons mayonnaise 1 dill pickle Mix everything together in a bowl'), false); assert.equal(s.isNederlands('Couper les oignons et les faire revenir dans le beurre'), false); assert.equal(s.isNederlands('Die Zwiebeln schneiden und mit Butter in der Pfanne braten'), false)
  { nep.vol = { id: 'eng', slug: 'sauce', name: 'Sauce', recipeIngredient: [{ note: '4 tablespoons mayonnaise', title: 'Base' }], recipeInstructions: [{ id: 'q', text: 'Mix it well.' }] }; globalThis.verstuurd = []; const wacht = doe('/api/recept', { link: 'https://eten.nl/sauce' }, anne); for (let i = 0; i < 40 && !globalThis.verstuurd.length; i++) await new Promise(k => setTimeout(k, 5))
    const v = globalThis.verstuurd[0]; assert.deepEqual(v.teksten, ['Sauce', '4 tablespoons mayonnaise', 'Base', 'Mix it well.']); const code = 'b' + Buffer.from(JSON.stringify(['Saus', '4 el mayonaise', 'Basis', 'Roer goed – klaar.'])).toString('base64'); s.bericht(`vertaald ${v.nummer} 2 2 ${code.slice(20)}`); s.bericht(`vertaald ${v.nummer} 1 2 ${code.slice(0, 20)}`); assert.equal((await wacht).status, 200)
    assert.equal(nep.laatste.name, 'Saus'); assert.deepEqual(nep.laatste.recipeIngredient, [{ title: 'Basis', note: '4 el mayonaise', quantity: 0 }]); assert.deepEqual(nep.laatste.recipeInstructions, [{ id: 'q', text: 'Roer goed – klaar.', title: '' }]); assert.equal(toets.stand().vertaald.eng, 'ja'); delete nep.vol }
  assert.equal((await (await doe('/api/recept', { link: 'http://eten.nl/lasagne?x=1' }, anne)).json()).al, true); assert.equal((await doe('/api/recept?naam=../users', null, anne)).status, 404); nep.close() }
// Cijfer en geweest terugdraaien
{ const d = (b, h = anne) => doe('/api/doe', b, h); await d({ actie: 'uitje', naam: 'Terug', soort: 'Uitje' }); const u = () => toets.stand().uitjes.find(x => x.naam === 'Terug'), id = u().id
  await d({ actie: 'cijfer', id, cijfer: 8 }); await d({ actie: 'cijfer', id, cijfer: 7 }, app); assert.ok(u().geweest); await d({ actie: 'cijfer', id, cijfer: null }); assert.ok(u().geweest); assert.deepEqual(Object.values(u().cijfers), [7]); await d({ actie: 'cijfer', id, cijfer: null }, app); assert.equal(u().geweest, null)
  await d({ actie: 'cijfer', id, cijfer: 9 }); await d({ actie: 'nietgeweest', id }); assert.equal(u().geweest, null); assert.deepEqual(u().cijfers, {}); await d({ actie: 'uitjeweg', id }) }
// Eigen emoji bij uitjes
{ for (const [e, uit] of [['🍣🍣', '🍣'], ['🇯🇵', '🇯🇵'], ['👩‍🍳', '👩‍🍳'], ['<b>', ''], ['7', '']]) { assert.equal((await doe('/api/doe', { actie: 'uitje', naam: 'Emojitest', soort: 'Eten', emoji: e }, anne)).status, 200); const u = toets.stand().uitjes[0]; assert.equal(u.emoji, uit); await doe('/api/doe', { actie: 'uitjeweg', id: u.id }, anne) } }
// Zaken kloppen, geluid en lijstje
{ const { zaken } = await import('./moordspel.mjs'), fsx = await import('node:fs'); assert.ok(zaken.length >= 8); assert.equal(new Set(zaken.map(z => z.id)).size, zaken.length)
  const er = n => fsx.existsSync(new URL(`./geluid/${n}.mp3`, import.meta.url)) && fsx.existsSync(new URL(`./geluid/${n.split('-')[0]}.mp3`, import.meta.url))
  for (const n of ['verhoor-klop', 'verhoor-telefoon', 'klok-hart', 'feest-trom', 'spook-donder']) assert.ok(er(n), n)
  for (const z of zaken) { assert.ok(z.verdachten.some(v => v.id === z.dader), z.id); assert.equal(z.verdachten.length, 5); assert.equal(z.rondes.length, 3); assert.equal(z.muziek.length, 5); for (const n of z.muziek) assert.ok(er(n), n); assert.equal(z.bij.length, 3); assert.ok(z.voorstel && z.wending); for (const v of z.verdachten) { assert.equal(z.verhoor[v.id]?.length, 2, z.id + v.id); assert.ok(z.voorstel.includes(v.naam.split(' ').at(-1)), z.id + v.naam) } for (const r of z.rondes) assert.ok(r.hints.length >= 5) }
  const g = await fetch(basis + '/geluid/spook.mp3', { headers: { Range: 'bytes=640000-640200' } }); assert.equal(g.status, 206); const b = Buffer.from(await g.arrayBuffer()), f = fsx.readFileSync(new URL('./geluid/spook.mp3', import.meta.url)); assert.ok(b.equals(Buffer.concat([f.subarray(640000), f.subarray(0, 121)]))); assert.equal((await fetch(basis + '/geluid/niks.mp3')).status, 404); { const q = await fetch(basis + '/geluid/spook-donder.mp3', { headers: { Range: 'bytes=100000-100179' } }), k = fsx.readFileSync(new URL('./geluid/spook-donder.mp3', import.meta.url)); assert.equal(k.length, 100080); assert.ok(Buffer.from(await q.arrayBuffer()).equals(Buffer.concat([k.subarray(100000), f.subarray(0, 100)]))) }
  assert.equal((await doe('/api/doe', { actie: 'taak', tekst: 'Lamp ophangen' }, anne)).status, 200); let l = (await (await doe('/api/alles', null, anne)).json()).taken; assert.equal(l[0].tekst, 'Lamp ophangen'); await doe('/api/doe', { actie: 'taak', id: l[0].id, tekst: 'Lamp', voor: 'm', op: '2027-01-02' }, anne); await doe('/api/doe', { actie: 'taakaf', id: l[0].id }, anne); l = toets.stand().taken; assert.equal(l.length, 1); assert.equal(l[0].voor, 'm'); assert.ok(l[0].af); await doe('/api/doe', { actie: 'taakweg', id: l[0].id }, anne); assert.equal(toets.stand().taken.length, 0); assert.equal((await doe('/api/doe', { actie: 'taak', tekst: ' ' }, anne)).status, 400) }
// Van buiten: alleen je partner, met strengere regels
{ await new Promise(k => s.buitenserver.listen(0, '127.0.0.1', k)); const b2 = `http://127.0.0.1:${s.buitenserver.address().port}`
  const b = (pad, body, h = {}) => fetch(b2 + pad, { method: body ? 'POST' : 'GET', redirect: 'manual', headers: { 'Content-Type': 'application/json', ...h }, body: body && JSON.stringify(body) })
  assert.equal((await b('/api/alles', null, app)).status, 401); for (const p of ['/api/dagboek', '/api/link', '/open?k=m.1.x', '/api/kopie']) assert.equal((await b(p, null, app)).status, 404)
  const tl = await (await doe('/api/link?rol=tablet', null, app)).json(), ts = new URL((await doe(tl.pad)).headers.get('location'), basis).searchParams.get('s'); assert.equal((await b('/api/alles?s=' + ts)).status, 401)
  const mk = await doe((await (await doe('/api/link', null, app)).json()).pad); assert.equal((await b('/api/alles', null, { Cookie: mk.headers.get('set-cookie').split(';')[0] })).status, 401)
  const i = await b('/api/inloggen', { pin: '25802580' }, { 'CF-Connecting-IP': '1.1.1.1' }); assert.equal(i.status, 200); assert.match(i.headers.get('set-cookie'), /Secure/); assert.equal((await b('/api/alles', null, { Cookie: i.headers.get('set-cookie').split(';')[0] })).status, 200)
  assert.equal((await b('/api/inloggen', { pin: '25802580' }, { Origin: 'https://kwaad.nl' })).status, 403)
  for (let n = 0; n < 6; n++) await b('/api/inloggen', { pin: '1' }, { 'CF-Connecting-IP': '2.2.2.2' }); assert.equal((await b('/api/inloggen', { pin: '25802580' }, { 'CF-Connecting-IP': '2.2.2.2' })).status, 429); assert.equal((await b('/api/inloggen', { pin: '25802580' }, { 'CF-Connecting-IP': '3.3.3.3' })).status, 200)
  for (let n = 0; n < 30; n++) await b('/api/inloggen', { pin: '1' }, { 'CF-Connecting-IP': '9.9.9.' + n }); assert.equal((await b('/api/inloggen', { pin: '25802580' }, { 'CF-Connecting-IP': '8.8.8.8' })).status, 429)
  const kort = await doe('/api/doe', { actie: 'pin', pin: '1234' }, app); assert.equal(kort.status, 400); assert.match((await kort.json()).fout, /8 cijfers/) }
// Tweede wachtwoord
{ const zin = 'poes slaapt op de wol', uit = async (b, h) => { const r = await doe('/api/extra', b, h); return [r.status, r.headers.get('set-cookie')] }, in_ = async b => (await doe('/api/inloggen', b)).status
  assert.equal((await (await doe('/api/ingang')).json()).extra, false); assert.equal((await doe('/api/extra', { nieuw: zin })).status, 401)
  assert.equal((await uit({ nieuw: 'te kort' }, app))[0], 400); assert.equal((await uit({ nieuw: '123456789012' }, app))[0], 400); assert.equal((await uit({ nieuw: zin, pin: '1' }, anne))[0], 400)
  const [st, koek] = await uit({ nieuw: zin, pin: '25802580' }, anne); assert.equal(st, 200); const oud = anne.Cookie; assert.equal((await doe('/api/alles', null, { Cookie: oud })).status, 401); anne.Cookie = koek.split(';')[0]; assert.equal((await (await doe('/api/alles', null, anne)).json()).extra, true)
  assert.equal((await (await doe('/api/ingang')).json()).extra, true); assert.equal(await in_({ pin: '25802580' }), 401); assert.equal(await in_({ pin: '25802580', extra: 'iets anders hier' }), 401); assert.equal(await in_({ pin: '25802580', extra: zin }), 200)
  const f = fs.readFileSync(path.join(map, 'instellingen.json'), 'utf8'); assert.ok(!f.includes('poes')); assert.equal((await uit({ nieuw: 'een heel andere zin', pin: '25802580', oud: 'fout' }, anne))[0], 400)
  const [s2, k2] = await uit({ weg: true, pin: '25802580', oud: zin }, anne); assert.equal(s2, 200); anne.Cookie = k2.split(';')[0]; assert.equal(await in_({ pin: '25802580' }), 200) }
// Galgje
{ const g = (b, h = anne) => doe('/api/doe', { actie: 'galg', ...b }, h), zie = async h => (await (await doe('/api/alles', null, h)).json()).galg
  assert.equal((await g({ wat: 'nieuw', woord: 'x1' })).status, 400); assert.equal((await g({ wat: 'nieuw', woord: 'Crème brûlée', hint: 'Toetje' })).status, 200)
  let z = await zie(app); assert.equal(z.woord, null); assert.equal(z.vakjes.join(''), ' '); assert.equal((await zie(anne)).woord, 'crème brûlée'); assert.equal((await g({ wat: 'letter', letter: 'e' })).status, 400)
  await g({ wat: 'letter', letter: 'e' }, app); await g({ wat: 'letter', letter: 'z' }, app); z = await zie(app); assert.equal(z.vakjes.join(''), 'èe ée'); assert.equal(z.fout, 1); assert.equal((await g({ wat: 'nieuw' }, app)).status, 400)
  await g({ wat: 'woord', woord: 'appeltaart' }, app); assert.equal((await zie(app)).fout, 2); await g({ wat: 'woord', woord: 'creme brulee' }, app); z = await zie(app); assert.equal(z.uit, 'gewonnen'); assert.equal(z.woord, 'crème brûlée'); assert.equal(z.stand.m, 1)
  await g({ wat: 'nieuw', woord: 'aa a a' }); await g({ wat: 'nieuw', woord: 'aap', toch: true }); for (const l of 'bcdefghij') await g({ wat: 'letter', letter: l }, app); z = await zie(app); assert.equal(z.uit, 'verloren'); assert.equal(z.woord, 'aap'); assert.equal(z.stand.a, 1)
  await g({ wat: 'nieuw' }); assert.ok((await zie(app)).vakjes.length > 3); assert.equal((await zie(app)).woord, null); const { woorden, goedWoord } = await import('./galgje.mjs'); for (const l of Object.values(woorden)) for (const w of l) assert.equal(goedWoord(w), w) }
// Koelkastfoto
{ const foto = Buffer.from([0xff, 0xd8, 0xff, 0xe0, 1, 2, 3]), post = (b, h = anne) => fetch(basis + '/api/koelkast', { method: 'POST', headers: { ...h, 'Content-Type': 'image/jpeg' }, body: b }); globalThis.verstuurd = []
  assert.equal((await post(Buffer.from('<svg>'))).status, 400); assert.equal((await post(foto, {})).status, 401); assert.equal((await fetch(basis + '/koelkast/x.jpg')).status, 404)
  const p = post(foto); let v; for (let i = 0; i < 50 && !v; i++) { await new Promise(k => setTimeout(k, 4)); v = globalThis.verstuurd.find(x => x.soort === 'koelkast') } assert.ok(v)
  const kijk = await fetch(basis + `/koelkast/${v.foto}.jpg`); assert.equal(kijk.status, 200); assert.equal((await kijk.arrayBuffer()).byteLength, 7)
  s.bericht(`vertaald ${v.nummer} 1 1 b${Buffer.from('```json\n{"zie":["ei","kaas"],"gerechten":[{"naam":"Omelet","waarom":"Snel","mist":["bieslook"],"stappen":["Bak"]}]}\n```').toString('base64')}`)
  assert.equal((await p).status, 200); const k = (await (await doe('/api/alles', null, app)).json()).koelkast; assert.equal(k.gerechten[0].naam, 'Omelet'); assert.deepEqual(k.zie, ['ei', 'kaas']); assert.equal(k.van, 'a'); assert.equal((await fetch(basis + `/koelkast/${v.foto}.jpg`)).status, 404); assert.equal((await post(foto)).status, 503) }
// Voordeur met Face ID: een nagemaakte telefoon met een echte sleutel
{ const c = await import('node:crypto'), sha = x => c.createHash('sha256').update(x).digest(), host = 'huis.test', b2 = s.buitenserver.address().port, http = await import('node:http')
  const b = (pad, body, h = anne, ho = host) => new Promise((ja, nee) => { const r = http.request({ port: b2, host: '127.0.0.1', path: pad, method: body ? 'POST' : 'GET', headers: { Host: ho, 'Content-Type': 'application/json', ...h } }, a => { let t = ''; a.on('data', x => { t += x }); a.on('end', () => ja({ status: a.statusCode, j: (() => { try { return JSON.parse(t) } catch { return t } })() })) }); r.on('error', nee); r.end(body && JSON.stringify(body)) })
  const paar = c.generateKeyPairSync('ec', { namedCurve: 'P-256' }), cid = c.randomBytes(20), idd = cid.toString('base64url'), u = x => Buffer.from(x).toString('base64url')
  const client = (type, challenge, o = `https://${host}`) => u(JSON.stringify({ type, challenge, origin: o, crossOrigin: false })), geg = (vlag, h = host, extra = Buffer.alloc(0)) => Buffer.concat([sha(h), Buffer.from([vlag, 0, 0, 0, 0]), extra]), vr = async () => (await b('/api/deur/vraag', {})).j.vraag
  const reg = async (vlag = 0x45) => { const v = await vr(); return b('/api/deur/telefoon', { vraag: v, id: idd, client: client('webauthn.create', v), gegevens: u(geg(vlag, host, Buffer.concat([Buffer.alloc(16), Buffer.from([0, 20]), cid]))), sleutel: u(paar.publicKey.export({ format: 'der', type: 'spki' })) }) }
  const teken = (v, { vlag = 5, o, sleutel = paar.privateKey } = {}) => { const cl = client('webauthn.get', v, o), g = geg(vlag); return { vraag: v, id: idd, client: cl, gegevens: u(g), hand: u(c.sign('sha256', Buffer.concat([g, sha(Buffer.from(cl, 'base64url'))]), sleutel)) } }
  const deuren = () => globalThis.verstuurd.filter(x => x.soort === 'deur' && x.wat === 'open'); globalThis.verstuurd = []
  assert.equal((await b('/api/deur/vraag', {}, {})).status, 401); assert.equal((await doe('/api/deur/vraag', {}, app)).status, 400); assert.equal((await reg(0x41)).status, 400); assert.equal((await reg()).status, 200)
  assert.equal((await b('/api/deur/open', teken(await vr()))).status, 403); const nr = toets.stand().deur.telefoons[0].nr
  assert.equal((await doe('/api/doe', { actie: 'deurtelefoon', nr, goed: true }, anne)).status, 400); assert.equal((await doe('/api/doe', { actie: 'deurtelefoon', nr, goed: true }, app)).status, 200)
  for (const x of [{ vlag: 1 }, { o: 'https://kwaad.nl' }, { sleutel: c.generateKeyPairSync('ec', { namedCurve: 'P-256' }).privateKey }]) assert.equal((await b('/api/deur/open', teken(await vr(), x))).status, 403)
  assert.equal(deuren().length, 0)
  const wacht = () => new Promise(k => { const i = setInterval(() => { const x = deuren().at(-1); if (x) { clearInterval(i); s.bericht(`deur open ${x.nummer} ok`); k() } }, 3) }), v = await vr(), goed = teken(v), p1 = b('/api/deur/open', goed); await wacht(); assert.equal((await p1).status, 200); assert.equal(deuren().length, 1)
  assert.equal((await b('/api/deur/open', teken(u(c.randomBytes(32))))).status, 403); assert.equal((await b('/api/deur/open', goed)).status, 403); assert.equal(deuren().length, 1); assert.equal((await (await doe('/api/alles', null, anne)).json()).deur.geopend.length, 1)
  await doe('/api/doe', { actie: 'deurtelefoon', nr, weg: true }, app); assert.equal((await b('/api/deur/open', teken(await vr()))).status, 403); assert.equal(deuren().length, 1); assert.equal((await b('/api/deur/beeld', null, {})).status, 401); assert.equal((await b('/api/deur/beeld')).status, 503)
  s.bericht('deur kijk {"sleutel":"' + 'a'.repeat(64) + '","gebeld":"2027-01-10T10:00:00+00:00","open":"2027-01-10T10:00:01+00:00"}'); assert.equal((await (await doe('/api/alles', null, anne)).json()).deur.gebeld, null) }
for (let i = 0; i < 6; i++) await doe('/api/inloggen', { pin: '9999' }); assert.equal((await doe('/api/inloggen', { pin: '25802580' })).status, 429)
assert.equal((await doe('/api/doe', { actie: 'uitje', naam: 'X', link: 'javascript:alert(1)' }, anne)).status, 200); assert.equal(toets.stand().uitjes[0].link, '')
await doe('/api/doe', { actie: 'stappen', aantal: '12.345' }, anne); assert.equal(toets.stand().stappen.a['2027-01-10'], 12345); assert.equal((await (await doe('/api/alles', null, app)).json()).wedstrijd.deze.a.punten >= 6, true)
const kort = await (await doe('/api/link', null, app)).json(); const o = await doe(kort.pad); assert.equal(o.status, 302); assert.equal((await doe(kort.pad.replace('m.', 'tablet.'))).status, 403)
assert.equal((await doe('/api/link', null, anne)).status, 404)
// Voorraad en reisdagboek
await doe('/api/doe', { actie: 'voorraadbij', naam: 'Melk', code: '8712345678906', houdbaar: '2027-01-11' }, app); await doe('/api/doe', { actie: 'voorraadbij', naam: 'Melk', houdbaar: '2027-01-11', aantal: 2 }, app)
assert.equal(toets.stand().voorraad.length, 1); assert.equal(toets.stand().voorraad[0].aantal, 3); assert.equal((await (await doe('/api/product?code=8712345678906', null, app)).json()).naam, 'Melk')
op('2027-01-10T16:30:00+01:00'); globalThis.verstuurd = []; await s.tik(); assert.ok(globalThis.verstuurd.some(v => v.titel === 'Dit moet op'))
await doe('/api/doe', { actie: 'voorraadaf', id: toets.stand().voorraad[0].id, alles: true }, app); assert.equal(toets.stand().voorraad.length, 0)
assert.equal((await doe('/api/dagboek', { punten: [{ op: Date.parse('2027-01-09T10:00:00Z'), lat: 52.1, lon: 5.1, naam: 'Park' }, { op: 5, lat: 1, lon: 1 }] }, app)).status, 200)
assert.equal((await (await doe('/api/dagboek', null, app)).json()).punten.length, 1); assert.equal((await doe('/api/dagboek', null, anne)).status, 404); assert.equal((await doe('/api/dagboek', null, { Cookie: o.headers.get('set-cookie').split(';')[0] })).status, 404)
await doe('/api/dagboek', { wis: 'alles' }, app); assert.equal((await (await doe('/api/dagboek', null, app)).json()).aantal, 0)
assert.equal((await doe('/api/doe', { actie: 'koken', naam: 'Rijst', stappen: ['Kook', 'Eet'], nodig: ['rijst'] }, app)).status, 200); await doe('/api/doe', { actie: 'kookstap', stap: 9 }, app); assert.equal(toets.stand().koken.stap, 1); await doe('/api/doe', { actie: 'kookklaar' }, app); assert.equal(toets.stand().koken, null)
assert.notEqual((await doe('/api/doe', { actie: 'steam', wens: [{ id: 1 }] }, anne)).status, 200)
assert.equal((await fetch(basis + '/api/kopie?id=1798640000', { method: 'POST', body: 'abc', headers: app })).status, 200)
{ const l = await (await doe('/api/link?rol=tablet', null, app)).json(), r = await doe(l.pad), naar = r.headers.get('location'), sl = new URL(naar, basis).searchParams.get('s')
  assert.equal((await (await doe('/api/alles?s=' + sl)).json()).wie, 'tablet'); assert.equal((await doe('/api/alles?s=' + sl.replace('tablet.', 'm.'))).status, 401); assert.equal((await doe('/api/dagboek?s=' + sl)).status, 404) }
// Moordspel met een gast
await doe('/api/doe', { actie: 'spel', wat: 'nieuw', zaak: 'vuurtoren' }, app); const code = toets.stand().spel.code
assert.equal((await doe('/api/spel/meedoen', { code: '0', naam: 'Gast' })).status, 404)
const gast = await doe('/api/spel/meedoen', { code, naam: 'Gast' }); assert.equal(gast.status, 200); const gk = { Cookie: gast.headers.get('set-cookie').split(';')[0] }
const anneMee = await doe('/api/spel/meedoen', { naam: 'An' }, anne), ak = { Cookie: `${anne.Cookie}; ${anneMee.headers.get('set-cookie').split(';')[0]}` }; globalThis.verstuurd = []
const kijk = async h => (await doe('/api/spel', null, h)).json(), verder = async (wat = 'verder', x = {}) => { await doe('/api/doe', { actie: 'spel', wat, ...x }, app); await new Promise(k => setTimeout(k, 5)); return kijk(gk) }, tikt = (wat, b, h = gk) => doe('/api/spel/' + wat, b, h).then(r => r.status)
let sp = await verder('start'); assert.equal(sp.fase, 'proloog'); assert.ok(sp.ik.opdracht); assert.equal(sp.oplossing, null); assert.equal((await doe('/api/alles', null, gk)).status, 401)
{ const v = globalThis.verstuurd; assert.equal(v[0].effect, 'start'); assert.match(v[0].muziek, /storm-donder\.mp3$/); assert.match(v[1].tekst, /speurders van vanavond zijn Gast en An/); assert.ok(v.some(x => x.tekst.includes('Eiland Schorrel'))); assert.ok(v.some(x => x.tekst.includes('De verdachten zijn'))); assert.ok(v.every(x => x.tekst.length <= 700)) }
sp = await verder(); assert.equal(sp.fase, 'ronde'); assert.ok(sp.ik.nieuw.length >= 2); assert.ok(sp.bij); assert.equal(await tikt('stem', { wie: 'rutger' }), 400)
assert.equal(new Set(toets.stand().spel.spelers.flatMap(p => p.kaarten.map(k => k.tekst))).size, 6)
sp = await verder('verder', { stap: 0 }); assert.equal(sp.fase, 'ronde'); sp = await verder('verder', { stap: 1 }); assert.equal(sp.fase, 'verhoor'); assert.equal(await tikt('hoor', { wie: 'rutger' }), 200); assert.equal(await tikt('hoor', { wie: 'rutger' }), 400); assert.equal(await tikt('hoor', { wie: 'x' }), 400); assert.equal(await tikt('hoor', { wie: 'pim' }), 200); assert.equal(await tikt('hoor', { wie: 'mina' }), 400); assert.match((await kijk(gk)).ik.gehoord[0].tekst, /soep/); assert.equal((await kijk(ak)).ik.gehoord.length, 0)
await verder(); sp = await verder(); assert.equal(sp.fase, 'wending'); assert.equal(await tikt('vermoeden', { wie: 'rutger' }), 200); await verder(); await verder(); sp = await verder(); assert.equal(sp.fase, 'stemmen'); assert.equal((await verder()).fase, 'stemmen')
assert.equal(await tikt('stem', { wie: 'rutger' }), 200); await tikt('stem', { wie: 'mina' }, ak); await tikt('opdracht', { gelukt: true }); globalThis.verstuurd = []; sp = await verder('onthul'); assert.deepEqual(sp.oplossing.goed, ['Gast']); assert.equal(sp.oplossing.scores[0].punten, 5)
{ const x = globalThis.verstuurd.map(v => v.tekst).join(' '); assert.match(x, /De dader is\.\.\. Rutger Staal!.*Goed geraden door Gast.*An dacht aan Mina Kolk.*Gast: 5 punten.*beste speurder van vanavond is Gast/s); assert.equal(globalThis.verstuurd.at(-1).effect, 'einde') }
await verder('stop'); assert.equal((await kijk(anne)).ranglijst[0].naam, 'Gast')
assert.ok(fs.existsSync(path.join(map, 'stand.json')))
console.log('Samen: alles goed'); s.server.close(); process.exit(0)
