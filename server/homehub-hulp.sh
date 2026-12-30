#!/bin/bash
# Let op: de versie op de server loopt voor. Die verwerkt ook reservekopie, treinstoringen en regen.
# HomeHub-hulp: verzamelt gegevens die de app niet zelf kan ophalen, en voert een paar vaste opdrachten uit.
# De app leest /var/log/homehub.json via de Unraid-API. Sleutels blijven op de server en komen nooit in dat bestand.
# Weghalen: rm -r /boot/config/plugins/homehub /boot/config/plugins/dynamix/homehub.cron && update_cron
set -u
export LC_ALL=C
UIT=/var/log/homehub.json
MAP=/mnt/user/appdata/homehub
VAST=$MAP/stand
INST=/boot/config/plugins/homehub/instellingen
APPS=/mnt/user/appdata
ONDERWERP=http://127.0.0.1:8090/homehub-opdracht
MELDPUNT=""
[ -f "$INST" ] && . "$INST"
[ -d /mnt/user/appdata ] || exit 0
exec 9>/var/run/homehub-hulp.lock; flock -n 9 || exit 0
mkdir -p "$VAST"
NU=$(date +%s)

lees() { if [ -s "$VAST/$1.json" ] && jq -e . "$VAST/$1.json" >/dev/null 2>&1; then cat "$VAST/$1.json"; else echo "$2"; fi; }
bewaar() { local t; t=$(cat); if [ -n "$t" ] && echo "$t" | jq -e . >/dev/null 2>&1; then echo "$t" > "$VAST/$1.nieuw" && mv "$VAST/$1.nieuw" "$VAST/$1.json"; fi; }
oud() { local f=$VAST/$1.json; [ ! -s "$f" ] || [ $((NU - $(stat -c %Y "$f"))) -ge "$2" ]; }
# soort, titel, bericht, link
meld() {
  [ -n "$MELDPUNT" ] || return 0
  jq -nc --arg s "$1" --arg t "$2" --arg b "$3" --arg l "$4" '{soort:$s,titel:$t,bericht:$b,link:$l}' |
    curl -s -m 10 -o /dev/null -H 'Content-Type: application/json' -d @- "$MELDPUNT"
}
schrijf() {
  jq -nc --argjson op "$(date +%s)" --slurpfile a <(lees mappen '{}') --slurpfile b <(lees apps '{}') --slurpfile c <(lees snelheid '[]') \
    --slurpfile d <(lees vast '[]') --slurpfile e <(lees uitval '{}') --slurpfile f <(lees backup '{}') \
    '{op:$op,mappen:$a[0],apps:$b[0],snelheid:$c[0],vast:$d[0],uitval:($e[0].lijst // []),backup:$f[0]}' > "$UIT.nieuw" && mv "$UIT.nieuw" "$UIT"
}

