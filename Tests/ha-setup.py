"""Zet een lege Home Assistant op voor de tests en schrijft een token naar het opgegeven bestand."""
import json, sys, time, urllib.request, urllib.parse
base, out = sys.argv[1], sys.argv[2]
def call(path, data=None, token=None, form=False):
    body = None if data is None else (urllib.parse.urlencode(data) if form else json.dumps(data)).encode()
    headers = {"Content-Type": "application/x-www-form-urlencoded" if form else "application/json"}
    if token: headers["Authorization"] = "Bearer " + token
    with urllib.request.urlopen(urllib.request.Request(base + path, body, headers), timeout=30) as r: return json.loads(r.read() or b"null")
for _ in range(120):
    try: call("/api/onboarding"); break
    except Exception: time.sleep(2)
client = base + "/"
code = call("/api/onboarding/users", {"client_id": client, "name": "Test", "username": "test", "password": "test-only", "language": "nl"})["auth_code"]
token = call("/auth/token", {"grant_type": "authorization_code", "code": code, "client_id": client}, form=True)["access_token"]
for step, data in [("core_config", {}), ("analytics", {}), ("integration", {"client_id": client, "redirect_uri": client})]:
    call("/api/onboarding/" + step, data, token)
open(out, "w").write(token)
