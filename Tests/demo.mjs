// Nagebootste Unraid-server voor de schermtest. Logt acties naar demo.log.
import http from 'node:http';
import { appendFileSync } from 'node:fs';
const port = Number(process.argv[2] ?? 18080), log = l => appendFileSync('demo.log', l + '\n');
const label = p => p ? { 'net.unraid.docker.webui': `http://[IP]:[PORT:${p}]` } : {};
const names = [['sonarr', 8989], ['seerr', 5055], ['scrutiny', 8080, 8082], ['Redis', 0, 6379], ['radarr', 7878], ['qbittorrent', 8080, null, 'container:id-gluetun'], ['prowlarr', 9696], ['jellyfin', 8096], ['homepage', 3000, 3001], ['gluetun', 0, 8080], ['bazarr', 6767], ['wa-qr', 0], ['paperless-ngx', 8000], ['Paperless-AI', 3000], ['flaresolverr', 8191], ['turing-monitor', 0], ['labelprint', 0, 9180], ['ntfy', 0, 8099], ['calibre-web-automated', 8083], ['bindery', 8787], ['wa-notify', 0], ['Unraid-MCP', 0, 6970]];
const containers = names.map(([n, ui, pub = ui, mode = 'bridge'], i) => ({ id: `srv:id-${n}`, names: ['/' + n], image: `ghcr.io/linuxserver/${n}:latest`, state: n === 'wa-qr' ? 'EXITED' : 'RUNNING', status: n === 'wa-qr' ? 'Exited (137) 2 hours ago' : 'Up 39 hours', autoStart: n !== 'wa-qr', autoStartOrder: i, autoStartWait: null, labels: label(ui), hostConfig: { networkMode: mode }, ports: pub ? [{ ip: '0.0.0.0', privatePort: ui || pub, publicPort: pub, type: 'TCP' }] : [] }));
const disk = (id, name, size, used, o = {}) => ({ id, name, device: 'sda', size, status: 'DISK_OK', temp: 40, numErrors: 0, fsSize: String(size), fsFree: size - used, fsUsed: used, ...o });
const sensor = (id, value) => ({ id, name: id, type: 'CUSTOM', current: { value, unit: 'CELSIUS', status: 'NORMAL' } });
const answers = {
  System: () => ({ info: { os: { distro: 'Unraid OS', release: '7.4', kernel: '6.18', hostname: 'test', uptime: new Date(Date.now() - 5.9 * 864e5).toISOString() }, cpu: { brand: 'AMD', cores: 4, threads: 4 }, versions: { core: { unraid: '7.4.1', api: '4.37.12' } } } }),
  Metrics: () => ({ metrics: { cpu: { percentTotal: 20 + Math.random() * 30, cpus: [] }, memory: { total: 15655000000, used: 9000000000, available: '6600000000', percentTotal: 57.8 }, network: [{ name: 'br0', operstate: 'up', rxSec: 2332000, txSec: 446000 }] } }),
  Temperature: () => ({ metrics: { temperature: { sensors: [sensor('fam15h_power:power1', 10), sensor('k10temp-pci-00c3', 49.6)] } } }),
  Containers: () => ({ docker: { containers } }),
  ContainerExtras: () => ({ docker: { containers: containers.map(c => ({ id: c.id, iconUrl: { flaresolverr: 'https://raw.githubusercontent.com/FlareSolverr/FlareSolverr/master/resources/flaresolverr_logo.svg', qbittorrent: 'https://raw.githubusercontent.com/linuxserver/docker-templates/master/linuxserver.io/img/qbittorrent-logo.png', 'paperless-ngx': 'https://raw.githubusercontent.com/selfhosters/unRAID-CA-templates/master/templates/img/paperless.png', 'Paperless-AI': 'https://raw.githubusercontent.com/nwithan8/unraid_templates/master/images/paperless-ai-icon.png' }[c.names[0].slice(1)] ?? null, webUiUrl: null, shell: 'sh' })) } }),
  ContainerUpdates: () => ({ docker: { containerUpdateStatuses: names.map(([name]) => ({ name, updateStatus: ['sonarr', 'gluetun'].includes(name) ? 'UPDATE_AVAILABLE' : 'UP_TO_DATE' })) } }),
  ContainerLogs: () => ({ docker: { logs: { lines: Array.from({ length: 80 }, (_, i) => ({ timestamp: '', message: `\u001b[32m[Info]\u001b[0m RssSyncService: regel ${i + 1}, 100 releases verwerkt` })) } } }),
  ContainerDetails: v => ({ docker: { container: { id: 'x', command: '/init', created: 1, mounts: /calibre/.test(v?.id) ? [{ Source: '/mnt/user/media/books/ingest', Destination: '/cwa-book-ingest' }] : /bindery/.test(v?.id) ? [{ Source: '/mnt/user/media', Destination: '/data' }] : [{ Source: '/mnt/user/appdata/gluetun', Destination: '/gluetun' }] } } }),
  VMs: () => ({ vms: { domains: [{ id: 'srv:vm', name: 'Home Assistant', state: 'RUNNING' }] } }),
  ArrayStatus: () => ({ array: { state: 'STARTED', capacity: { kilobytes: { free: '796120000', used: '156220000', total: '952340000' } }, parityCheckStatus: { status: 'NEVER_RUN', progress: null, speed: null, errors: null, running: false, paused: false }, boot: disk('b', 'flash', 31000000, 1200000, { temp: null }), parities: [], disks: [disk('d', 'disk1', 937000000, 156220000)], caches: [disk('c', 'cache', 976000000, 810000000)] } }),
  Shares: () => ({ shares: ['appdata', 'data', 'domains', 'isos'].map(n => ({ id: n, name: n, comment: '', free: 796120000, used: 0 })) }),
  NotificationCount: () => ({ notifications: { overview: { unread: { info: 1, warning: 1, alert: 0, total: 2 } } } }),
  Notifications: () => ({ notifications: { list: [{ id: '1', title: 'Docker', subject: 'Update beschikbaar voor sonarr', description: 'Er staat een nieuwe versie klaar.', importance: 'INFO', timestamp: null, formattedTimestamp: '28-12-2026 09:12' }, { id: '2', title: 'Schijf', subject: 'cache is 83% vol', description: 'Pool nadert de limiet.', importance: 'WARNING', timestamp: null, formattedTimestamp: '27-12-2026 22:40' }] } }),
  LogFile: () => ({ logFile: { totalLines: 1, content: new Date(Date.now() - 864e5).toISOString().slice(0, 19).replace('T', ' ') + ' klaar zonder fouten' } }),
  LogFiles: () => ({ logFiles: [{ name: 'gdrive-backup.log', path: '/var/log/gdrive-backup.log', size: 1000, modifiedAt: '' }, { name: 'syslog', path: '/var/log/syslog', size: 120000, modifiedAt: '' }] }),
};
const page = b => `<!doctype html><meta name=viewport content="width=device-width"><body style="font:16px monospace;background:#111;color:#ddd;padding:16px">${b}</body>`;
http.createServer((q, r) => {
  let b = ''; q.on('data', d => b += d); q.on('end', () => {
    const html = s => { r.setHeader('content-type', 'text/html'); r.end(page(s)); };
    const path = q.url.split('?')[0];
    if (path === '/graphql') {
      r.setHeader('content-type', 'application/json');
      if (!b) { r.statusCode = 400; return r.end('{}'); }
      const { query, variables } = JSON.parse(b), name = query.match(/^\w+ (\w+)/)?.[1];
      if (q.headers['x-api-key'] !== 'geheim' || !answers[name]) return r.end('{"errors":[{"message":"x","extensions":{"code":"UNAUTHENTICATED"}}],"data":null}');
      return r.end(JSON.stringify({ data: answers[name](variables) }));
    }
    if (path === '/login') { if (q.method === 'POST') { log('UNRAID login ' + (/username=root/.test(b) && /password=geheim/.test(b) ? 'goed' : 'FOUT')); r.setHeader('set-cookie', 'in=1; path=/'); r.statusCode = 302; r.setHeader('location', '/Main'); return r.end(); } return html('<form method=post action=/login><input name=username type=text placeholder=Gebruikersnaam><input name=password type=password placeholder=Wachtwoord><button type=submit>Inloggen</button></form>'); }
    if (!/in=1/.test(q.headers.cookie ?? '') && path !== '/') { r.statusCode = 302; r.setHeader('location', '/login'); return r.end(); }
    if (path.startsWith('/webGui') || path.startsWith('/webterminal')) log(`${q.method} ${q.url} ${b}`);
    if (path.endsWith('OpenTerminal.php')) return r.end('');
    if (path === '/webterminal/ttyd/') return html('root@server:~# <span id=o></span><script>window.term={input:s=>o.textContent+=escape(s),focus(){}}</script>');
    if (path.endsWith('Boot.php')) return html('<h2>Reboot - server</h2>System is going down... <script>setTimeout(()=>location="/Main",3000)</script>');
    const tiles = (path === '/Settings' ? [['/Settings/DockerSettings', 'Docker'], ['/Settings/AuroraThemeSettings', 'Aurora Theme'], ['/Settings/ca.turbo', 'Turbo Write']] : path === '/Tools' ? [['/Tools/Eventlog', 'Archived Notifications']] : []).map(([h, t]) => `<div class=Panel><a href="${h}"><span></span><div class=PanelText>${t}</div></a></div>`).join('');
    html(path === '/' ? 'Sonarr testpagina' : `<div id=header style="background:#c40;padding:30px">KOP VAN UNRAID</div><div id=menu>MENU</div><div id=displaybox><h2>${path}</h2>${tiles}<p>Instelling <input value=waarde></p></div><div id=footer>VOET</div>` + '<script>var csrf_token="tok";function openTerminal(){}</script>');
  });
}).listen(port);

