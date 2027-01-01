// Face ID in de browser (passkeys). Zonder extra pakketten: een sleutel van je telefoon, en per keer een handtekening die maar één keer geldig is.
import crypto from 'node:crypto'
const b64 = t => Buffer.from(String(t || ''), 'base64url')
const hash = t => crypto.createHash('sha256').update(t).digest()
/// Klopt het papierwerk: juiste soort, juiste vraag, juiste website, en heeft de telefoon echt Face ID of de toegangscode gevraagd?
function papieren({ client, gegevens }, soort, vraag, host) {
  let c; try { c = JSON.parse(b64(client).toString()) } catch { return null }
  const g = b64(gegevens)
  if (!vraag || c.type !== soort || c.challenge !== vraag || c.origin !== `https://${host}` || c.crossOrigin === true) return null
  if (g.length < 37 || !crypto.timingSafeEqual(g.subarray(0, 32), hash(host)) || (g[32] & 5) !== 5) return null
  return g
}
export function nieuw(b, vraag, host) {
  const g = papieren(b, 'webauthn.create', vraag, host); if (!g || !(g[32] & 64) || !/^[\w-]{16,700}$/.test(b.id || '')) return null
  const n = g.readUInt16BE(53); if (g.subarray(55, 55 + n).toString('base64url') !== b.id) return null
  try { const k = crypto.createPublicKey({ key: b64(b.sleutel), format: 'der', type: 'spki' }); return k.asymmetricKeyDetails?.namedCurve === 'prime256v1' ? { id: b.id, sleutel: k.export({ format: 'der', type: 'spki' }).toString('base64url'), host } : null } catch { return null }
}
/// Een telefoon zonder Face ID: een sleutel die de browser van die telefoon niet uit handen geeft. Alleen als Martijn dat aanzet.
const regel = (soort, vraag, host) => Buffer.from(`${soort}|${vraag}|${host}`)
export function losNieuw(b, vraag, host) {
  try { if (!vraag) return null; const ruw = b64(b.sleutel), k = crypto.createPublicKey({ key: ruw, format: 'der', type: 'spki' }); if (k.asymmetricKeyDetails?.namedCurve !== 'prime256v1' || !crypto.verify('sha256', regel('telefoon', vraag, host), { key: k, dsaEncoding: 'ieee-p1363' }, b64(b.hand))) return null; const spki = k.export({ format: 'der', type: 'spki' }); return { id: 'los-' + hash(spki).toString('base64url'), sleutel: spki.toString('base64url'), host, los: true } } catch { return null }
}
export function losKlopt(b, bekend, vraag) { try { return !!vraag && bekend.los === true && crypto.verify('sha256', regel('open', vraag, bekend.host), { key: crypto.createPublicKey({ key: b64(bekend.sleutel), format: 'der', type: 'spki' }), dsaEncoding: 'ieee-p1363' }, b64(b.hand)) } catch { return false } }
export function klopt(b, bekend, vraag) {
  const g = papieren(b, 'webauthn.get', vraag, bekend.host); if (!g) return false
  try { return crypto.verify('sha256', Buffer.concat([g, hash(b64(b.client))]), crypto.createPublicKey({ key: b64(bekend.sleutel), format: 'der', type: 'spki' }), b64(b.hand)) } catch { return false }
}
