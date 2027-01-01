// Nagebootste Unraid-server voor de schermtest. Logt acties naar demo.log.
import http from 'node:http';
import { appendFileSync } from 'node:fs';
import { createHash } from 'node:crypto';
const port = Number(process.argv[2] ?? 18080), log = l => appendFileSync('demo.log', l + '\n');
const label = p => p ? { 'net.unraid.docker.webui': `http://[IP]:[PORT:${p}]` } : {};
const names = [['sonarr', 8989], ['seerr', 5055], ['scrutiny', 8080, 8082], ['Redis', 0, 6379], ['radarr', 7878], ['qbittorrent', 8080, null, 'container:id-gluetun'], ['prowlarr', 9696], ['jellyfin', 8096], ['homepage', 3000, 3001], ['gluetun', 0, 8080], ['bazarr', 6767], ['wa-qr', 0], ['mealie', 9000, 9925], ['audiobookshelf', 80, 13378], ['paperless-ngx', 8000], ['Paperless-AI', 3000], ['flaresolverr', 8191], ['turing-monitor', 0], ['labelprint', 0, 9180], ['ntfy', 80, 8090], ['calibre-web-automated', 8083], ['bindery', 8787], ['wa-notify', 0], ['Unraid-MCP', 0, 6970]];
const containers = names.map(([n, ui, pub = ui, mode = 'bridge'], i) => ({ id: `srv:id-${n}`, names: ['/' + n], image: `ghcr.io/linuxserver/${n}:latest`, state: n === 'wa-qr' ? 'EXITED' : 'RUNNING', status: n === 'wa-qr' ? 'Exited (137) 2 hours ago' : 'Up 39 hours', autoStart: n !== 'wa-qr', autoStartOrder: i, autoStartWait: null, labels: label(ui), hostConfig: { networkMode: mode }, ports: pub ? [{ ip: '0.0.0.0', privatePort: ui || pub, publicPort: pub, type: 'TCP' }] : [] }));
const disk = (id, name, size, used, o = {}) => ({ id, name, device: 'sda', size, status: 'DISK_OK', temp: 40, numErrors: 0, fsSize: String(size), fsFree: size - used, fsUsed: used, ...o });
const sensor = (id, value) => ({ id, name: id, type: 'CUSTOM', current: { value, unit: 'CELSIUS', status: 'NORMAL' } });
let plugins = ['community.applications.plg', 'unassigned.devices.plg', 'tailscale.plg'];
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
  LogFile: v => v?.path === '/var/log/homehub.json' ? { logFile: { totalLines: 1, content: JSON.stringify(hulp()) } } : ({ logFile: { totalLines: 1, content: new Date(Date.now() - 864e5).toISOString().slice(0, 19).replace('T', ' ') + ' klaar zonder fouten' } }),
  InstalledPlugins: () => ({ installedUnraidPlugins: plugins }),
  LogFiles: () => ({ logFiles: [{ name: 'gdrive-backup.log', path: '/var/log/gdrive-backup.log', size: 1000, modifiedAt: '' }, { name: 'syslog', path: '/var/log/syslog', size: 120000, modifiedAt: '' }] }),
};
const page = b => `<!doctype html><meta name=viewport content="width=device-width"><body style="font:16px monospace;background:#111;color:#ddd;padding:16px">${b}</body>`;
let hapert = false, gemist = 0;
http.createServer((q, r) => {
  // Bootst een slechte verbinding na: vier op de tien verzoeken vallen weg.
  if (q.url === '/haper') { hapert = true; return r.end('ok\n'); }
  if (hapert && Math.random() < 0.4) { if (++gemist % 5 === 0) log('GEMIST ' + gemist); return q.socket.destroy(); }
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
    if (path === '/Docker/AddContainer' && q.method === 'POST') { const f = new URLSearchParams(b); log(`INSTALLEER ${f.get('contName')} ${f.get('contRepository')} ${f.getAll('confTarget[]')} ${f.getAll('confValue[]')} token=${f.get('csrf_token')}`); containers.push({ ...containers[0], id: 'srv:id-nieuw', names: ['/' + f.get('contName')], image: f.get('contRepository') }); return html('Pulling image... The command finished successfully!'); }
    if (path.endsWith('StartCommand.php')) { const c = new URLSearchParams(b).get('cmd') ?? '', m = c.match(/^plugin remove (.+)$/); if (m) plugins = plugins.filter(p => p !== m[1]); return r.end('plugin: ' + c); }
    if (path.endsWith('OpenTerminal.php')) return r.end('');
    if (path === '/webterminal/ttyd/') return html('root@server:~# <span id=o></span><script>window.term={input:s=>o.textContent+=escape(s),focus(){}}</script>');
    if (path.endsWith('Boot.php')) return html('<h2>Reboot - server</h2>System is going down... <script>setTimeout(()=>location="/Main",3000)</script>');
    const tiles = (path === '/Settings' ? [['/Settings/DockerSettings', 'Docker'], ['/Settings/AuroraThemeSettings', 'Aurora Theme'], ['/Settings/ca.turbo', 'Turbo Write']] : path === '/Tools' ? [['/Tools/Eventlog', 'Archived Notifications']] : []).map(([h, t]) => `<div class=Panel><a href="${h}"><span></span><div class=PanelText>${t}</div></a></div>`).join('');
    html(path === '/' ? 'Sonarr testpagina' : `<div id=header style="background:#c40;padding:30px">KOP VAN UNRAID</div><div id=menu>MENU</div><div id=displaybox><h2>${path}</h2>${tiles}<p>Instelling <input value=waarde></p></div><div id=footer>VOET</div>` + '<script>var csrf_token="tok";function openTerminal(){}</script>');
  });
}).listen(port);