// Nagebootste Seerr, qBittorrent, Paperless en labelpagina.
const serve = (port, handler) => http.createServer((q, r) => {
  const chunks = []; q.on('data', d => chunks.push(d)); q.on('end', () => {
    const body = Buffer.concat(chunks).toString('latin1'), u = new URL(q.url, 'http://x');
    const json = (o, code = 200) => { r.statusCode = code; r.setHeader('content-type', 'application/json'); r.end(JSON.stringify(o)); };
    handler(q, u.pathname, u.searchParams, body, json, r);
  });
}).listen(port);
const dark = '/apbrbWs8M9lyOpJYU5WXrpFbk1Z.jpg';
const media = [['Dark', 'tv', 5], ['Dune: Part Two', 'movie', 5], ['Severance', 'tv', 4], ['The Batman', 'movie', 3], ['Arrival', 'movie'], ['Shōgun', 'tv', 2], ['Oppenheimer', 'movie'], ['The Bear', 'tv']].map(([t, m, status], i) => ({ id: 70523 + i, mediaType: m, [m === 'tv' ? 'name' : 'title']: t, [m === 'tv' ? 'firstAirDate' : 'releaseDate']: '2024-02-27', posterPath: i ? null : dark, voteAverage: 8.4, mediaInfo: status ? { status } : undefined }));
serve(5055, (q, path, query, body, json) => {
  if (q.headers['x-api-key'] !== 'geheim') return json({ message: 'nee' }, 403);
  if (q.method !== 'GET') { log(`SEERR ${q.method} ${path} ${body}`); return json({ id: 1 }, 201); }
  if (path === '/api/v1/request') return json({ results: [{ id: 1, status: 1, type: 'tv', media: { tmdbId: 70523, status: 2 }, requestedBy: { displayName: 'Test' } }, { id: 2, status: 2, type: 'movie', media: { tmdbId: 70524, status: 5 }, requestedBy: { displayName: 'Test' } }] });
  if (/\/(tv|movie)\/\d+$/.test(path)) return json({ id: 70523, name: 'Dark', overview: 'Als twee kinderen verdwijnen in een klein Duits stadje, komen de geheimen van vier families aan het licht.', posterPath: dark, firstAirDate: '2017-12-01', voteAverage: 8.4, genres: [{ name: 'Misdaad' }, { name: 'Drama' }], seasons: [{ seasonNumber: 0 }, { seasonNumber: 1, episodeCount: 10 }, { seasonNumber: 2, episodeCount: 8 }, { seasonNumber: 3, episodeCount: 8 }], mediaInfo: { status: 4, seasons: [{ seasonNumber: 1, status: 5 }] } });
  json({ page: 1, results: [...media, { id: 9, mediaType: 'person', name: 'X' }] });
});
const t = (name, state, progress, o = {}) => ({ hash: name.replace(/\W/g, ''), name, state, size: 4200000000, progress, dlspeed: 0, upspeed: 0, eta: 8640000, ratio: 0.4, category: 'tv', ...o });
serve(8080, (q, path, query, body, json, r) => {
  if (path === '/api/v2/auth/login') { log('QBT login'); r.setHeader('set-cookie', 'SID=abc; path=/'); return r.end(body.includes('geheim') ? 'Ok.' : 'Fails.'); }
  if (path.endsWith('/info') && path.includes('transfer')) return json({ dl_info_speed: 12400000, up_info_speed: 830000, connection_status: 'connected' });
  if (path.endsWith('speedLimitsMode')) return r.end('0');
  if (path.endsWith('categories')) return json({ tv: {}, films: {} });
  json([t('Severance.S02E04.1080p.WEB.H264', 'downloading', 0.62, { dlspeed: 9100000, eta: 420 }), t('Ubuntu 26.04 LTS desktop amd64.iso', 'stalledDL', 0.18), t('Arrival.2016.2160p.UHD.BluRay', 'stalledUP', 1, { upspeed: 830000 }), t('Big Buck Bunny 4K', 'stoppedDL', 0.4), t('Sintel.2010', 'missingFiles', 0.9)]);
});
serve(8000, (q, path, query, body, json, r) => {
  if (q.headers.authorization !== 'Token geheim') return json({ detail: 'nee' }, 401);
  if (path.endsWith('/thumb/')) { r.setHeader('content-type', 'image/png'); return r.end(png); }
  if (path.endsWith('/preview/') || path.endsWith('/download/')) { r.setHeader('content-type', 'application/pdf'); return r.end(pdf); }
  if (q.method !== 'GET') { log(`PAPERLESS ${q.method} ${path} ${path.includes('post_document') ? '' : body}`); if (q.method === 'DELETE') { r.statusCode = 204; return r.end(); } return json(path === '/api/correspondents/' ? { id: 99, name: 'Ziggo' } : path.includes('post_document') ? 'taak' : { id: 1 }); }
  const list = (...a) => json({ count: a.length, next: null, results: a });
  if (path === '/api/correspondents/') return list({ id: 1, name: 'Vattenfall', document_count: 2 }, { id: 2, name: 'Zilveren Kruis', document_count: 1 }, { id: 3, name: 'Coolblue', document_count: 2 });
  if (path === '/api/document_types/') return list({ id: 1, name: 'Factuur' }, { id: 2, name: 'Polis' }, { id: 3, name: 'Garantie' });
  if (path === '/api/tags/') return list({ id: 1, name: 'Belasting', color: '#a6cee3' }, { id: 2, name: 'Betaald', color: '#33a02c' }, { id: 3, name: 'Huis', color: '#e31a1c' });
  const d = (id, title, created, correspondent, document_type, tags = []) => ({ id, title, created, added: created, correspondent, document_type, tags, mime_type: 'application/pdf', page_count: 2 });
  const all = [d(1, 'Energierekening december', '2026-12-18', 1, 1, [2, 3]), d(2, 'Polis zorgverzekering 2027', '2026-12-02', 2, 2, [1]), d(3, 'Garantiebewijs wasmachine', '2026-11-21', 3, 3), d(4, 'Factuur koptelefoon', '2026-12-10', 3, 1, [2]), d(5, 'Jaaroverzicht hypotheek', '2025-10-14', null, null, [1, 3]), d(6, 'Energierekening november', '2026-11-18', 1, 1, [2])];
  const s = (query.get('query') ?? '').toLowerCase();
  list(...all.filter(x => x.title.toLowerCase().includes(s)));
});
const pdf = Buffer.from('%PDF-1.4\n1 0 obj<</Type/Catalog/Pages 2 0 R>>endobj 2 0 obj<</Type/Pages/Kids[3 0 R]/Count 1>>endobj 3 0 obj<</Type/Page/Parent 2 0 R/MediaBox[0 0 595 842]/Contents 4 0 R/Resources<</Font<</F 5 0 R>>>>>>endobj 4 0 obj<</Length 68>>stream\nBT /F 26 Tf 60 740 Td (Energierekening december 2026) Tj ET      \nendstream endobj 5 0 obj<</Type/Font/Subtype/Type1/BaseFont/Helvetica>>endobj\ntrailer<</Root 1 0 R>>\n');

