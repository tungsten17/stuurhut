#!/bin/bash
# Maakt de webapp Samen bereikbaar op een eigen adres, via een Cloudflare-tunnel. Je router blijft dicht.
# 1: samen-buiten.sh inloggen   geeft een link waarmee je zelf toestemming geeft
# 2: samen-buiten.sh maken samen.jouwdomein.nl
# Weghalen: docker rm -f cloudflared-samen, en de tunnel verwijderen bij Cloudflare
set -eu; M=/mnt/user/appdata/cloudflared-samen; B=cloudflare/cloudflared:latest; mkdir -p "$M"; chown 65532:65532 "$M"; chmod 700 "$M"
cf() { docker run --rm -v "$M:/home/nonroot/.cloudflared" "$B" tunnel "$@"; }
case "${1:-}" in
inloggen)
  docker rm -f cloudflared-inloggen >/dev/null 2>&1 || true
  docker run -d --name cloudflared-inloggen -v "$M:/home/nonroot/.cloudflared" "$B" tunnel login >/dev/null; sleep 6
  docker logs cloudflared-inloggen 2>&1 | grep -oE 'https://dash.cloudflare.com/argotunnel[^ ]*' | head -1;;
maken)
  N=$2; [[ $N =~ ^[a-z0-9.-]+$ ]] || exit 1; [ -s "$M/cert.pem" ] || { echo "Log eerst in."; exit 1; }
  ls "$M"/*.json >/dev/null 2>&1 || cf create samen
  ID=$(basename "$(ls "$M"/*.json | head -1)" .json); cf route dns samen "$N"
  printf 'tunnel: %s\ncredentials-file: /home/nonroot/.cloudflared/%s.json\ningress:\n  - hostname: %s\n    service: http://127.0.0.1:8378\n  - service: http_status:404\n' "$ID" "$ID" "$N" > "$M/config.yml"
  chown 65532:65532 "$M"/*; chmod 600 "$M"/*; cf ingress validate
  docker rm -f cloudflared-inloggen >/dev/null 2>&1 || true
  # Deze sleutel mag het hele domein aanpassen en is hierna niet meer nodig.
  rm -f "$M/cert.pem"
  php -r '$_SERVER["DOCUMENT_ROOT"]="/usr/local/emhttp"; require_once "/usr/local/emhttp/plugins/dynamix.docker.manager/include/DockerClient.php"; require_once "/usr/local/emhttp/plugins/dynamix.docker.manager/include/Helpers.php"; [$c]=xmlToCommand("/boot/config/plugins/dockerMan/templates-user/my-cloudflared-samen.xml",false); echo $c;' | sed 's#docker create#docker run -d#' > /tmp/cfs; docker rm -f cloudflared-samen >/dev/null 2>&1 || true; bash /tmp/cfs; rm -f /tmp/cfs
  grep -qx cloudflared-samen /var/lib/docker/unraid-autostart || echo cloudflared-samen >> /var/lib/docker/unraid-autostart
  sleep 6; docker logs --tail 5 cloudflared-samen 2>&1;;
*) sed -n 2,5p "$0";;
esac