mappen() {
  { du -B1 --max-depth=2 /mnt/user/* 2>/dev/null | awk -F'\t' '$1>1000000{print}' | sort -rn | head -150; } |
    jq -Rnc --argjson op "$NU" '{op:$op,lijst:[inputs|split("\t")|{pad:.[1],bytes:(.[0]|tonumber)}]}' | bewaar mappen
}

# Onthoudt per container welke versies er gedraaid hebben, om er later een terug te kunnen zetten.
versies() {
  local rijen
  rijen=$(for id in $(docker ps -aq); do
    docker inspect "$id" --format '{{.Name}}{{"\t"}}{{.Config.Image}}{{"\t"}}{{.Image}}' | while IFS=$'\t' read -r naam beeld img; do
      docker image inspect "$img" --format '{{range .RepoDigests}}{{.}} {{end}}{{"\t"}}{{index .Config.Labels "org.opencontainers.image.version"}}' 2>/dev/null | while IFS=$'\t' read -r digests v; do
        [ "$v" = "<no value>" ] && v=""
        printf '%s\t%s\t%s\t%s\n' "${naam#/}" "$beeld" "$(echo "$digests" | awk '{print $1}')" "$v"
      done
    done
  done)
  local sjablonen
  sjablonen=$(for f in /boot/config/plugins/dockerMan/templates-user/*.xml; do printf '%s\t%s\n' "$(grep -oPm1 '(?<=<Name>)[^<]+' "$f")" "$f"; done | jq -Rnc '[inputs|split("\t")|{key:.[0],value:.[1]}]|from_entries')
  echo "$rijen" | jq -Rnc --argjson nu "$NU" --argjson s "$sjablonen" --slurpfile o <(lees apps '{}') '
    reduce (inputs|split("\t")|select(length>=3 and .[2]!="")) as $r ({}; . + {($r[0]): (
      ($o[0][$r[0]] // {versies:[]}) as $was
      | {sjabloon: ($s[$r[0]] // null),
         beeld: (if ($r[1]|contains("@")) then ($was.beeld // $r[1]) else $r[1] end),
         versies: (if ($was.versies[0].digest // "") == $r[2] then $was.versies
                   else ([{digest:$r[2],versie:($r[3] // ""),sinds:$nu}] + ($was.versies | map(select(.digest != $r[2]))))[:6] end)})})' | bewaar apps
}

sleutel() { grep -oPm1 '(?<=<ApiKey>)[^<]+' "$APPS/$1/config.xml" 2>/dev/null; }
poort() { [ "$1" = sonarr ] && echo 8989 || echo 7878; }
vraag() { curl -s -m 20 -H "X-Api-Key: $(sleutel "$1")" "http://127.0.0.1:$(poort "$1")/api/v3/$2"; }

downloads() {
  local alles="[]" rij app
  for app in sonarr radarr; do
    [ -n "$(sleutel $app)" ] || continue
    rij=$(vraag $app 'queue?pageSize=200&includeSeries=true&includeEpisode=true&includeMovie=true')
    # Geen antwoord: laat de oude stand staan.
    echo "$rij" | jq -e .records >/dev/null 2>&1 || return 0
    alles=$(jq -nc --argjson a "$alles" --argjson r "$rij" --arg app $app '$a + [$r.records[]
      | select((.trackedDownloadStatus // "") | IN("warning","error")) // select((.status // "") | IN("warning","failed"))
      | {sleutel:"\($app)-\(.id)",app:$app,id,titel:(.movie.title // .series.title // .title // "Onbekend"),
         reden:((.errorMessage // "") as $e | if $e != "" then $e else ([.statusMessages[]?.messages[]?][0] // "") end)}]')
  done
  jq -nc --argjson n "$alles" --argjson nu "$NU" --slurpfile o <(lees vast '[]') '
    [$n[] | . as $x | ([$o[0][]|select(.sleutel==$x.sleutel)][0]) as $w | $x + {sinds:($w.sinds // $nu),gemeld:($w.gemeld // false)}]' > "$VAST/vast.tmp"
  # Pas na twee uur vastzitten is het de moeite van een melding waard.
  local nieuw
  nieuw=$(jq -r --argjson nu "$NU" '[.[]|select((.gemeld|not) and ($nu-.sinds)>=7200)|.titel]|unique|join(", ")' "$VAST/vast.tmp")
  if [ -n "$nieuw" ]; then meld media "Download zit vast" "$nieuw komt niet verder. Tik om een andere te zoeken." "homehub://downloads"; fi
  jq -c --argjson nu "$NU" '[.[]|if ($nu-.sinds)>=7200 then .gemeld=true else . end]' "$VAST/vast.tmp" | bewaar vast
}

klaar() {
  local vanaf rij app tekst
  if [ ! -s "$VAST/klaar_sinds" ]; then date -u +%FT%TZ > "$VAST/klaar_sinds"; return; fi
  vanaf=$(cat "$VAST/klaar_sinds")
  local tot; tot=$(date -u +%FT%TZ)
  local series films
  series=$(vraag sonarr "history/since?date=$vanaf&eventType=downloadFolderImported&includeSeries=true&includeEpisode=true")
  films=$(vraag radarr "history/since?date=$vanaf&eventType=downloadFolderImported&includeMovie=true")
  echo "$series$films" | jq -se 'length==2 and all(.[];type=="array")' >/dev/null 2>&1 || return 0
  echo "$tot" > "$VAST/klaar_sinds"
  tekst=$(jq -nr --argjson s "$series" --argjson f "$films" '
    ([$s[]|{t:.series.title,s:.episode.seasonNumber,e:.episode.episodeNumber}]|unique|group_by(.t)|map(if length==1 then "\(.[0].t) seizoen \(.[0].s), aflevering \(.[0].e)" else "\(.[0].t) (\(length) afleveringen)" end))
    + ([$f[]|.movie.title]|unique)|map(select(.!=null))|.[]')
  [ -z "$tekst" ] || echo "$tekst" | while read -r t; do meld media "Klaar om te kijken" "$t" "homehub://kijken"; done
}

internet() {
  local ok=0
  curl -s -m 6 -o /dev/null https://1.1.1.1/cdn-cgi/trace && ok=1
  [ $ok = 0 ] && curl -s -m 6 -o /dev/null https://www.google.com/generate_204 && ok=1
  local sinds; sinds=$(lees uitval '{}' | jq -r '.sinds // 0')
  if [ $ok = 0 ]; then
    [ "$sinds" = 0 ] && lees uitval '{}' | jq -c --argjson n "$NU" '.sinds=$n' | bewaar uitval
  elif [ "$sinds" != 0 ]; then
    local duur=$((NU - sinds))
    lees uitval '{}' | jq -c --argjson a "$sinds" --argjson b "$NU" '{lijst:([{van:$a,tot:$b}] + (.lijst // []))[:30]}' | bewaar uitval
    # Eén gemiste meting is geen storing.
    if [ $duur -ge 240 ]; then meld huis "Internet werkt weer" "Je internet thuis lag er $((duur / 60)) minuten uit, vanaf $(TZ=Europe/Amsterdam date -d @$sinds +%H:%M)." "homehub://snelheid"; fi
  fi
}

snelheid() {
  local ping down up
  ping=$(curl -s -m 10 -o /dev/null -w '%{time_connect} %{time_namelookup}' https://speed.cloudflare.com/__down?bytes=0 | awk '{printf "%.0f",($1-$2)*1000}')
  down=$(curl -s -m 25 -o /dev/null -w '%{speed_download}' 'https://speed.cloudflare.com/__down?bytes=90000000')
  up=$(head -c 25000000 /dev/zero | curl -s -m 25 -o /dev/null -w '%{speed_upload}' -H 'Content-Type: application/octet-stream' --data-binary @- 'https://speed.cloudflare.com/__up')
  jq -nc --arg p "${ping:-0}" --arg d "${down:-0}" --arg u "${up:-0}" --argjson nu "$(date +%s)" --slurpfile o <(lees snelheid '[]') '
    ($d|tonumber) as $dn | if $dn < 10000 then $o[0] else ([{op:$nu,down:($dn*8/1e6),up:(($u|tonumber)*8/1e6),ping:($p|tonumber)}] + $o[0])[:200] end' | bewaar snelheid
}

backup() {
  local script=/boot/config/plugins/gdrive-backup/gdrive-backup.sh
  [ -f $script ] || { meld server "Back-up kan niet" "Het back-upscript staat niet op je server." "homehub://start"; return; }
  if pgrep -f gdrive-backup.sh >/dev/null; then return; fi
  jq -nc --argjson n "$NU" '{bezig:true,gestart:$n}' | bewaar backup; schrijf
  local goed=true; bash $script >/dev/null 2>&1 || goed=false
  jq -nc --argjson a "$NU" --argjson b "$(date +%s)" --argjson g $goed '{bezig:false,gestart:$a,klaar:$b,gelukt:$g}' | bewaar backup
  local min=$(( ($(date +%s) - NU) / 60 ))
  if $goed; then meld server "Back-up gelukt" "Alles staat versleuteld op Google Drive. Het duurde $min minuten." "homehub://start"
  else meld server "Back-up niet helemaal gelukt" "Kijk in HomeHub bij Beheer, Logboeken, gdrive-backup.log." "homehub://start"; fi
}

# Alleen deze vaste woorden doen iets; al het andere wordt genegeerd.
opdrachten() {
  local vorige; vorige=$(cat "$VAST/opdracht_id" 2>/dev/null || echo 10m)
  local rijen; rijen=$(curl -s -m 8 "$ONDERWERP/json?poll=1&since=$vorige") || return 0
  [ -n "$rijen" ] || return 0
  echo "$rijen" | jq -r 'select(.event=="message")|.id' | tail -1 > "$VAST/opdracht_id.nieuw"
  [ -s "$VAST/opdracht_id.nieuw" ] && mv "$VAST/opdracht_id.nieuw" "$VAST/opdracht_id"
  local w; for w in $(echo "$rijen" | jq -r 'select(.event=="message")|.message' | sort -u); do
    case "$w" in
      backup) backup ;;
      snelheid) snelheid ;;
      mappen) mappen ;;
      versies) versies ;;
    esac
  done
}

opdrachten
internet
downloads
klaar
if oud apps 3600; then versies; fi
if oud mappen 43200; then mappen; fi
if oud snelheid 28800; then snelheid; fi
schrijf
