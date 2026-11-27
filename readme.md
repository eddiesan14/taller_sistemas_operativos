# Proyecto: Mi servidor en producción

## 1. Información general

**nombres: eddiesantigo quintero,juan esteban perez**
**Servidor:** srv-quintero  
**Sistema operativo:** Ubuntu Server 26.04  
**Usuario administrativo:** vboxuser  
**Dirección IP:** 192.168.40.45  
**Acceso remoto:** SSH, puerto 22  

Este proyecto implementa un servidor Linux con usuarios y permisos diferenciados, servicios administrados por systemd, almacenamiento LVM, respaldos automáticos, un contenedor Docker aislado y medidas de endurecimiento de seguridad.

## 2. Estructura del proyecto

```text
proyecto-servidor/
├── README.md
├── scripts/
│   ├── contenedor.sh
│   └── respaldo.sh
├── evidencias/
│   ├── lynis-baseline-report.dat
│   └── lynis-final-report.dat
└── configuraciones/
    ├── estado.service
    ├── respaldo.service
    ├── respaldo.timer
    ├── respaldos-fstab.txt
    └── 00-hardening.conf
```

## 3. Usuarios, grupos y permisos

Se configuraron usuarios individuales para separar las funciones del servidor.

| Usuario | Grupo adicional | Función |
|---|---|---|
| vboxuser | sudo, docker, adm, entre otros | Administración |
| carla | auditoria | Auditoría |
| beto | Ninguno | Usuario estándar |
| elena | finanzas | Finanzas |

Se crearon los grupos `auditoria` y `finanzas` para controlar el acceso a los recursos compartidos.

### Permisos sudo personalizados

Se configuraron permisos específicos para limitar las operaciones administrativas:

- El usuario `beto` puede ejecutar como root únicamente el reinicio del servicio SSH mediante `/usr/bin/systemctl restart ssh`.
- El grupo `finanzas` puede consultar los registros del servicio SSH mediante `/usr/bin/journalctl -u ssh --no-pager`.

Comprobar los permisos:

```bash
sudo -l -U beto
sudo -l -U elena
sudo visudo -c
```

### Directorios compartidos y ACL

Se configuraron los directorios:

```text
/srv/proyecto
/srv/proyecto/codigo
```

Ambos utilizan:

- Propietario: `root`.
- Grupo: `finanzas`.
- Permisos: `2770`.
- Bit SGID para heredar el grupo del directorio.
- ACL para permitir que el grupo `auditoria` consulte los archivos.

La ACL predeterminada de los directorios permite que los archivos y subdirectorios nuevos hereden los permisos correspondientes.

Consultar los permisos:

```bash
ls -ld /srv/proyecto /srv/proyecto/codigo
getfacl -p /srv/proyecto
getfacl -p /srv/proyecto/codigo
```

Comprobar los grupos y usuarios:

```bash
getent group
id carla
id beto
id elena
```

### Archivos SUID

Se revisaron los archivos que tienen activo el bit SUID:

```bash
sudo find / -xdev -perm -4000 -type f 2>/dev/null
```

Se identificó `/usr/libexec/pam-tmpdir/pam-tmpdir-helper`, perteneciente al paquete `libpam-tmpdir`.

Este ejecutable utiliza SUID para realizar las operaciones necesarias para crear directorios temporales privados por usuario. Su presencia se documenta como parte de la revisión de seguridad; no se eliminó porque pertenece a un paquete del sistema.

### Consideración de seguridad

El usuario administrativo `vboxuser` pertenece al grupo `docker`. El acceso al daemon de Docker puede permitir obtener privilegios equivalentes a root sobre el host.

## 4. Servicio de estado

Se implementó un servidor HTTP con Python, administrado por systemd.

**Archivo HTML:** `/srv/estado/index.html`  
**Puerto:** 8080  
**Unidad:** `estado.service`

Características:

- Inicio automático con el sistema.
- Reinicio automático ante fallos.
- Usuario dinámico sin privilegios administrativos.
- Límite de memoria de 100 MB.
- Máximo de 20 tareas.
- Restricciones del sistema de archivos.
- Protección de dispositivos, kernel y espacios de nombres.
- Eliminación de capabilities.
- Restricciones de llamadas al sistema.

El servicio utiliza `DynamicUser=true`, por lo que systemd administra un usuario dinámico para ejecutarlo sin privilegios administrativos.