// Nagebootste Seerr, qBittorrent, Paperless en labelpagina.
// Wat het hulpscript op de server klaarzet.
const nuS = () => Math.floor(Date.now() / 1000), dig = c => `sha256:${c.repeat(64)}`;
const hulp = () => ({ op: nuS(), mappen: { op: nuS() - 3600, lijst: [['media', 144.6e9], ['media/movies', 101.7e9], ['media/tv', 42e9], ['system', 41.1e9], ['system/docker', 40.1e9], ['domains', 20.2e9], ['appdata', 3.2e9], ['appdata/jellyfin', 0.28e9], ['paperless', 0.09e9]].map(([p, bytes]) => ({ pad: '/mnt/user/' + p, bytes })) },
  apps: { sonarr: { sjabloon: '/boot/config/plugins/dockerMan/templates-user/my-sonarr.xml', beeld: 'ghcr.io/linuxserver/sonarr:latest', versies: [{ digest: 'ghcr.io/linuxserver/sonarr@' + dig('a'), versie: '4.0.20.3014', sinds: nuS() - 86400 }, { digest: 'ghcr.io/linuxserver/sonarr@' + dig('b'), versie: '4.0.19.2980', sinds: nuS() - 9 * 86400 }] } },
  snelheid: Array.from({ length: 20 }, (_, i) => ({ op: nuS() - i * 28800, down: 780 + 60 * Math.sin(i), up: 600 + 30 * Math.cos(i), ping: 5 })), vast: [], uitval: [{ van: nuS() - 200000, tot: nuS() - 199000 }], storing: [{ id: 's1', titel: 'Utrecht - Arnhem: seinstoring', tekst: 'Er rijden minder treinen tussen Driebergen en Utrecht Centraal door een seinstoring.', kort: 'Minder treinen', url: 'https://www.rijdendetreinen.nl/storingen/1', mijn: true }, { id: 's2', titel: 'Utrecht - Leiden: werkzaamheden', tekst: 'Tussen Bodegraven en Alphen a/d Rijn rijden bussen.', kort: '', url: null, mijn: false }], kopie: nuS(), kopieDrive: nuS() - 60, samen: { poort: 8377, sleutel: 'app', titel: 'Test x Test' }, backup: { bezig: false, gestart: nuS() - 90000, klaar: nuS() - 89000, gelukt: true } });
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
  if (/\/collection\/\d+$/.test(path)) return json({ id: 1, name: 'Verzameling', parts: media.filter(m => m.mediaType === 'movie').map(({ mediaType, ...m }) => m) });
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
const paper = (id, title, created, correspondent, document_type, storage_path, tags = [], verloopt) => ({ id, title, created, added: created, correspondent, document_type, storage_path, tags, custom_fields: verloopt ? [{ field: 1, value: verloopt }] : [], mime_type: 'application/pdf', page_count: 2 });
const papers = [paper(1, 'Energierekening december', '2026-12-18', 1, 1, 4, [2, 3]), paper(2, 'Polis zorgverzekering 2027', '2026-12-02', 2, 2, 9, [1], '2027-01-20'), paper(3, 'Garantiebewijs wasmachine', '2026-11-21', 3, 3, 5), paper(4, 'Factuur koptelefoon', '2026-12-10', 3, 1, null, [2]), paper(5, 'Jaaroverzicht hypotheek', '2025-10-14', null, null, null, [1, 3]), paper(6, 'Energierekening november', '2026-11-18', 1, 1, 4, [2])];
serve(8000, (q, path, query, body, json, r) => {
  if (q.headers.authorization !== 'Token geheim') return json({ detail: 'nee' }, 401);
  if (path.endsWith('/thumb/')) { r.setHeader('content-type', 'image/png'); return r.end(png); }
  if (path.endsWith('/preview/') || path.endsWith('/download/')) { r.setHeader('content-type', 'application/pdf'); return r.end(pdf); }
  if (path.endsWith('/bulk_edit/')) { const v = JSON.parse(body); log(`PAPERLESS ${path} ${body}`); if (v.method === 'set_storage_path') papers.filter(x => v.documents.includes(x.id)).forEach(x => x.storage_path = v.parameters.storage_path); return json({ result: 'OK' }); }
  if (path.endsWith('/bulk_download/')) { r.setHeader('content-type', 'application/zip'); return r.end('PK'); }
  if (q.method !== 'GET') { log(`PAPERLESS ${q.method} ${path} ${path.includes('post_document') ? '' : body}`); if (q.method === 'DELETE') { r.statusCode = 204; return r.end(); } return json(path === '/api/correspondents/' ? { id: 99, name: 'Ziggo' } : path.includes('post_document') ? (/Dubbel/.test(body) ? 'taak-dubbel' : 'taak') : { id: 1 }); }
  if (path === '/api/tasks/') { const id = query.get('task_id'); return json([{ task_id: id, status: id === 'taak' ? 'SUCCESS' : 'FAILURE', result: id === 'taak' ? 'Success. New document id 9 created' : 'Dubbel.pdf: Not consuming Dubbel.pdf: It is a duplicate of Polis (#2).' }]); }
  const list = (...a) => json({ count: a.length, next: null, results: a });
  if (path === '/api/correspondents/') return list({ id: 1, name: 'Vattenfall', document_count: 2 }, { id: 2, name: 'Zilveren Kruis', document_count: 1 }, { id: 3, name: 'Coolblue', document_count: 2 });
  if (path === '/api/document_types/') return list({ id: 1, name: 'Factuur' }, { id: 2, name: 'Polis' }, { id: 3, name: 'Garantie' });
  if (path === '/api/tags/') return list({ id: 1, name: 'Belasting', color: '#a6cee3' }, { id: 2, name: 'Betaald', color: '#33a02c' }, { id: 3, name: 'Huis', color: '#e31a1c' });
  if (path === '/api/storage_paths/') return list(...['Auto', 'Belasting', 'Bonnen', 'Energie', 'Garantie', 'Huis', 'Verzekering', 'Werk', 'Zorg'].map((name, i) => ({ id: i + 1, name, document_count: 1 })));
  if (path === '/api/custom_fields/') return list({ id: 1, name: 'Verloopt op', data_type: 'date' });
  if (path === '/api/mail_accounts/') return list();
  const all = papers;
  if ((query.get('fields') ?? '').endsWith('content')) return list(...all.map(x => ({ id: x.id, content: x.id === 3 ? 'Coolblue garantiebewijs. Garantie tot 21-11-2028 op onderdelen.' : 'Factuur' })));
  const s = (query.get('query') ?? '').toLowerCase();
  list(...all.filter(x => x.title.toLowerCase().includes(s)));
});
const pdf = Buffer.from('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oucXpzO03AplbmRzdHJlYW0KZW5kb2JqCjE0IDAgb2JqCiAgIDM2NwplbmRvYmoKMTUgMCBvYmoKPDwgL1R5cGUgL0ZvbnREZXNjcmlwdG9yCiAgIC9Gb250TmFtZSAvTFZMWUxMK0RlamFWdVNhbnMKICAgL0ZvbnRGYW1pbHkgKERlamFWdSBTYW5zKQogICAvRmxhZ3MgMzIKICAgL0ZvbnRCQm94IFsgLTEwMjAgLTQ2MiAxNzkzIDEyMzIgXQogICAvSXRhbGljQW5nbGUgMAogICAvQXNjZW50IDkyOAogICAvRGVzY2VudCAtMjM1CiAgIC9DYXBIZWlnaHQgMTIzMgogICAvU3RlbVYgODAKICAgL1N0ZW1IIDgwCiAgIC9Gb250RmlsZTIgMTEgMCBSCj4+CmVuZG9iago3IDAgb2JqCjw8IC9UeXBlIC9Gb250CiAgIC9TdWJ0eXBlIC9UcnVlVHlwZQogICAvQmFzZUZvbnQgL0xWTFlMTCtEZWphVnVTYW5zCiAgIC9GaXJzdENoYXIgMzIKICAgL0xhc3RDaGFyIDExNwogICAvRm9udERlc2NyaXB0b3IgMTUgMCBSCiAgIC9FbmNvZGluZyAvV2luQW5zaUVuY29kaW5nCiAgIC9XaWR0aHMgWyAzMTcuODcxMDk0IDAgMCAwIDAgMCAwIDAgMCAwIDAgMCAwIDAgMCAwIDAgNjM2LjIzMDQ2OSA2MzYuMjMwNDY5IDYzNi4yMzA0NjkgMCAwIDYzNi4yMzA0NjkgMCAwIDYzNi4yMzA0NjkgMzM2LjkxNDA2MiAwIDAgMCAwIDAgMCAwIDAgMCAwIDYzMS44MzU5MzggMCAwIDAgMCAwIDAgMCAwIDAgMCAwIDAgMCAwIDYxMC44Mzk4NDQgMCA2ODQuMDgyMDMxIDk4OC43Njk1MzEgMCAwIDAgMCAwIDAgMCAwIDAgNjEyLjc5Mjk2OSA2MzQuNzY1NjI1IDU0OS44MDQ2ODggNjM0Ljc2NTYyNSA2MTUuMjM0Mzc1IDM1Mi4wNTA3ODEgNjM0Ljc2NTYyNSA2MzMuNzg5MDYyIDI3Ny44MzIwMzEgMjc3LjgzMjAzMSA1NzkuMTAxNTYyIDI3Ny44MzIwMzEgOTc0LjEyMTA5NCA2MzMuNzg5MDYyIDYxMS44MTY0MDYgMCAwIDQxMS4xMzI4MTIgNTIwLjk5NjA5NCAzOTIuMDg5ODQ0IDYzMy43ODkwNjIgXQogICAgL1RvVW5pY29kZSAxMyAwIFIKPj4KZW5kb2JqCjEwIDAgb2JqCjw8IC9UeXBlIC9PYmpTdG0KICAgL0xlbmd0aCAxOCAwIFIKICAgL04gNAogICAvRmlyc3QgMjMKICAgL0ZpbHRlciAvRmxhdGVEZWNvZGUKPj4Kc3RyZWFtCnicVY9Pa8JAFMTv+ynmUhopuH+SqJWQgwpSSkGMN+lh2TxioGTD7qbUb1+yGkuP8+PNmxkJweQCuWAKMpdMLpEuM1YU4KdrT+AH3ZBnAPh7W3ucoSBwxGdEWzt0AZKVZXQcnK0HQw6J0a2zkHO5mgsklxB6v+Y80sbp/tIaP7eumc1ubxzp0NpupwMh2a2VUAup1Eql2UKlL0I+CzGbQv5q4Qky+g/a0dhjbBbBB9Wt3tgfnCEgkL/mWGXqUboL1AWP7HG/d3boURSjGPUtI9IJVeAnpzvfj1nmOuE3BDfQpLYV+I6+W0PH/WaEZRn/H8nbwRnySB+ZVXCDCbfqHuL/vK0O+ss293UN+fu4smS/MOpu4QplbmRzdHJlYW0KZW5kb2JqCjE4IDAgb2JqCiAgIDI3NgplbmRvYmoKMTkgMCBvYmoKPDwgL1R5cGUgL1hSZWYKICAgL0xlbmd0aCA4MQogICAvRmlsdGVyIC9GbGF0ZURlY29kZQogICAvU2l6ZSAyMAogICAvVyBbMSAyIDJdCiAgIC9Sb290IDE3IDAgUgogICAvSW5mbyAxNiAwIFIKPj4Kc3RyZWFtCnicJcyxCYBAFIPhP89GLbQX5Tic4rZwBMEpxBUsHNUNToLNR5IiQK1BDyakBGIEqfPWgpbd9QbFAEqv0wqaDnOB5mK2/0WmUT5B+YEPnj4H8gplbmRzdHJlYW0KZW5kb2JqCnN0YXJ0eHJlZgo4NTkyCiUlRU9GCg==', 'base64');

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
  if (path === '/tag') return json([{ id: 3, label: 'bekeken' }]);
  if (path === '/calendar') return json([{ id: 1, title: 'The Batman Part II', inCinemas: day(-90), digitalRelease: day(2), hasFile: false }]);
  if (path === '/queue') return json({ records: [] });
  if (path.startsWith('/movie')) return json([{ id: 1, title: 'Dune', tmdbId: 438631, sizeOnDisk: 24000000000, added: '2024-03-01T10:00:00Z' }, { id: 2, title: 'Oppenheimer', tmdbId: 872585, sizeOnDisk: 61000000000, added: '2024-02-01T10:00:00Z' }, { id: 3, title: 'Gezien', tmdbId: 5, tags: [3], hasFile: false, added: new Date(Date.now() - 864e6).toISOString() }]);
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
  if (path === '/Items') { const t = query.get('includeItemTypes'); if (t === 'Movie,Series') return json({ Items: [['Arrival', 'Movie', ['Science Fiction', 'Drama'], 2016, 116, 7.6, 'Taalkundige Louise Banks probeert contact te leggen met buitenaardse bezoekers.'], ['Paddington 2', 'Movie', ['Comedy', 'Family'], 2017, 103, 7.5, 'Paddington zoekt het perfecte cadeau voor tante Lucy.'], ['The Bear', 'Series', ['Drama', 'Comedy'], 2022, 30, 8.2, 'Een topkok neemt de broodjeszaak van zijn familie over.'], ['Zodiac', 'Movie', ['Crime', 'Thriller'], 2007, 157, 7.5, 'De jacht op een seriemoordenaar.']].map(([Name, Type, Genres, ProductionYear, m, CommunityRating, Overview], i) => ({ Id: 'k' + i, Name, Type, Genres, ProductionYear, RunTimeTicks: m * 6e8, CommunityRating, Overview })) }); return json({ Items: t === 'Movie' ? [{ Id: 'm', ProviderIds: { Tmdb: '438631' }, UserData: { LastPlayedDate: '2026-05-01T20:00:00.1234567Z' } }] : t === 'Series' ? [{ Id: 's', ProviderIds: { Tvdb: '371980' } }] : [{ Id: 'e', SeriesId: 's', UserData: { LastPlayedDate: '2026-11-02T20:00:00.0000000Z' } }, { Id: 'e2', SeriesId: 's', UserData: { LastPlayedDate: '2026-10-02T20:00:00.0000000Z' } }] }); }
  if (path === '/UserItems/Resume') return json({ Items: [{ Id: 'r1', Name: 'Hello, Ms. Cobel', SeriesName: 'Severance', SeriesId: 's', IndexNumber: 1, ParentIndexNumber: 2, UserData: { PlayedPercentage: 42 } }, { Id: 'r2', Name: 'Arrival', UserData: { PlayedPercentage: 71 } }] });
  if (path === '/Items/Latest') return json(['Dune: Part Two', 'Arrival', 'Dark', 'The Bear', 'Oppenheimer'].map((Name, i) => ({ Id: 'i' + i, Name, Type: 'Movie', ProductionYear: 2024 - i })));
  json({ Version: '12' });
});
serve(8082, (q, path, query, body, json) => json({ success: true, data: { summary: { a: { device: { device_name: 'sda', model_name: 'ADATA SU630', capacity: 480103981056, device_status: 0 }, smart: { power_on_hours: 4576, collector_date: day(-0.5) } }, b: { device: { device_name: 'nvme0n1', model_name: 'WD Blue SN570 1TB', capacity: 1000204886016, device_status: 0 }, smart: { temp: 42, power_on_hours: 2498, collector_date: day(-0.5) } } } } }));
const png = Buffer.from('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', 'base64');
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

