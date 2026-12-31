#!/bin/bash
# Beantwoordt voor Samen de vraag: zit het toestel dat via Tailscale kijkt nu op de wifi thuis?
# Start elke minuut via cron. Vraagt Tailscale alleen iets als er een film speelt.
exec 9>/var/run/samen-thuis.lock; flock -n 9 || exit 0
D=/mnt/user/appdata/samen/data; NET=$(jq -r '.thuisnet // empty' "$D/instellingen.json"); [ -n "$NET" ] || exit 0
E=$(($(date +%s) + 57))
while [ "$(date +%s)" -lt "$E" ]; do
  if [ -e "$D/vraag-thuis" ] && [ $(($(date +%s) - $(stat -c %Y "$D/vraag-thuis"))) -lt 15 ]; then
    # Thuis als er een actief toestel op het eigen netwerk zit, en geen enkel actief toestel ergens anders.
    tailscale status --json 2>/dev/null | jq -c --arg n "$NET" '[.Peer[]?|select(.Online and .Active and (.CurAddr // "") != "")|.CurAddr|startswith($n)] as $l | {op:(now|floor),thuis:(($l|length)>0 and ($l|all))}' > "$D/thuis.nieuw" && chown 99:100 "$D/thuis.nieuw" && chmod 600 "$D/thuis.nieuw" && mv "$D/thuis.nieuw" "$D/thuis.json"
  fi
  sleep 4
done