### Comprobaciones

Consultar el estado:

```bash
sudo systemctl status estado.service
```

Comprobar el inicio automático:

```bash
systemctl is-enabled estado.service
```

Consultar la página:

```bash
curl http://127.0.0.1:8080
```

Consultar los límites:

```bash
systemctl show estado.service \
-p User -p DynamicUser -p MemoryMax -p TasksMax -p Restart
```

Comprobar la protección de systemd:

```bash
sudo systemd-analyze security estado.service --no-pager
```

El resultado de exposición de seguridad comprobado fue **2.8**, inferior al límite solicitado de 7.

### Prueba de recuperación ante fallos

Se comprobó que systemd reinicia el servicio cuando el proceso termina inesperadamente:

```bash
sudo systemctl kill -s KILL estado.service
sleep 6
sudo systemctl status estado.service
curl http://127.0.0.1:8080
```

Se verificó que el servicio volviera a ejecutarse después de recibir la señal `KILL`.

## 5. Almacenamiento LVM

Se configuró LVM para administrar el almacenamiento destinado a los respaldos.

**Grupo de volúmenes:** `datos`  
**Volumen lógico:** `respaldos`  
**Punto de montaje:** `/srv/respaldos`  
**Tamaño aproximado del volumen lógico:** 3 GB  
**Sistema de archivos:** ext4

### Configuración física

El grupo de volúmenes `datos` está compuesto por dos volúmenes físicos:

- `/dev/sdb1`: aproximadamente 5 GB.
- `/dev/sdc`: aproximadamente 5 GB.

El volumen lógico `respaldos` tiene un tamaño de 3 GB.

LVM permite agrupar el espacio de ambos dispositivos, pero esta configuración no constituye una copia redundante ni protege por sí sola frente al fallo de uno de los discos.

### Montaje permanente

La configuración de montaje se encuentra en `/etc/fstab`:

```fstab
UUID=b995569f-e790-4a89-ad56-88ed77b44d53 /srv/respaldos ext4 defaults,nodev,nosuid,noexec 0 2
```

Se utilizan las siguientes opciones:

- `nodev`: impide utilizar archivos de dispositivo en el volumen.
- `nosuid`: evita aplicar privilegios SUID y SGID desde el volumen.
- `noexec`: impide ejecutar directamente programas desde el volumen.

### Comprobaciones

```bash
sudo pvs
sudo vgs
sudo lvs
lsblk
df -h /srv/respaldos
findmnt /srv/respaldos
```

## 6. Sistema de respaldos automáticos

Se creó un script de respaldo en:

```text
/usr/local/sbin/respaldo.sh
```

La copia del script incluida en el proyecto se encuentra en:

```text
scripts/respaldo.sh
```

Ambos archivos se comprobaron y no presentan diferencias.

El script realiza copias de:

- `/srv/proyecto`
- `/srv/estado`

Los respaldos se almacenan en `/srv/respaldos`, se identifican mediante fecha y hora y se conserva un máximo de siete copias.

Se utiliza `rsync` con las opciones `-aAX`, que permiten conservar atributos, permisos, propietarios y ACL. También se utilizan enlaces para aprovechar archivos que no han cambiado entre respaldos.

### Administración mediante systemd

La ejecución está administrada por:

- `respaldo.service`: servicio de tipo `oneshot`.
- `respaldo.timer`: temporizador de ejecución diaria.

La programación está configurada para las 02:00 UTC, equivalentes a las 21:00 de Colombia del día anterior.

El servicio requiere que el volumen `/srv/respaldos` esté montado antes de ejecutar el script.

### Comprobaciones

Consultar el temporizador:

```bash
systemctl list-timers respaldo.timer --all
```

Consultar el servicio:

```bash
sudo systemctl status respaldo.service
```

Ejecutar un respaldo manual:

```bash
sudo systemctl start respaldo.service
```

Consultar los registros:

```bash
sudo journalctl -u respaldo.service -n 20 --no-pager
```

Consultar los respaldos:

```bash
sudo ls -lah /srv/respaldos
sudo ls -lah /srv/respaldos/ultimo
```

### Prueba de restauración

Se comprobó la recuperación de un archivo real del proyecto:

```text
/srv/proyecto/verificacion-elena.txt
```

El archivo pertenecía al usuario `elena` y al grupo `finanzas`. También tenía una ACL que permitía al grupo `auditoria` leerlo.

