#!/usr/bin/env bash
# respaldo.sh — instantáneas por fecha de /srv/proyecto y /srv/estado
set -euo pipefail

DESTINO=/srv/respaldos
FECHA=$(date +%Y-%m-%d_%H%M%S)
ULTIMO="$DESTINO/ultimo"
CONSERVAR=7

opciones=(-aAX --delete)
if [[ -d $ULTIMO ]]; then
  opciones+=(--link-dest="$ULTIMO")
fi

mkdir -p "$DESTINO/$FECHA"
rsync "${opciones[@]}" /srv/proyecto /srv/estado "$DESTINO/$FECHA/"
ln -sfn "$FECHA" "$ULTIMO"

find "$DESTINO" -mindepth 1 -maxdepth 1 -type d -name '20*' | sort | head -n -"$CONSERVAR" | xargs -r rm -rf

echo "Respaldo $FECHA listo"