const arr = (port, name, api, answer) => serve(port, (q, path, query, body, json, r) => {
  // Inlogpagina zoals de echte apps die hebben.
  if (!path.startsWith('/api')) {
    const inside = /arr=1/.test(q.headers.cookie ?? '');
    if (q.method === 'POST') { const good = /username=martijn/.test(body) && /password=geheim/.test(body); log(`${name} login ${good ? 'goed' : 'geweigerd'}`); r.statusCode = 302; if (good) r.setHeader('set-cookie', 'arr=1; path=/'); r.setHeader('location', good ? '/' : '/login?loginFailed=true'); return r.end(); }
    if (!inside && path !== '/login') { r.statusCode = 302; r.setHeader('location', '/login?returnUrl=%2F'); return r.end(); }
    r.setHeader('content-type', 'text/html');
    return r.end(page(inside ? `<h1>${name}</h1>Je bent ingelogd.` : `<h1>${name}</h1><form method=post action=/login><input name=username><input type=password name=password><input type=checkbox name=rememberMe><button type=submit>Log in</button></form>`));
  }
  if (q.headers['x-api-key'] !== 'geheim') return json({ error: 'Unauthorized' }, 401);
  if (q.method !== 'GET') log(`${name} ${q.method} ${q.url}`);
  answer(path.replace(api, ''), query, json, q);
});
const day = n => new Date(Date.now() + n * 864e5).toISOString().replace(/\.\d+/, '');
arr(8989, 'Sonarr', '/api/v3', (path, query, json) => {
  if (path === '/calendar') return json([['Severance', 2, 5, 'Trojan\'s Horse', 0.3], ['The Bear', 4, 1, 'Groundhogs', 0.4], ['Shōgun', 2, 2, 'Servants of Two Masters', 1.2], ['Dark', 1, 1, 'Secrets', -1, true]].map(([t, s, e, n, d, f], id) => ({ id, title: n, seasonNumber: s, episodeNumber: e, airDateUtc: day(d), hasFile: !!f, series: { title: t } })));
  if (path === '/queue') return json({ records: [{ id: 7, title: 'Severance.S02E04', status: 'warning', trackedDownloadStatus: 'warning', series: { title: 'Severance' }, episode: { title: 'x', seasonNumber: 2, episodeNumber: 4 }, statusMessages: [{ title: 'Severance.S02E04', messages: ['Geen bestanden gevonden om te importeren'] }] }, { id: 8, title: 'goed', status: 'downloading', trackedDownloadStatus: 'ok' }] });
  if (path === '/series') return json([{ id: 1, title: 'Severance', tvdbId: 371980, added: '2025-01-02T10:00:00Z', statistics: { sizeOnDisk: 68000000000 } }, { id: 2, title: 'Leeg', tvdbId: 1, statistics: { sizeOnDisk: 0 } }]);
  if (path === '/health') return json([]);
  json({ version: '4' });
});
arr(7878, 'Radarr', '/api/v3', (path, query, json) => {
  if (path === '/calendar') return json([{ id: 1, title: 'The Batman Part II', inCinemas: day(-90), digitalRelease: day(2), hasFile: false }]);
  if (path === '/queue') return json({ records: [] });
  if (path.startsWith('/movie')) return json([{ id: 1, title: 'Dune', tmdbId: 438631, sizeOnDisk: 24000000000, added: '2024-03-01T10:00:00Z' }, { id: 2, title: 'Oppenheimer', tmdbId: 872585, sizeOnDisk: 61000000000, added: '2024-02-01T10:00:00Z' }]);
  if (path === '/health') return json([{ type: 'warning', message: 'Zoekbronnen niet bereikbaar' }]);
  json({ version: '6' });
});
arr(9696, 'Prowlarr', '/api/v1', (path, query, json) => {
  if (path === '/indexer') return json([{ id: 1, name: 'LimeTorrents', enable: true, protocol: 'torrent' }, { id: 2, name: 'EZTV', enable: true, protocol: 'torrent' }, { id: 3, name: 'Internet Archive', enable: false, protocol: 'torrent' }]);
  if (path === '/indexerstatus') return json([{ id: 1, indexerId: 2, disabledTill: day(0.2) }]);
  if (path === '/indexer/testall') return json([{ id: 1, isValid: true, validationFailures: [] }, { id: 2, isValid: false, validationFailures: [{}] }], 400);
  if (path === '/health') return json([]);
  json({ version: '2' });
});
serve(8096, (q, path, query, body, json, r) => {
  if (path.includes('/Images/')) { r.statusCode = 404; return r.end(); }
  if (q.headers.authorization !== 'MediaBrowser Token="geheim"') return json({}, 401);
  if (q.method !== 'GET') { log(`JELLYFIN ${q.method} ${path}`); r.statusCode = 204; return r.end(); }
  if (path === '/Users') return json([{ Id: 'u1' }]);
  if (path === '/Sessions') return json([{ Id: 's1', UserName: 'Martijn', Client: 'Jellyfin Android TV', DeviceName: 'Woonkamer', SupportsMediaControl: true, PlayState: { PositionTicks: 5, IsPaused: false }, NowPlayingItem: { Id: 'x', Name: 'Hello, Ms. Cobel', SeriesName: 'Severance', IndexNumber: 1, ParentIndexNumber: 2, RunTimeTicks: 10 } }, { Id: 's2', UserName: 'x' }]);
  if (path === '/Items') { const t = query.get('includeItemTypes'); return json({ Items: t === 'Movie' ? [{ Id: 'm', ProviderIds: { Tmdb: '438631' }, UserData: { LastPlayedDate: '2026-05-01T20:00:00.1234567Z' } }] : t === 'Series' ? [{ Id: 's', ProviderIds: { Tvdb: '371980' } }] : [{ Id: 'e', SeriesId: 's', UserData: { LastPlayedDate: '2026-11-02T20:00:00.0000000Z' } }, { Id: 'e2', SeriesId: 's', UserData: { LastPlayedDate: '2026-10-02T20:00:00.0000000Z' } }] }); }
  if (path === '/Items/Latest') return json(['Dune: Part Two', 'Arrival', 'Dark', 'The Bear', 'Oppenheimer'].map((Name, i) => ({ Id: 'i' + i, Name, Type: 'Movie', ProductionYear: 2024 - i })));
  json({ Version: '12' });
});
serve(8082, (q, path, query, body, json) => json({ success: true, data: { summary: { a: { device: { device_name: 'sda', model_name: 'ADATA SU630', capacity: 480103981056, device_status: 0 }, smart: { power_on_hours: 4576, collector_date: day(-0.5) } }, b: { device: { device_name: 'nvme0n1', model_name: 'WD Blue SN570 1TB', capacity: 1000204886016, device_status: 0 }, smart: { temp: 42, power_on_hours: 2498, collector_date: day(-0.5) } } } } }));
const png = Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAZAAAAJYAQAAAABkl40lAAAHYUlEQVR4Xu2dwW7bSBKGf1KExVl4LM7NhyTqvIGwp10gG3fyJHqE5DYHK2rFBta3zRusH2MPiwzlMbAB5rAC5gGGCnzwnoacMbCUQbEX3SRFUrbklAcwvIP6AFqCxVJX/9VklfpQdDSouFQDsAkdclz0w8TFQz8izWbB0SfzMKHkUaiwYlT+jxRbCpxtnZ6ZS+KQZtQ4eSlaX368aSjS9xfc06QX5ZucuI17jgJgLhfexTx5Kyc+4CGRk+WorUaNV7wVvcslgFmEa2gP8V/UPzf6WjimkdrXMIZG7iM6xOZEVZjkvWyePunjWdqPVBZgmr749WiTUTn9QGEHwHMMA6QC7/F6s4aFSSZe6gkAeZgEiKX24knh6XaRiwUyA6Dgb4tT6dhUCqMYEAIOEJg/d44SQJlzjoxmiL9gFKBnLWycVCn59rkc5HhTnRGETgZ91/S9KLNRCI8Rw4/wLlCbfSunH3+6NOf8hCyCF+MA4aYVVl0vbiIXQs3x2R9JuCnEyXT9Iq0pRrGSuoAMZAAnQ3AOyDumH+0Oug4wGIohMIL/oxps9kz39Yp4XL/fRPpAVd/9r30K9xjF0YJYjnbvMQqbUGHFqLBiVH6zYovy3j3Hlgxrqz652HzPLlmWlUuZX3zgVpOkSJ8wtebVen4hYacfbc6lt2BMvC0pq8KpnPzy2nJvbS5xDAdJsHwqF2LpY6qMxon/4Xj+eeIvnPFB0PTPOOaa9ChnV7jCZXxxreUplteYXQM4xbX506KMfoYozBEjSiNtXrNy40TdUtGYCDlpFLz48eg7U8lcTaPDZ/9B+uKH72OtgX40yb+avlx3zOT91/AEuipQboDngKn6dgG8GAY763WWdSwL48l//UD5Urw89v8hDxFPsDQfvU5ulmbWRFUVZmuapvRTMxSlXYMbi3/hY2LDJo1iCJHdapLXoa0RVrSjOD24bRRZr+yavn17y2K64VhXh+PCl62ltUYw/iqNFRCdHeIkTBGMTS1rsOXpzekLHx9NvQfEKl8g+gB8ND8ZjP4RPprXpP6hUTrmnwejV+YT78D35gr+OZJXptoeSf8c+sayRBB4ENJYC18Ul5AJuQmMDDxn7TIvR+kgHJgFsj944kzCfbg7GO4ZHcXQ3UE7xFzDUPnNd/4vgkehwopReWSKraqTwrGpXHiYCyQCmKrElAULZ+O+gjWRuFzi9HKlQ521za21fXttVBcSmd1/CMM79iGaiuWrjLK9CrKO7cOJo74qNi4ivAPQjceb4lUUV9jzMZQ2C3nlr//NVOnbZsuT1nmJWLq/JCP3l+St09C4HX0jT70H8+HySiuYA5CzWsXGgjmzSfEPxsyiGhk/Cusdk8okQ6Lysih9b7eUdPddnO313mR7vaMsPiqzbSMuqcCu2eHIjcJF1vIlOoA5dl1TFFVUo8TAlXXkG5u4zTZb0IdUMId2tV8nv8okkshThaJiWYXSbMaewVR+DSqTUPXGdiGKQ5TVxVwEWsEc7dVQmpg9uKH2LsxKNltXBT5Ce8RmPazPJa9GS9HYKe2GsMfqOyxVOeq1/23oa/wJsMdtc0l9nNbxtY65cW6UK9Rz0rVQ+mdxIuaTXvYE8fg7mL1Fo9vFVQqYA4dFUdRyrEaJYvcOzkIsA5mMApl8OMGo3siq15gye52VUgbjntHdge9C1qGsS8Th3815UR8KA2vy5q/7HeWkHeVkuzCbYCVc9lB5ZMmihh2jwopRYcWosGJUWDEqrBgVVowKK0aFFaPCilFhxaiwYlRYMSqsGBVWjAorRuXhFFuOvj4QntfrHgjv5F9d3/PE07eLpz3h/e2Pn7z355+TxdOvD/4sPO+9mcTDOUaEHaPCilFhxaiwYlRYMSqsGBVWjAorRoUVo8KKUWHFqLBiVFgxKqwYFVaMCitGhRWjwopRYcWosGJUWDEqrBgVVowKK0aFFaPCilFhxaiwYlRYMSqsGBVWjAorRoUVo8KKUWHFqLBiVFgxKqwYFVaMyqNVjHuqUHm0oWTHqLBiVH63iiUBpoF5WMPcEXN/7nim5dVCYNps09ue/uwKsmrIe2qbji2XuLyEXP3X0FYsr9uSFg3FMqgo0+1Gp+3uqTee65MidHLTubZJsw/8v8Os973WkY503p3rqdbRt/1OmD7rJkdVX/i1PvADgaBqN+Y/sV98bHq1PW+26b0Z/ZWndpaO7XHabm9/x4KJ3J8RfIvD5lTaJnOsWgM2uh+v0TJZSLfs0+y8WnuGRoP2KDvAp+rDi00XRdvk2lk1zFUbH4vRNtFVe1qg7mq2Tiv63VCNiy/Xq659N2mPMmh0Y64b9G1TzLAKm23Q18+/SeOTsPXMkdYoYd3gbsuDp1oms5mWlT9lD37bd+6ntmvNlayQoWNXMp7BMSs5xoFyMvRiVA8+uPOJBj6kdN12C92WyLJT9rdbXa8e1Hy9UW9rLoPdTlheL05kr5dOB/v7thtlDRdXVH63+eXL4OlTYcWosGJUWDEqrBiZx/r4TofsGEefzD2ul/8BBHWISBvherMAAAAASUVORK5CYII=', 'base64');
serve(9180, (q, path, query, body, json, r) => {
  if (q.method !== 'POST') { r.setHeader('content-type', 'text/html'); return r.end(page('Label printen')); }
  if (!body.startsWith('%PDF')) return json({ ok: false, error: 'geen leesbare pdf' }, 400);
  if (path === '/print') { log('LABEL print ' + body.length); return json({ ok: true, labels: 2, size_mm: [100, 150] }); }
  r.setHeader('content-type', 'image/png'); r.setHeader('X-Labels', '2'); r.end(png);
});