// Kleine Home Assistant met camera's en lampen, naast de echte in de schermtest.
import { existsSync as haBestaat, readFileSync as haLees } from 'node:fs';
import { createServer as haServer } from 'node:http';
haServer((q, r) => {
  const path = q.url.split('?')[0], json = v => { r.setHeader('content-type', 'application/json'); r.end(JSON.stringify(v)); };
  if (path === '/manifest.json') return json({ name: 'Home Assistant' });
  const nu = Date.now(), iso = ms => new Date(nu + ms).toISOString(), uur = 3600000;
  if (q.method === 'POST') { let t = ''; q.on('data', c => t += c); return q.on('end', () => { log(`HA ${path} ${t}`);
    if (path.endsWith('/get_items') && /herinneringen/.test(t)) return json({ service_response: { 'todo.homehub_herinneringen': { items: [{ uid: 'h1', summary: 'Tandarts bellen', status: 'needs_action', due: iso(2 * uur) }, { uid: 'h2', summary: 'Batterij rookmelder', status: 'needs_action' }, { uid: 'h3', summary: 'Retour wegbrengen', status: 'completed' }] } } });
    if (path.endsWith('/get_items')) return json({ changed_states: [], service_response: { 'todo.keuken_picnic_winkelwagen': { items: [{ uid: '1', summary: 'Komkommer (1 stuk)', status: 'needs_action' }, { uid: '2', summary: 'Halfvolle melk 1 L (2 stuks)', status: 'needs_action' }] } } });
    if (path.endsWith('/get_forecasts')) return json({ service_response: { 'weather.buienradar': { forecast: [{ datetime: iso(0), condition: 'rainy', temperature: 8.4, templow: 4, precipitation: 3.2 }] } } });
    if (path.endsWith('/generate_data')) return json({ service_response: { data: /foto's van mijn/.test(t) ? JSON.stringify({ zie: [{ naam: 'Halfvolle melk', aantal: 1, dagen: 5 }, { naam: 'Eieren', aantal: 6, dagen: 12 }, { naam: 'Paprika', aantal: 2, dagen: 4 }] }) : /Dit moet snel op/.test(t) ? JSON.stringify({ zie: [], gerechten: [{ naam: 'Spaghetti met tomaat', waarom: 'De tomaten en de melk gaan op.', mist: ['basilicum'] }, { naam: 'Pannenkoeken', waarom: 'Maakt de melk op.', mist: ['bloem'] }] }) : /zoekwoorden/.test(t) ? 'internet, Ziggo' : 'Je betaalt € 52,50 per maand aan Ziggo. [1]' } });
    if (path.endsWith('/conversation/process')) return json({ response: { speech: { plain: { speech: 'Het is binnen 20,4 graden.' } } }, conversation_id: 'c1' });
    json([]); }); }
  const lamp = { supported_color_modes: ['color_temp', 'xy'], brightness: 200 };
  const vermogen = { device_class: 'power', unit_of_measurement: 'W' };
  if (path.startsWith('/api/calendars/calendar.rooster')) { const l = [], soorten = ['ICT SK | ICT_Balie', 'Thuis | ICT_TelefoonThuis', 'ICT SK | ICT_ServiceNow', 'ICT SK | ICT_Telefoon', 'TW | Balie/VB-user Mails', 'Wacht']; for (let d = -30; d <= 16; d++) { const x = new Date(nu + d * 864e5); if ([0, 6].includes(x.getDay()) && d) continue; const van = new Date(x); van.setHours(8, 0, 0, 0); const tot = new Date(x); tot.setHours(16, 30, 0, 0); l.push({ summary: d ? soorten[(d + 60) % 6] : soorten[0], start: { dateTime: van.toISOString() }, end: { dateTime: tot.toISOString() } }); } return json(l); }
  if (path.startsWith('/api/image_proxy/')) { r.setHeader('content-type', 'image/png'); return r.end(png); }
  if (path.startsWith('/api/diagnostics/')) { const k = (...l) => l.map(([x, y]) => ({ color: { xy: { x, y } }, dimming: { brightness: 80 } })); return json({ data: { data: { full_state: [{ id: 'redacted-g1', type: 'room', metadata: { name: 'Woonkamer' } }, ...[['Dampgolf', k([0.16, 0.05], [0.4, 0.2], [0.2, 0.2])], ['Honolulu', k([0.55, 0.4], [0.35, 0.18], [0.45, 0.3])], ['Rusten', k([0.561, 0.404])], ['Cosy', k([0.6, 0.35], [0.5, 0.42])]].map(([name, color], i) => ({ id: 'redacted-s' + i, type: 'scene', metadata: { name }, group: { rid: 'g1' }, palette: { color, color_temperature: [] }, actions: [] })), { id: 's9', type: 'scene', metadata: { name: 'Concentreren' }, group: { rid: 'g1' }, palette: { color: [], color_temperature: [{ color_temperature: { mirek: 233 } }] }, actions: [] }] } } }); }
  if (path === '/api/states') return json([['input_select.homehub_stand', 'Focus', 'Stand'], ['input_datetime.homehub_stand_tot', new Date(Date.now() + 36e5).toISOString().slice(0, 19).replace('T', ' '), 'Tot'], ...['filmlicht', 'vertrekcheck', 'luiedag', 'dagverslag'].map(k => [`input_boolean.homehub_${k}`, 'on', k]), ['ai_task.voorbeeld', 'x', 'AI'], ['camera.fietscamera_hd_stream_direct', 'idle', 'Fietscamera HD Stream (Direct)'], ['camera.woonkamer', 'idle', 'Woonkamer', { last_video_id: 1 }], ['camera.woonkamer_tapo_c200_hd_stream_direct', 'idle', 'Tapo C200 HD Stream (Direct)'], ['camera.woonkamer_lenovo_tab_m10_hd', 'idle', 'Lenovo Tab M10'],
    ...(() => { const kl = (m) => new Date(nu + m * 6e4).toTimeString().slice(0, 5), loc = m => iso(m * 6e4); return [
      ['remote.apple_tv_test', 'on', 'Apple TV'], ['remote.woonkamer_tv', 'on', 'TV'], ['media_player.apple_tv_test', 'playing', 'Apple TV', { app_name: 'NLZIET', media_title: 'Heel Holland Bakt', supported_features: 450487, source_list: ['App Store', 'CANAL+', 'Netflix', 'NLZIET', 'NPO Start', 'Prime Video', 'Spotify', 'TV', 'Videoland', 'YouTube'] }],
      ['media_player.woonkamer_tv', 'on', 'TV', { source_list: ['TV', 'HDMI'], supported_features: 24381 }], ['media_player.jbl_bar', 'off', 'JBL Bar', { supported_features: 152461 }],
      ['media_player.spotify_test', 'playing', 'Spotify', { media_title: 'Bloed, zweet en tranen', media_artist: 'André Hazes', volume_level: 0.4, source: 'Echo Dot', source_list: ['Echo Dot', 'JBL Bar', 'Mac mini'], supported_features: 450000 | 4 }],
      ['script.homehub_filmavond', 'off', 'Filmavond'], ['script.homehub_film_klaar', 'off', 'Film klaar'], ['zone.home', '1', 'Thuis', { latitude: 52.09, longitude: 5.12 }],
      ...[['Woonkamer', 'room', 'Dampgolf'], ['Woonkamer', 'room', 'Honolulu'], ['Woonkamer', 'room', 'Rusten'], ['Woonkamer', 'room', 'Concentreren'], ['Woonkamer', 'room', 'Cosy'], ['Keuken', 'room', 'Helder'], ['Bureau', 'zone', 'Lezen']].map(([g, t, n]) => [`scene.${g}_${n}`.toLowerCase(), 'unknown', `${g} ${n}`, { group_name: g, group_type: t, name: n }]),
      ['calendar.rooster', 'off', 'Rooster'], ['todo.homehub_herinneringen', '2', 'Herinneringen'],
      ['sensor.woon_werk_vertrek', loc(9), 'Vertrek', { departure_time_planned: kl(6), departure_time_actual: kl(9), departure_platform_actual: '1', next: kl(21), status: 'normal', route: ['Utrecht Zuid', 'Utrecht Centraal'] }],
      ...[[4, 0], [19, 2], [34, 0]].map(([m, d], i) => ['sensor.halte_lijn_8_' + i, loc(m + d), 'Lijn 8', { line_number: '8', destination: 'Centrum', stop_name: 'Utrecht, Dorpsweg', expected_departure: loc(m + d), scheduled_departure: loc(m) }]), ['sensor.halte_lijn_10_0', loc(14), 'Lijn 10', { line_number: '10', destination: 'Stadion', stop_name: 'Utrecht, Stationsplein', expected_departure: loc(14), scheduled_departure: loc(14) }],
      ['sensor.112_test', '3', '112', { meldingen: [{ id: 1, tijd: loc(-12), dienst: 'brandweer', spoed: true, tekst: 'Brandweer · woningbrand', plaats: 'Utrecht', straat: 'Teststraat', afstand_km: 2.4, url: 'https://112hier.nl/melding/1' }, { id: 2, tijd: loc(-55), dienst: 'ambulance', spoed: false, tekst: 'Ambulance · naar Utrecht', plaats: 'Utrecht', straat: null, afstand_km: 5.4 }, { id: 3, tijd: loc(-140), dienst: 'politie', spoed: true, tekst: 'Politie · aanrijding letsel', plaats: 'Utrecht', straat: 'Proefweg', afstand_km: 3.1 }] }],
      ['image.postnl_brief_1', loc(-900), 'Brief', { title: '29 december', date: '2026-12-29', unread: true }], ['image.postnl_brief_2', loc(-9000), 'Brief', { title: '23 december', date: '2026-12-23', unread: false }],
      ['sensor.dhl_uitgaande_pakketten', '2', 'Uitgaand', { parcels: [{ carrier: 'DHL', barcode: 'JVGL1', receiver: 'zooplus.nl Retouren - Gebouw 46', status: 'returning', raw_status: 'X', delivered: false }, { carrier: 'PostNL', barcode: '3S77', receiver: 'Jan de Vries', status: 'in_transit', delivered: false }] }], ['sensor.dhl_uitgaande_bezorgde_pakketten', '1', 'Uitgaand', { parcels: [{ carrier: 'DHL', barcode: '3SH', receiver: 'H&m', status: 'delivered', raw_status: 'RETURN_DELIVERED', delivered: true, delivered_at: loc(-9000) }] }],
      ['sensor.picnic_begin_van_het_tijdslot_van_de_volgende_bestelling', loc(120), 'Begin'], ['sensor.picnic_einde_van_het_tijdslot_van_de_volgende_bestelling', loc(180), 'Einde'],
      ['sensor.aanbiedingen_boodschappenlijst', '1', 'Aanbiedingen', { deals: [{ title: 'AH Halfvolle melk', store: 'Albert Heijn', deal_text: '2e halve prijs', price_now: 1.49, price_was: 1.99, url: 'https://www.ah.nl/x', category: 'Zuivel' }] }], ['sensor.aanbiedingen_vaste_zoektermen', '1', 'Aanbiedingen', { deals: [{ title: 'Bettine Geitenkaas spread original', store: 'Albert Heijn', deal_text: '50% korting', price_now: 1.19, price_was: 2.39, url: 'https://www.ah.nl/y', category: 'Zuivel' }] }],
    ]; })(),
    ...['up', 'down', 'left', 'right'].map(d => [`button.woonkamer_tapo_c200_move_${d}`, 'unknown', `Draai ${d}`]), ['button.voordeur_open_deur', 'unknown', 'Voordeur Open deur'],
    ['event.voordeur_ding', iso(-3 * uur), 'Voordeur Ding', { device_class: 'doorbell' }], ['event.voordeur_intercom_ontgrendelen', iso(-26 * uur), 'Intercom ontgrendelen'],
    ['light.keuken', 'on', 'Lichten keuken', lamp], ['light.gang', 'off', 'Licht gang', lamp], ['light.woonkamer', 'on', 'Licht woonkamer', { ...lamp, brightness: 140, color_temp_kelvin: 2700, min_color_temp_kelvin: 2000, max_color_temp_kelvin: 6500 }], ['light.tv_strip', 'unavailable', 'Tv-strip', lamp], ['switch.kerst', 'on', 'Kerstboom Stopcontact', { device_class: 'outlet' }],
    ['sensor.woonkamer_temperatuur', '20.4', 'Temperatuur', { device_class: 'temperature', unit_of_measurement: '°C' }], ['sensor.p1_meter_energie_import', '4184.1', 'Import', { device_class: 'energy' }], ['todo.keuken_picnic_winkelwagen', '2', 'Picnic Winkelwagen'], ['sensor.picnic_totale_waarde_winkelwagen', '23.45', 'x'], ['notify.echo_dot_max_martijn_aankondigen', 'unknown', 'Echo Dot Max Aankondigen'],
    ['conversation.openai_conversation', 'unknown', 'ChatGPT'], ['ai_task.openai_ai_task', 'unknown', 'AI'], ['weather.buienradar', 'rainy', 'Buienradar', { temperature: 7.2 }], ['sensor.a_duolingo_streak', '539', 'x'], ['sensor.a_duolingo_today_xp', '0', 'x'], ['person.m', 'home', "Martijn's Huis"], ['binary_sensor.kantoordienst_vanochtend', 'on', 'x'], ['sensor.woon_werk_vertrek', iso(0), 'x', { departure_time_planned: '08:13', departure_time_actual: '08:13', departure_platform_actual: '1', next: '08:33' }],
    ['sensor.x_unraid_cpu_usage', '20', 'x'], ['sensor.x_unraid_ram_usage', '60', 'x'], ['sensor.x_unraid_temperature_average', '50', 'x'], ['sensor.x_unraid_array_usage', '16', 'x'], ['input_boolean.homehub_nachtupdates', 'on', 'x'], ['input_text.homehub_nachtapps_1', 'sonarr,radarr', 'x'], ['input_text.homehub_nachtapps_2', '', 'x'], ['input_boolean.homehub_vakantie', 'off', 'x'], ['script.slaapstand', 'off', 'Slaapstand'], ['script.film_kijken', 'off', 'Film kijken'], ['scene.avond', 'unknown', 'Avond'],
    ['sensor.p1_meter_vermogen', '412', 'P1 meter Vermogen', vermogen], ['sensor.wasmachine_vermogen', '180', 'Wasmachine', vermogen], ['sensor.koelkast_vermogen', '65', 'Koelkast', vermogen], ['sensor.tv_vermogen', '48', 'Televisie', vermogen],
    ['sensor.postnl_inkomende_pakketten', '3', 'PostNL', { parcels: [{ carrier: 'PostNL', barcode: 'A1', sender: 'Coolblue', status: 'out_for_delivery', delivered: false, planned_from: iso(uur / 2), planned_to: iso(2 * uur), url: 'https://postnl.nl/x' }, { carrier: 'DHL', barcode: 'A2', sender: 'Bol', status: 'in_transit', delivered: false, planned_from: iso(26 * uur), planned_to: iso(28 * uur) }, { carrier: 'Amazon', barcode: 'A4', contents: 'Kabel', pickup: true, pickup_point: 'Primera Dorpsstraat', status: 'ready_for_pickup', delivered: false }] }],
    ['sensor.postnl_bezorgde_pakketten', '1', 'PostNL', { parcels: [{ carrier: 'PostNL', barcode: 'A3', sender: 'HEMA', status: 'delivered', delivered: true, delivered_at: iso(-20 * uur) }] }],
    ...['deurbel', 'pakketten', 'server', 'huis', 'herinneringen', 'nachtstilte', 'ook_via_whatsapp'].map(k => [`input_boolean.homehub_${k}`, 'on', k]), ['input_datetime.homehub_stil_van', '23:00:00', 'Stil van'], ['input_datetime.homehub_stil_tot', '07:00:00', 'Stil tot'],
    ['sensor.licht', '210', 'Lichtsterkte', { unit_of_measurement: 'lx' }], ['automation.licht', 'on', 'Licht aan bij zonsondergang']].map(([entity_id, state, friendly_name, more]) => ({ entity_id, state, attributes: { friendly_name, ...more } })));
  if (path === '/api/calendars') return json([{ entity_id: 'calendar.werkrooster', name: 'Werkrooster' }, { entity_id: 'calendar.postnl_bezorgingen', name: 'x' }]);
  if (path.startsWith('/api/calendars/')) return json([{ summary: 'Kantoordag', start: { date: iso(0).slice(0, 10) }, end: { date: iso(24 * uur).slice(0, 10) } }, { summary: 'Tandarts', location: 'Dorpsplein 4', start: { dateTime: iso(uur) }, end: { dateTime: iso(2 * uur) } }]);
  if (path.startsWith('/api/logbook/') && /light/.test(q.url)) return json(Array.from({ length: 14 }, (_, i) => { const d = new Date(Date.now() - (i + 1) * 864e5); d.setHours(18, 10 + i % 9, 0); return { entity_id: 'light.woonkamer', state: 'on', when: d.toISOString() } }));
  if (path.startsWith('/api/logbook/')) return json([['Er wordt aangebeld', 'deurbel¦Er staat iemand voor de deur.¦homehub://deurbel', -3], ['Pakket bezorgd', 'pakketten¦HEMA is bezorgd.¦homehub://pakketten', -20], ['Back-up te oud', 'server¦De laatste back-up is 9 dagen oud.¦homehub://start', -30]].map(([name, message, t]) => ({ when: iso(t * uur), name, message, entity_id: 'script.homehub_melding' })));
  if (path.startsWith('/api/history/period/')) return json([/ontgrendelen/.test(q.url) ? [{ state: iso(-27 * uur + 20000) }] : [-3, -27, -50].map(t => ({ state: iso(t * uur) }))]);
  if ((/camera_proxy|belfoto/.test(path)) && !haBestaat('shots/beeld.jpg')) { r.statusCode = 404; return r.end(); }
  if (path === '/belfoto.jpg') { r.setHeader('content-type', 'image/jpeg'); return r.end(haLees('shots/beeld.jpg')); }
  if (/camera_proxy\/camera(\.|%2E)(fietscamera|woonkamer)/i.test(path) && haBestaat('shots/beeld.jpg')) { r.setHeader('content-type', 'image/jpeg'); return r.end(haLees('shots/beeld.jpg')); }
  r.statusCode = 404; r.end();
}).on('upgrade', (q, sock) => {
  sock.on('error', () => {});
  sock.write('HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: ' + createHash('sha1').update(q.headers['sec-websocket-key'] + '258EAFA5-E914-47DA-95CA-C5AB0DC85B11').digest('base64') + '\r\n\r\n');
  const send = v => { const d = Buffer.from(JSON.stringify(v)); const h = d.length < 126 ? Buffer.from([0x81, d.length]) : Buffer.from([0x81, 126, d.length >> 8, d.length & 255]); sock.write(Buffer.concat([h, d])); };
  const naam = d => `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}_${[d.getHours(), d.getMinutes(), d.getSeconds()].map(n => String(n).padStart(2, '0')).join('-')}.jpg`;
  const antwoord = m => {
    switch (m.type) {
      case 'config/area_registry/list': return [{ area_id: 'woonkamer', name: 'Woonkamer' }, { area_id: 'keuken', name: 'Keuken' }];
      case 'config/device_registry/list': return [{ id: 'd1', area_id: 'keuken' }];
      case 'config/entity_registry/list': return [['light.woonkamer', 'woonkamer'], ['light.tv_strip', 'woonkamer'], ['light.gang', 'woonkamer'], ['switch.kerst', 'woonkamer'], ['scene.avond', 'woonkamer'], ['sensor.woonkamer_temperatuur', 'woonkamer'], ['light.keuken', null, 'd1']].map(([entity_id, area_id, device_id = null]) => ({ entity_id, area_id, device_id, hidden_by: null, disabled_by: null, entity_category: null }));
      case 'recorder/statistics_during_period': { const stap = { '5minute': 3e5, hour: 36e5, day: 864e5 }[m.period], uit = {}; for (const id of m.statistic_ids) { uit[id] = []; for (let t = Math.ceil(Date.parse(m.start_time) / stap) * stap; t < Date.now(); t += stap) uit[id].push({ start: t, end: t + stap, [m.types[0]]: m.types[0] === 'change' ? 4 + Math.sin(t / 1e8) * 2 : (/ram/.test(id) ? 58 : /temp/.test(id) ? 50 : /array/.test(id) ? 10 + (t - Date.now()) / 864e5 * 0.2 : 22) + Math.sin(t / stap) * 6 }); } return uit; }
      case 'media_source/browse_media': return { children: [-3, -27].map(u => ({ title: naam(new Date(Date.now() + u * 36e5)) })) };
      case 'media_source/resolve_media': return { url: '/belfoto.jpg?authSig=x', mime_type: 'image/jpeg' };
      case 'config_entries/get': return [{ entry_id: 'hue1', domain: 'hue', title: 'Hue', state: 'loaded' }];
      default: return [];
    }
  };
  let buf = Buffer.alloc(0);
  sock.on('data', d => {
    buf = Buffer.concat([buf, d]);
    while (buf.length >= 6) {
      let len = buf[1] & 127, at = 2; if (len === 126) { len = buf.readUInt16BE(2); at = 4; }
      if (buf.length < at + 4 + len) return;
      const mask = buf.subarray(at, at + 4), data = Buffer.from(buf.subarray(at + 4, at + 4 + len)).map((b, i) => b ^ mask[i % 4]), op = buf[0] & 15; buf = buf.subarray(at + 4 + len);
      if (op === 8) return sock.end();
      if (op !== 1) continue;
      const m = JSON.parse(data.toString());
      if (m.type === 'auth') send({ type: 'auth_ok' }); else { log('HA ws ' + m.type); send({ id: m.id, type: 'result', success: true, result: antwoord(m) }); }
    }
  });
  send({ type: 'auth_required' });
}).listen(8124);
serve(6767, (q, path, query, body, json, r) => {
  if (q.headers['x-api-key'] !== 'geheim') return json({}, 401);
  if (q.method === 'PATCH') { log(`BAZARR ${q.url}`); r.statusCode = 204; return r.end(); }
  if (path === '/api/movies/wanted') return json({ data: [{ title: 'Arrival', radarrId: 4, missing_subtitles: [{ name: 'Dutch' }] }], total: 1 });
  if (path === '/api/episodes/wanted') return json({ data: [{ seriesTitle: 'Severance', episode_number: '2x04', episodeTitle: 'x', sonarrSeriesId: 1, sonarrEpisodeId: 9, missing_subtitles: [{ name: 'Dutch' }] }], total: 1 });
  json({ data: {} });
});
http.createServer((q, r) => { let t = ''; q.on('data', c => t += c); q.on('end', () => { log(`NTFY ${q.url} ${t}`); r.end('{}'); }); }).listen(8090);

const gerecht = (id, slug, name, totalTime, recipeServings) => ({ id, slug, name, image: null, totalTime, recipeServings, description: '' });
const recepten = [gerecht('r1', 'pasta-pesto', 'Pasta pesto met kip', '25 minuten', 2), gerecht('r2', 'boerenkool', 'Boerenkoolstamppot', '40 minuten', 4), gerecht('r3', 'curry', 'Rode curry met garnalen', '30 minuten', 2)];
serve(9925, (q, path, query, body, json) => {
  if (q.headers.authorization !== 'Bearer geheim') return json({ detail: 'nee' }, 401);
  if (q.method !== 'GET') { log(`MEALIE ${q.method} ${path} ${body}`); return json(path.endsWith('/url') ? 'nieuw' : {}, 201); }
  if (path === '/api/households/mealplans') return json({ items: [{ id: 1, date: query.get('start_date'), entryType: 'dinner', title: '', recipe: recepten[0] }, { id: 2, date: query.get('end_date'), entryType: 'dinner', title: 'Pizza', recipe: null }] });
  if (path === '/api/recipes') return json({ items: recepten });
  if (path.startsWith('/api/recipes/')) return json({ ...recepten[0], description: 'Snel klaar op een doordeweekse dag.', orgURL: 'https://voorbeeld.nl/pasta', recipeIngredient: [{ quantity: 200, unit: { name: 'gram' }, food: { name: 'pasta' }, display: '200 gram pasta', note: '' }, { quantity: 0, unit: null, food: null, display: '2 kipfilets, in blokjes', note: '2 kipfilets, in blokjes' }, { quantity: 0, unit: null, food: null, display: '1 el olijfolie', note: '' }], recipeInstructions: [{ title: '', text: 'Kook de pasta gaar.' }, { title: '', text: 'Bak de kip en meng alles met de pesto.' }] });
  json({ id: 'u', username: 'martijn' });
});

// Luisterboeken
const boek = (id, title, authorName, duration) => ({ id, media: { duration, metadata: { title, authorName, seriesName: '' } } });
serve(13378, (q, path, query, body, json, r) => {
  if (path === '/status') return json({ isInit: true });
  if (q.headers.authorization !== 'Bearer geheim') return json({ error: 'nee' }, 401);
  if (path === '/api/me') return json({ id: 'u', mediaProgress: [{ libraryItemId: 'b1', progress: 0.42, isFinished: false }] });
  if (path === '/api/libraries') return json({ libraries: [{ id: 'l1', name: 'Luisterboeken', mediaType: 'book' }] });
  if (path === '/api/libraries/l1/items') return json({ results: [boek('b1', 'De zwarte kat', 'Edgar Allan Poe', 2460), boek('b2', 'Max Havelaar', 'Multatuli', 39600), boek('b3', 'De reis om de wereld', 'Jules Verne', 28800)] });
  if (path.endsWith('/play')) return json({ id: 's1', currentTime: 1030, duration: 2460, displayTitle: 'De zwarte kat', displayAuthor: 'Edgar Allan Poe', chapters: [{ id: 0, start: 0, end: 900, title: 'Het huis' }, { id: 1, start: 900, end: 1800, title: 'De kat' }, { id: 2, start: 1800, end: 2460, title: 'De muur' }], audioTracks: [{ index: 1, startOffset: 0, duration: 2460, contentUrl: '/api/items/b1/file/1', mimeType: 'audio/mpeg' }] });
  if (path.startsWith('/api/session/')) { log(`ABS ${path} ${body}`); return json({}); }
  json({ error: 'niet gevonden' }, 404);
});

// Samen draait hier echt, met verzonnen gegevens. Zo klopt wat de app leest altijd met wat de server geeft.
{
  const fs = await import('node:fs'), os = await import('node:os'), pad = await import('node:path');
  const map = fs.mkdtempSync(pad.join(os.tmpdir(), 'samen-')), d = n => new Date(Date.now() + n * 864e5).toISOString().slice(0, 10);
  fs.writeFileSync(pad.join(map, 'instellingen.json'), JSON.stringify({ titel: 'Test x Test', kort: 'Test', namen: { m: 'Mo', a: 'An' }, geheim: 'g', appsleutel: 'app', buitenadres: 'https://samen.voorbeeld.nl', meldpunt: 'x', thuisnet: '192.168.2.', jellyfin: { adres: 'http://127.0.0.1:9', sleutel: 'x' }, seerr: { adres: 'http://127.0.0.1:9', sleutel: 'x' } }));
  process.env.DATA = map; process.env.TEST = '1';
  const s = await import('../server/samen/server.mjs'), h = { 'Content-Type': 'application/json', Authorization: 'Bearer app' };
  s.server.on('error', () => {}); await new Promise(k => s.server.listen(8377, k)); s.buitenserver.on('error', () => {}); s.buitenserver.listen(8378, '127.0.0.1');
  const doe = b => fetch('http://127.0.0.1:8377/api/doe', { method: 'POST', headers: h, body: JSON.stringify(b) });
  await doe({ actie: 'klus', naam: 'Planten water geven', icoon: '🪴', soort: 'elke', elke: 1, uur: 10, punten: 1 });
  await doe({ actie: 'aftellen', titel: 'Weekend weg', icoon: '🏖️', op: d(24) }); await doe({ actie: 'aftellen', titel: 'Concert', icoon: '🎸', op: d(80) });
  await doe({ actie: 'voorraadbij', naam: 'Halfvolle melk 1 l', houdbaar: d(1), plek: 'Koelkast' }); await doe({ actie: 'voorraadbij', naam: 'Tomatenblokjes', houdbaar: d(300), aantal: 4 }); await doe({ actie: 'voorraadbij', naam: 'Spaghetti 500 g' });
  await doe({ actie: 'taak', tekst: 'Verjaardagscadeau regelen', voor: '' }); await doe({ actie: 'taak', tekst: 'Band van de fiets plakken', voor: 'm', op: d(1) }); await doe({ actie: 'yahtzee', wat: 'nieuw' });
  await doe({ actie: 'kat', wat: 'bewaar', naam: 'Mies', chip: '528140000123456', geboren: '2019-05-03', ras: 'Huiskat', verzekeraar: 'Ohra', polis: '1234567' });
  { const k = s.toets.stand().katten[0]; await doe({ actie: 'kat', id: k.id, wat: 'gewicht', kilo: '4,5', op: d(-50) }); await doe({ actie: 'kat', id: k.id, wat: 'gewicht', kilo: '4,3' }); await doe({ actie: 'kat', id: k.id, wat: 'zorg', naam: 'Ontwormen', laatst: d(-80), maanden: 3 }); }
  await doe({ actie: 'dierenarts', naam: 'Dierenkliniek Voorbeeld', telefoon: '030 123 4567', tijden: 'Ma t/m vr 9.00 tot 18.00' });
  s.toets.stand().deur = { telefoons: [{ id: 'x', nr: 'n1', code: '4821', van: 'a', goed: false, op: Date.now() }], geopend: [{ op: Date.now() - 36e5, van: 'a' }] };
  s.bericht('picnic {"n":3,"totaal":9,"items":["Halfvolle melk","Bananen","Volkorenbrood"]}'); s.bericht('picnic {"n":0,"totaal":0,"items":[]}');
  await doe({ actie: 'klaar', klus: 'fontein' }); await doe({ actie: 'stappen', dagen: { [d(0)]: 6200, [d(-1)]: 9100, [d(-2)]: 12000 } });
  await fetch('http://127.0.0.1:8377/api/dagboek', { method: 'POST', headers: h, body: JSON.stringify({ punten: [[52.09, 5.12, 'Thuis', 0], [52.08, 5.17, 'Park', 3], [52.37, 4.9, 'Museum', 26]].map(([lat, lon, naam, u]) => ({ op: Date.now() - (30 - u) * 36e5, tot: Date.now() - (29 - u) * 36e5, lat, lon, naam })) }) });
}