Se ejecutó un respaldo manual:

```bash
sudo systemctl start respaldo.service
```

Se comprobó la existencia de la copia:

```bash
sudo ls -l /srv/respaldos/ultimo/proyecto/
```

Posteriormente se apartó el archivo original y se restauró desde el respaldo:

```bash
sudo mv /srv/proyecto/verificacion-elena.txt \
/srv/proyecto/verificacion-elena.perdido

sudo cp -a \
/srv/respaldos/ultimo/proyecto/verificacion-elena.txt \
/srv/proyecto/verificacion-elena.txt
```

Se verificó el contenido:

```bash
cat /srv/proyecto/verificacion-elena.txt
```

Se comprobó la propiedad y los permisos:

```bash
ls -l /srv/proyecto/verificacion-elena.txt
getfacl /srv/proyecto/verificacion-elena.txt
```

También se comparó el archivo restaurado con una copia temporal del original mediante `cmp`, obteniendo resultado 0.

La prueba confirmó que el archivo recuperó su contenido, propietario, grupo y ACL.

## 7. Contenedor Docker aislado

Se implementó el contenedor `estado-c` utilizando la imagen:

```text
python:3.12-alpine
```

El script de creación se encuentra en:

```text
scripts/contenedor.sh
```

### Características de seguridad

- Usuario `nobody` (UID 65534).
- Todas las capabilities eliminadas mediante `--cap-drop ALL`.
- Sistema de archivos raíz de solo lectura.
- Opción `no-new-privileges:true`.
- Límite de memoria de 128 MiB.
- Límite de CPU de 0.50.
- Máximo de 20 procesos.
- Directorio `/app` montado como solo lectura.
- Directorio temporal `/tmp` con `noexec`, `nosuid` y `nodev`.
- Puerto 8081 publicado únicamente en `127.0.0.1`.

### Crear el contenedor

```bash
bash ~/proyecto-servidor/scripts/contenedor.sh
```

El script elimina el contenedor anterior si existe y crea uno nuevo con las restricciones indicadas.

### Comprobaciones

Consultar el contenedor:

```bash
sudo docker ps
```

Consultar el usuario:

```bash
sudo docker exec estado-c id
```

Consultar la configuración:

```bash
sudo docker inspect estado-c
```

Comprobar el acceso HTTP:

```bash
curl http://127.0.0.1:8081
```

Comprobar que el sistema de archivos es de solo lectura:

```bash
sudo docker exec estado-c touch /app/prueba.txt
```

La operación debe fallar por el montaje de solo lectura.

La configuración del contenedor se verificó mediante `docker inspect`, comprobando el usuario, las capabilities, la memoria, el sistema de archivos y el puerto publicado.

## 8. Endurecimiento de seguridad (Hardening)

Se utilizó Lynis para evaluar la seguridad del servidor antes y después de aplicar medidas de endurecimiento.

### Cambios realizados

1. Instalación de `libpam-tmpdir`, para proporcionar directorios temporales privados por usuario.
2. Instalación de `apt-show-versions`, para consultar información de versiones de paquetes.
3. Configuración de SSH para impedir el acceso directo de root.
4. Reducción de intentos de autenticación SSH a tres.
5. Desactivación del reenvío X11.
6. Desactivación del reenvío TCP y del reenvío del agente SSH.
7. Configuración de UFW con política predeterminada de entrada denegada.
8. Desactivación del envío de redirecciones IPv4 mediante `send_redirects=0`.
9. Restricción de permisos del directorio `/etc/cron.monthly`.

Estos cambios se aplicaron para reducir la superficie de ataque y limitar los privilegios y accesos innecesarios.

### Configuración SSH

Archivo:

```text
/etc/ssh/sshd_config.d/00-hardening.conf
```

Configuración aplicada:

```ini
PermitRootLogin no
PasswordAuthentication yes
PubkeyAuthentication yes

AllowTcpForwarding no
AllowAgentForwarding no
ClientAliveCountMax 2
LogLevel VERBOSE
MaxSessions 2
TCPKeepAlive no
MaxAuthTries 3
X11Forwarding no
```

Se mantiene habilitada la autenticación mediante contraseña y mediante clave pública. Se deshabilita el inicio directo de sesión como root.

Antes de aplicar cambios se validó la configuración:

```bash
sudo sshd -t
```

