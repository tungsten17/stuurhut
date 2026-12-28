// Nagebootste Unraid-API voor Tests/main.swift. Vereist: npm i ws
import http from 'node:http';
import { WebSocketServer } from 'ws';
const updates = { n: 0 };
const c = { id: 'srv:1', names: ['/sonarr'], image: 'x', state: 'RUNNING', status: 'Up', autoStart: true, autoStartOrder: 0, autoStartWait: null, labels: {}, hostConfig: { networkMode: 'bridge' }, ports: [] };
const server = http.createServer((req, res) => {
  let b = ''; req.on('data', d => b += d); req.on('end', () => {
    const q = JSON.parse(b).query, key = req.headers['x-api-key'];
    const send = o => { res.setHeader('content-type', 'application/json'); res.end(JSON.stringify(o)); };
    if (q === '{ online }' && key) { console.error('SLEUTEL GELEKT IN PROBE'); process.exit(1); }
    if (key !== 'geheim') return send({ errors: [{ message: 'x', extensions: { code: 'UNAUTHENTICATED' } }], data: null });
    if (q.includes('updateContainer(')) { if (++updates.n > 1) { console.error('ACTIE HERHAALD'); process.exit(1); } return; }
    send({ data: q.startsWith('mutation') ? { docker: { stop: { id: 'srv:1' } } } : { docker: { containers: [c] } } });
  });
});
const wss = new WebSocketServer({ server, path: '/graphql' });
wss.on('connection', ws => ws.on('message', m => {
  const f = JSON.parse(m);
  if (f.type === 'connection_init') ws.send(JSON.stringify(f.payload?.['x-api-key'] === 'geheim' ? { type: 'connection_ack' } : { type: 'error' }));
  if (f.type === 'subscribe') ws.send(JSON.stringify({ id: f.id, type: 'next', payload: { data: { dockerContainerStats: { id: 'srv:1', cpuPercent: 1, memUsage: '1MiB / 2MiB', memPercent: 1, netIO: '', blockIO: '' } } } }));
}));
server.listen(Number(process.argv[2]));
