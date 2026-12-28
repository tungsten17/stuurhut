// Nagebootste Unraid-server voor de schermtest. Logt acties naar demo.log.
import http from 'node:http';
import { appendFileSync } from 'node:fs';
const port = Number(process.argv[2] ?? 18080), log = l => appendFileSync('demo.log', l + '\n');
const label = p => p ? { 'net.unraid.docker.webui': `http://[IP]:[PORT:${p}]` } : {};
const names = [['sonarr', 8989], ['seerr', 5055], ['scrutiny', 8080, 8082], ['Redis', 0, 6379], ['radarr', 7878], ['qbittorrent', 8080, null, 'container:id-gluetun'], ['prowlarr', 9696], ['jellyfin', 8096], ['homepage', 3000, 3001], ['gluetun', 0, 8080], ['bazarr', 6767], ['wa-qr', 0], ['paperless-ngx', 8000], ['Paperless-AI', 3000], ['flaresolverr', 8191], ['turing-monitor', 0], ['labelprint', 0, 9180]];
const containers = names.map(([n, ui, pub = ui, mode = 'bridge'], i) => ({ id: `srv:id-${n}`, names: ['/' + n], image: `ghcr.io/linuxserver/${n}:latest`, state: n === 'wa-qr' ? 'EXITED' : 'RUNNING', status: n === 'wa-qr' ? 'Exited (137) 2 hours ago' : 'Up 39 hours', autoStart: n !== 'wa-qr', autoStartOrder: i, autoStartWait: null, labels: label(ui), hostConfig: { networkMode: mode }, ports: pub ? [{ ip: '0.0.0.0', privatePort: ui || pub, publicPort: pub, type: 'TCP' }] : [] }));
const disk = (id, name, size, used, o = {}) => ({ id, name, device: 'sda', size, status: 'DISK_OK', temp: 40, numErrors: 0, fsSize: String(size), fsFree: size - used, fsUsed: used, ...o });
const sensor = (id, value) => ({ id, name: id, type: 'CUSTOM', current: { value, unit: 'CELSIUS', status: 'NORMAL' } });
const answers = {
  System: () => ({ info: { os: { distro: 'Unraid OS', release: '7.4', kernel: '6.18', hostname: 'test', uptime: new Date(Date.now() - 5.9 * 864e5).toISOString() }, cpu: { brand: 'AMD', cores: 4, threads: 4 }, versions: { core: { unraid: '7.4.1', api: '4.37.12' } } } }),
  Metrics: () => ({ metrics: { cpu: { percentTotal: 20 + Math.random() * 30, cpus: [] }, memory: { total: 15655000000, used: 9000000000, available: '6600000000', percentTotal: 57.8 }, network: [{ name: 'br0', operstate: 'up', rxSec: 2332000, txSec: 446000 }] } }),
  Temperature: () => ({ metrics: { temperature: { sensors: [sensor('fam15h_power:power1', 10), sensor('k10temp-pci-00c3', 49.6)] } } }),
  Containers: () => ({ docker: { containers } }),
  ContainerExtras: () => ({ docker: { containers: containers.map(c => ({ id: c.id, iconUrl: null, webUiUrl: null, shell: 'sh' })) } }),
  ContainerUpdates: () => ({ docker: { containerUpdateStatuses: names.map(([name]) => ({ name, updateStatus: ['sonarr', 'gluetun'].includes(name) ? 'UPDATE_AVAILABLE' : 'UP_TO_DATE' })) } }),
  ContainerLogs: () => ({ docker: { logs: { lines: Array.from({ length: 80 }, (_, i) => ({ timestamp: '', message: `\u001b[32m[Info]\u001b[0m RssSyncService: regel ${i + 1}, 100 releases verwerkt` })) } } }),
  ContainerDetails: () => ({ docker: { container: { id: 'x', command: '/init', created: 1, mounts: [{ Source: '/mnt/user/appdata/gluetun', Destination: '/gluetun' }] } } }),
  VMs: () => ({ vms: { domains: [{ id: 'srv:vm', name: 'Home Assistant', state: 'RUNNING' }] } }),
  ArrayStatus: () => ({ array: { state: 'STARTED', capacity: { kilobytes: { free: '796120000', used: '156220000', total: '952340000' } }, parityCheckStatus: { status: 'NEVER_RUN', progress: null, speed: null, errors: null, running: false, paused: false }, boot: disk('b', 'flash', 31000000, 1200000, { temp: null }), parities: [], disks: [disk('d', 'disk1', 937000000, 156220000)], caches: [disk('c', 'cache', 976000000, 810000000)] } }),
  Shares: () => ({ shares: ['appdata', 'data', 'domains', 'isos'].map(n => ({ id: n, name: n, comment: '', free: 796120000, used: 0 })) }),
  NotificationCount: () => ({ notifications: { overview: { unread: { info: 1, warning: 1, alert: 0, total: 2 } } } }),
  Notifications: () => ({ notifications: { list: [{ id: '1', title: 'Docker', subject: 'Update beschikbaar voor sonarr', description: 'Er staat een nieuwe versie klaar.', importance: 'INFO', timestamp: null, formattedTimestamp: '28-12-2026 09:12' }, { id: '2', title: 'Schijf', subject: 'cache is 83% vol', description: 'Pool nadert de limiet.', importance: 'WARNING', timestamp: null, formattedTimestamp: '27-12-2026 22:40' }] } }),
  LogFiles: () => ({ logFiles: [{ name: 'syslog', path: '/var/log/syslog', size: 120000, modifiedAt: '' }] }),
};
const page = b => `<!doctype html><meta name=viewport content="width=device-width"><body style="font:16px monospace;background:#111;color:#ddd;padding:16px">${b}</body>`;
http.createServer((q, r) => {
  let b = ''; q.on('data', d => b += d); q.on('end', () => {
    const html = s => { r.setHeader('content-type', 'text/html'); r.end(page(s)); };
    const path = q.url.split('?')[0];
    if (path === '/graphql') {
      r.setHeader('content-type', 'application/json');
      if (!b) { r.statusCode = 400; return r.end('{}'); }
      const { query } = JSON.parse(b), name = query.match(/^\w+ (\w+)/)?.[1];
      if (q.headers['x-api-key'] !== 'geheim' || !answers[name]) return r.end('{"errors":[{"message":"x","extensions":{"code":"UNAUTHENTICATED"}}],"data":null}');
      return r.end(JSON.stringify({ data: answers[name]() }));
    }
    if (path === '/login') { log('LOGIN ' + q.method); if (q.method === 'POST') { r.setHeader('set-cookie', 'in=1; path=/'); r.statusCode = 302; r.setHeader('location', '/Main'); return r.end(); } return html('<form method=post>Inloggen<input name=password></form><script>setTimeout(()=>document.forms[0].submit(),2500)</script>'); }
    if (!/in=1/.test(q.headers.cookie ?? '') && path !== '/') { r.statusCode = 302; r.setHeader('location', '/login'); return r.end(); }
    if (path.startsWith('/webGui') || path.startsWith('/webterminal')) log(`${q.method} ${q.url} ${b}`);
    if (path.endsWith('OpenTerminal.php')) return r.end('');
    if (path === '/webterminal/ttyd/') return html('root@server:~# <span id=o></span><script>window.term={input:s=>o.textContent+=escape(s),focus(){}}</script>');
    if (path.endsWith('Boot.php')) return html('<h2>Reboot - server</h2>System is going down... <script>setTimeout(()=>location="/Main",3000)</script>');
    html(path === '/' ? 'Sonarr testpagina' : 'Unraid Main<script>var csrf_token="tok";function openTerminal(){}</script>');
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
  if (!/SID=abc/.test(q.headers.cookie ?? '')) { r.statusCode = 403; return r.end('Forbidden'); }
  if (path.endsWith('/info') && path.includes('transfer')) return json({ dl_info_speed: 12400000, up_info_speed: 830000, connection_status: 'connected' });
  if (path.endsWith('speedLimitsMode')) return r.end('0');
  if (path.endsWith('categories')) return json({ tv: {}, films: {} });
  json([t('Severance.S02E04.1080p.WEB.H264', 'downloading', 0.62, { dlspeed: 9100000, eta: 420 }), t('Ubuntu 26.04 LTS desktop amd64.iso', 'stalledDL', 0.18), t('Arrival.2016.2160p.UHD.BluRay', 'stalledUP', 1, { upspeed: 830000 }), t('Big Buck Bunny 4K', 'stoppedDL', 0.4), t('Sintel.2010', 'missingFiles', 0.9)]);
});
serve(8000, (q, path, query, body, json) => {
  if (q.headers.authorization !== 'Token geheim') return json({ detail: 'nee' }, 401);
  if (q.method === 'POST') { log('PAPERLESS upload'); return json('taak'); }
  json({ count: 3, results: [{ id: 1, title: 'Energierekening december', created: '2026-12-18' }, { id: 2, title: 'Polis zorgverzekering 2027', created: '2026-12-02' }, { id: 3, title: 'Garantiebewijs wasmachine', created: '2026-11-21' }] });
});
serve(9180, (q, path, query, body, json, r) => { r.setHeader('content-type', 'text/html'); r.end(page('Label printen')); });