Después se recargó el servicio:

```bash
sudo systemctl reload ssh
```

Se comprobó la configuración efectiva:

```bash
sudo sshd -T | grep -E '^(permitrootlogin|passwordauthentication|pubkeyauthentication|maxauthtries|x11forwarding)'
```

### Firewall UFW

Se configuró UFW con las siguientes políticas:

- Entrada predeterminada: denegada.
- Salida predeterminada: permitida.
- Aplicación SSH: permitida.

Comprobaciones:

```bash
sudo ufw status numbered
sudo ufw show added
sudo ufw app list
```

El puerto SSH 22 permanece permitido para administrar el servidor.

El servicio HTTP de estado utiliza el puerto 8080 y el contenedor utiliza el puerto 8081 publicado únicamente en localhost. No se abrieron esos puertos para conexiones externas.

### Parámetros de red

Se desactivó el envío de redirecciones IPv4 mediante los parámetros:

```text
net.ipv4.conf.all.send_redirects=0
net.ipv4.conf.default.send_redirects=0
```

Se conservó `ip_forward=1`, necesario para el funcionamiento de la red de Docker.

### Auditorías Lynis

Los informes se encuentran en:

```text
evidencias/lynis-baseline-report.dat
evidencias/lynis-final-report.dat
```

Resultados:

| Auditoría | Índice de hardening |
|---|---:|
| Inicial | 58 |
| Final | 71 |

La auditoría final registró:

- Índice de hardening: 71.
- Pruebas realizadas: 261.
- Sugerencias pendientes: 37.
- Resultado global: `Great, no warnings`.

Las sugerencias pendientes representan recomendaciones adicionales de Lynis. No deben confundirse con advertencias de seguridad detectadas en el resultado global.

### Repetir una auditoría

```bash
sudo lynis audit system
```

Consultar el índice registrado:

```bash
sudo grep '^hardening_index=' /var/log/lynis-report.dat
```

## 9. Sincronización horaria

Se utiliza Chrony para sincronizar el reloj del servidor mediante NTP.

Comprobaciones:

```bash
timedatectl
chronyc tracking
chronyc sources -v
```

La sincronización se verificó con:

```text
System clock synchronized: yes
NTP service: active
```

La zona horaria del servidor está configurada en UTC.

## 10. Verificación general del servidor

Los siguientes comandos permiten comprobar los principales componentes durante la demostración:

### Información del sistema

```bash
hostname
ip addr
uname -r
timedatectl
```

### Usuarios y permisos

```bash
getent group
id carla
id beto
id elena

ls -ld /srv/proyecto /srv/proyecto/codigo
getfacl -p /srv/proyecto
```

### Almacenamiento

```bash
sudo pvs
sudo vgs
sudo lvs
lsblk
df -h
findmnt /srv/respaldos
```

### Servicios y respaldos

```bash
sudo systemctl status estado.service
systemctl list-timers respaldo.timer --all
sudo journalctl -u respaldo.service -n 20 --no-pager
```

### Docker

```bash
sudo docker ps
sudo docker inspect estado-c
curl http://127.0.0.1:8081
```

### Seguridad

```bash
sudo ufw status verbose
sudo sshd -t
sudo systemd-analyze security estado.service --no-pager
sudo lynis audit system
```

## 11. Conclusión

El proyecto implementa un servidor Ubuntu con separación de usuarios, permisos restrictivos, grupos y ACL, servicios administrados por systemd, almacenamiento LVM, respaldos automáticos con posibilidad de restauración, aislamiento mediante Docker y medidas de endurecimiento de seguridad.

Las pruebas realizadas permiten comprobar:

- La separación de funciones y privilegios entre usuarios.
- El funcionamiento de los permisos SGID y las ACL.
- El inicio automático y la recuperación del servicio `estado.service`.
- El montaje seguro del volumen de respaldos.
- La ejecución automática de respaldos mediante systemd.
- La recuperación de archivos conservando contenido, propiedad y ACL.
- El aislamiento del contenedor Docker.
- La aplicación de medidas de endurecimiento SSH y firewall.

La evaluación de Lynis mostró una mejora del índice de hardening de **58 a 71**, con 261 pruebas realizadas y 37 sugerencias pendientes en la auditoría final.

Este documento recoge la configuración, las evidencias y las comprobaciones realizadas en el servidor `srv-quintero`.