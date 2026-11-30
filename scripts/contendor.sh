#!/usr/bin/env bash

set -euo pipefail

NOMBRE="estado-c"
IMAGEN="python:3.12-alpine"

# Eliminar el contenedor anterior si existe
if sudo docker container inspect "$NOMBRE" >/dev/null 2>&1; then
    sudo docker rm -f "$NOMBRE"
fi

# Crear el contenedor con restricciones de seguridad
sudo docker run -d \
    --name "$NOMBRE" \
    --user 65534:65534 \
    --cap-drop ALL \
    --security-opt no-new-privileges:true \
    --read-only \
    --tmpfs /tmp:rw,noexec,nosuid,nodev,size=16m \
    --memory 128m \
    --cpus 0.50 \
    --pids-limit 20 \
    --publish 127.0.0.1:8081:8000 \
    --mount type=bind,src=/srv/estado,dst=/app,readonly \
    --workdir /app \
    "$IMAGEN" \
    python3 -m http.server 8000 --bind 0.0.0.0

echo "Contenedor $NOMBRE creado correctamente."