// Calibre-Web (zelfde opbouw als feed.xml van Calibre-Web-Automated) en Bindery.
const shelf = [['Max Havelaar &amp; meer', 'Multatuli'], ['De stille kracht', 'Louis Couperus'], ['Dracula', 'Bram Stoker'], ['Pride and Prejudice', 'Jane Austen'], ['Frankenstein', 'Mary Shelley'], ['Moby-Dick', 'Herman Melville'], ['Eline Vere', 'Louis Couperus'], ['The Time Machine', 'H. G. Wells'], ['Camera Obscura', 'Hildebrand'], ['Emma', 'Jane Austen'], ['Walden', 'Henry David Thoreau'], ['De kleine Johannes', 'Frederik van Eeden'], ['Sara Burgerhart', 'Wolff en Deken'], ['Ulysses', 'James Joyce']].map(([t, a], i) => ({ i: i + 1, t, a }));
const feed = (list, next) => `<?xml version="1.0" encoding="UTF-8"?>
<feed xmlns="http://www.w3.org/2005/Atom" xmlns:dcterms="http://purl.org/dc/terms/" xmlns:calibre="http://calibre.kovidgoyal.net/2009/metadata"><id>urn:uuid:x</id>
<link rel="self" href="/opds" type="application/atom+xml"/>${next ? `<link rel="next" title="Next" href="${next}" type="application/atom+xml"/>` : ''}
<title>Bibliotheek</title><author><name>Calibre-Web</name></author>
${list.map(b => `<entry><title>${b.t}</title><id>urn:uuid:${b.i}</id><updated>2026-12-28T20:00:00+00:00</updated><author><name>${b.a}</name></author><publisher><name>Uitgever</name></publisher><published>${1850 + b.i}-05-14T00:00:00+00:00</published>${b.i === 1 ? '<calibre:series>Klassiekers</calibre:series><calibre:series_index>2.00</calibre:series_index>' : ''}<summary>Een klassieker.</summary>
<link type="image/jpeg" href="/opds/cover/${b.i}" rel="http://opds-spec.org/image"/><link type="image/jpeg" href="/opds/cover/${b.i}" rel="http://opds-spec.org/image/thumbnail"/>
<link rel="http://opds-spec.org/acquisition" href="/opds/download/${b.i}/pdf/" length="2400000" type="application/pdf" title="PDF"/><link rel="http://opds-spec.org/acquisition" href="/opds/download/${b.i}/epub/" length="612000" type="application/epub+zip" title="EPUB"/></entry>`).join('')}</feed>`;
serve(8083, (q, path, query, body, json, r) => {
  if (q.headers.authorization !== 'Basic ' + Buffer.from('martijn:geheim').toString('base64')) { log('CALIBRE geweigerd ' + Date.now() % 1e6); r.statusCode = 401; if (/CFNetwork/.test(q.headers['user-agent'] ?? '')) r.setHeader('WWW-Authenticate', 'Basic realm="x"'); // De Linux-versie van Foundation loopt hierop vast.
    return r.end('Unauthorized Access'); }
  const xml = s => { r.setHeader('content-type', 'application/atom+xml'); r.end(s); };
  const m = path.match(/^\/opds\/(cover|download)\/(\d+)/);
  if (m?.[1] === 'cover') { r.statusCode = 404; return r.end(); }
  if (m) return r.end('EPUB ' + m[2]);
  if (path === '/opds/search') return xml(feed(shelf.filter(b => b.t.toLowerCase().includes((query.get('query') ?? '').toLowerCase()))));
  if (path === '/opds/new') return xml(feed([...shelf].reverse().slice(0, 9)));
  const from = Number(query.get('offset') ?? 0);
  xml(feed(shelf.slice(from, from + 9), from + 9 < shelf.length ? `${path}?offset=${from + 9}` : null));
});
let ingest = ''; const runs = {};
serve(8787, (q, path, query, body, json, r) => {
  if (q.headers['x-api-key'] !== 'geheim') return json({ error: 'unauthorized' }, 401);
  if (q.method !== 'GET') log(`BINDERY ${q.method} ${path} ${body}`);
  if (path === '/api/v1/search/book') return json([['OL1', 'The Hobbit', 'J.R.R. Tolkien', '1937-09-21T00:00:00Z'], ['OL2', 'The Annotated Hobbit', 'J.R.R. Tolkien', '1988-01-01T00:00:00Z', 4], ['OL3', 'De Hobbit', 'J.R.R. Tolkien', null], ['gb:1', 'De complete kronieken van Narnia', '', null], ['OL5', 'The Lion (Chronicles of Narnia)', 'C.S. Lewis', '1950-01-01T00:00:00Z', 88]].map(([foreignBookId, title, authorName, releaseDate, libraryBookId]) => ({ id: 0, foreignBookId, title, imageUrl: '/api/v1/images?url=x', releaseDate, language: 'eng', author: { foreignAuthorId: 'OLA', authorName }, libraryBookId })));
  if (path === '/api/v1/images') { r.setHeader('content-type', 'image/png'); return r.end(png); }
  if (path === '/api/v1/author/book') return /gb:1/.test(body) ? json({ error: 'Author metadata unavailable for this result.' }, 422) : json({ id: 5 }, 201);
  if (path === '/api/v1/author/book/manual') return /"authorName":"C.S. Lewis"/.test(body) ? json({ id: 9 }, 201) : json({ error: 'authorName' }, 400);
  if (path === '/api/v1/book/bulk') { const { ids: [id], action } = JSON.parse(body); return json({ results: { [id]: id === 77 ? { ok: true, searchSkipped: 'no_format_needed' } : action === 'monitor' && id === 9 ? { ok: true } : { ok: true, queued: true, runId: 'run-' + id } } }); }
  if (path.startsWith('/api/v1/search/runs/')) { runs[path] = (runs[path] ?? 0) + 1; return json(runs[path] < 2 ? { state: 'running' } : { state: 'finished', outcome: path.endsWith('-9') ? 'no results' : 'grabbed' }); }
  if (path === '/api/v1/queue') return json({ items: [{ id: 1, title: 'x', status: 'downloading', percentage: '40%', timeLeft: '3 min', book: { title: 'De ontdekking van de hemel', authorName: 'Harry Mulisch' } }, { id: 2, title: 'Dune.epub', status: 'importFailed', errorMessage: 'bestand niet gevonden' }, { id: 3, title: 'klaar', status: 'imported' }] });
  if (path === '/api/v1/setting') return json([{ key: 'default.media_type', value: 'ebook' }, { key: 'cwa.ingest_path', value: ingest }]);
  if (path === '/api/v1/setting/cwa.ingest_path') { ingest = JSON.parse(body).value; return json({}); }
  json({ version: 'v1.58.0' });
});
