# Boletín propio con Listmonk, n8n y Caddy

Esta plantilla levanta un boletín en un solo VPS barato. Listmonk guarda las listas, las campañas y los suscriptores. n8n hace las automatizaciones. Caddy publica los dos sitios con HTTPS. Postgres guarda los datos de los dos programas.

Sirve para quien quiere mandar su propio correo, con su dominio, sin pagar una plataforma de newsletters. Hace falta manejar un servidor Linux con calma: hay claves, DNS y un proveedor de correo de por medio.

Los dominios de ejemplo son `news.example.com` y `n8n.example.com`. Cámbialos por los tuyos antes de arrancar. Los correos de ejemplo acaban en `example.com`. No hay claves reales en el repositorio: el archivo `.env` se ignora en git.

## Qué incluye

- `docker-compose.yml`: Postgres, Listmonk, n8n, el sidecar de runners de n8n y Caddy.
- `caddy/Caddyfile`: los dos subdominios, cabeceras de seguridad y, comentada, una protección extra para el editor de n8n y para `/admin` de Listmonk.
- `.env.example`: cada variable explicada.
- `n8n/`: tres flujos para importar. Alta por formulario, borrador a partir de un RSS y resumen semanal. Ninguno envía una campaña solo.
- `scripts/backup.sh` y `scripts/restore.sh`: copias de las dos bases y de los volúmenes de n8n.
- Licencia MIT.

## Cuánto cuesta, en líneas generales

Un VPS de esta clase (sobre 2 GB de RAM y un núcleo) suele costar unos pocos euros al mes, a menudo entre 4 y 12, según el proveedor y la región. El dominio ronda una decena de euros al año. El envío puede salir gratis al principio: Amazon SES, Brevo, Resend y Mailgun tienen tramos de prueba o gratuitos, y después cobran por volumen.

Esos números son una orientación, no una tarifa. El gasto que de verdad crece es el correo, cuando la lista crece.

En 2 GB la pila cabe justa. Conviene un disco de 20 GB o más y un archivo de swap de 2 GB para que un pico de n8n no tire el servidor.

## Arquitectura

Una sola red interna de Docker. Postgres no publica puertos. Listmonk escucha el 9000 y n8n el 5678, solo dentro de esa red. Caddy es el único que abre 80, 443 TCP y 443 UDP (HTTP/3).

Hay un Postgres 17, el de la guía oficial de Listmonk. n8n admite 16, 17 y 18. Dos bases y dos usuarios, para no mezclar los datos y para no pagar la RAM de un segundo servidor de bases. n8n va en modo normal, no en modo cola: la cola pide Redis y workers, y en 2 GB se queda sin aire. Sí lleva el contenedor de runners, porque en n8n 3 el modo interno está en desuso y el compose oficial de Postgres ya lo separa.

```mermaid
flowchart LR
  lectores["Lectores y formularios"]
  caddy["Caddy, puertos 80 y 443"]
  listmonk["Listmonk"]
  n8n["n8n"]
  runners["Runners de n8n"]
  db["Postgres"]
  smtp["Proveedor SMTP"]

  lectores --> caddy
  caddy -->|"news.example.com"| listmonk
  caddy -->|"n8n.example.com"| n8n
  n8n --> runners
  n8n -->|"API interna"| listmonk
  listmonk --> db
  n8n --> db
  listmonk --> smtp
```

## Requisitos

- Un VPS con Ubuntu LTS o Debian, 2 GB de RAM, 1 vCPU y 20 GB de disco.
- Un dominio que controles.
- Dos registros DNS de tipo A, uno por subdominio, apuntando a la IP pública del VPS.
- Una cuenta en un proveedor SMTP: Amazon SES, Brevo, Resend o Mailgun. Hace falta poder publicar SPF, DKIM y DMARC.
- Docker Engine y el plugin Compose. La guía de instalación está en la documentación de Docker: <https://docs.docker.com/engine/install/>.

Comprueba las dos herramientas:

```bash
docker --version
docker compose version
```

## Registros DNS

Sustituye los nombres si no quieres `news` y `n8n`. El valor de los dos A es la IP pública del VPS. No hace falta abrir más puertos que 22 (SSH), 80 y 443.

| Tipo | Nombre | Valor |
| --- | --- | --- |
| A | news | IP pública del VPS |
| A | n8n | la misma IP |

Espera a que resuelvan antes de arrancar Caddy. Si el DNS todavía no apunta al servidor, el certificado falla.

## Correo y entregabilidad

Listmonk entrega el correo por SMTP. El proveedor firma y autoriza el dominio. Sin eso, el boletín cae en spam o rebota.

1. Verifica el dominio en el proveedor. El remitente tiene que ser de ese dominio, por ejemplo `boletin@example.com`. Un buzón gratuito (el de un webmail) no sirve como remitente.
2. SPF. Es un registro TXT que dice qué servidores pueden enviar en nombre del dominio. El proveedor te da la línea exacta. La forma general es `v=spf1` seguido de sus servidores y, al final, `-all` cuando ya no quede otro envío legítimo fuera de esa lista. Publica un solo SPF por dominio: si hay dos, se invalidan.
3. DKIM. El proveedor firma cada mensaje con una clave. Tú publicas la parte pública, casi siempre como CNAME o TXT, con el selector que te indiquen. Sin DKIM, muchos buzones desconfían.
4. DMARC. Es otro TXT, en `_dmarc`, que dice qué hacer si un mensaje no cuadra con SPF o DKIM, y dónde mandar los informes. Para empezar:

```text
v=DMARC1; p=none; rua=mailto:dmarc@example.com
```

`p=none` solo pide informes, no bloquea. Cuando veas que tu correo legítimo cuadra, puedes pasar a `p=quarantine` y más adelante a `p=reject`. El buzón `dmarc@example.com` del ejemplo tienes que cambiarlo por uno que leas.

Alinea el dominio del `From` con el dominio que firmas. Si el `From` es `boletin@example.com`, SPF y DKIM tienen que cubrir `example.com`.

Otros hábitos que ayudan:

- Empieza con pocos envíos y sube el volumen poco a poco. Un salto de cero a miles el primer día dispara los filtros.
- Deja el enlace de baja visible en la plantilla. Listmonk usa `{{ UnsubscribeURL }}`. En una instalación nueva firma esos enlaces: la clave vive en la base, así que la copia de Postgres también protege las bajas ya enviadas.
- No compres listas. Escribe solo a quien pidió el correo.
- Configura los rebotes (más abajo). Una lista que ignora los rebotes duros acaba bloqueada por el proveedor.

## Preparar el servidor

Hazlo como un usuario con sudo, no como root para el trabajo de cada día. Abre una segunda sesión SSH antes de cerrar el acceso por contraseña, y no la cierres hasta comprobar que la nueva entra con la clave.

Usuario y clave SSH:

```bash
sudo adduser deploy
sudo usermod -aG sudo deploy
```

En tu máquina, copia la clave pública (`ssh-copy-id deploy@TU_SERVIDOR`) y entra con ella. Después, en `/etc/ssh/sshd_config`:

```text
PermitRootLogin no
PasswordAuthentication no
KbdInteractiveAuthentication no
```

Recarga SSH (`sudo systemctl reload ssh` o `sshd`, según la distro) y prueba el acceso nuevo antes de salir de la sesión vieja.

Cortafuegos. Deja salir todo y entra solo SSH, la web y el HTTPS. El 443 UDP es HTTP/3 de Caddy.

```bash
sudo ufw default deny incoming
sudo ufw default allow outgoing
sudo ufw allow OpenSSH
sudo ufw allow 80/tcp
sudo ufw allow 443/tcp
sudo ufw allow 443/udp
sudo ufw enable
sudo ufw status
```

Actualizaciones de seguridad sin atender el servidor a mano:

```bash
sudo apt-get update
sudo apt-get install -y unattended-upgrades
sudo systemctl enable --now unattended-upgrades
```

Swap, para un VPS de 2 GB:

```bash
sudo fallocate -l 2G /swapfile
sudo chmod 600 /swapfile
sudo mkswap /swapfile
sudo swapon /swapfile
echo '/swapfile none swap sw 0 0' | sudo tee -a /etc/fstab
```

Instala Docker con la guía oficial enlazada arriba y mete a tu usuario en el grupo `docker`:

```bash
sudo usermod -aG docker "$USER"
```

Cierra la sesión y vuelve a entrar para que el grupo valga.

## Instalar la pila

Clona este repositorio en el servidor, por ejemplo en `/opt/newsletter`.

```bash
cd /opt/newsletter
cp .env.example .env
```

Abre `.env` y cambia todas las claves y los dos dominios. Las frases `cambia-esta-clave` son placeholders a propósito: si las dejas, cualquiera que haya leído esta plantilla puede entrar.

```bash
openssl rand -hex 24
openssl rand -hex 32
```

El primer comando vale para las contraseñas de Postgres, el admin de Listmonk y `N8N_RUNNERS_AUTH_TOKEN`. El segundo, para `N8N_ENCRYPTION_KEY`. Usa un valor distinto en cada sitio. Si pierdes `N8N_ENCRYPTION_KEY`, las credenciales guardadas en n8n no se pueden leer.

`LISTMONK_ADMIN_USER` y `LISTMONK_ADMIN_PASSWORD` solo se aplican con la base vacía, en el primer arranque. Después se cambian en la interfaz de Listmonk.

Arranque:

```bash
docker compose up -d
docker compose ps
```

La primera vez Listmonk instala el esquema y n8n aplica sus migraciones. Espera a que los estados de salud pasen a healthy. Los registros:

```bash
docker compose logs -f listmonk
docker compose logs -f n8n
```

Entra en `https://news.example.com` (tu dominio) con el admin del `.env`, y en `https://n8n.example.com` para crear el usuario de n8n. Quien llegue primero a n8n se queda el propietario: hazlo tú, en cuanto el sitio responda.

## Primeros pasos en Listmonk

La URL pública no sale de una variable de entorno. La documentación de Listmonk deja ese ajuste en la base, y se cambia en la interfaz. Si no lo tocas, los enlaces de los correos salen con `localhost`.

1. Ajustes (Settings), General. Pon la URL raíz (Root URL) en `https://news.example.com`, el nombre del sitio y el idioma.
2. En el mismo sitio, el remitente (From). Usa una dirección del dominio que verificaste, por ejemplo `Boletín <boletin@example.com>`.
3. Ajustes, SMTP. Servidor, puerto 587 y STARTTLS es la combinación habitual. El 465 es TLS implícito. El 25 suele estar cerrado en los VPS. Pon usuario, contraseña y, si el proveedor rechaza el saludo, el subdominio público en el campo HELO. El contenedor ya usa ese nombre como hostname.
4. Envía un mensaje de prueba a un buzón tuyo y mira si cae en la bandeja de entrada o en spam.
5. Crea una lista de doble confirmación (double opt-in). Quien se apunte recibe un correo y no entra en los envíos hasta que lo acepta.
6. Revisa la plantilla por defecto. Tiene que seguir el enlace `{{ UnsubscribeURL }}`. No lo quites.
7. Ajustes, Medios (Media). Si vas a subir archivos, la ruta dentro del contenedor es `/listmonk/uploads`. Ese directorio es un volumen.
8. Usuarios. Crea un usuario de tipo API, distinto del admin, con permiso para gestionar suscriptores y campañas. Guarda el token: n8n lo usa como contraseña de la credencial Basic Auth. No lo pegues en los JSON del repositorio.

### Rebotes

En Ajustes, Rebotes (Bounces), activa el proceso. Una pauta sensata, alineada con lo que recomienda la documentación para SES: un rebote duro bloquea a la persona, y una queja también. Los rebotes blandos pueden esperar a repetirse antes de actuar.

Listmonk puede leer un buzón POP3 solo para rebotes (no uses el buzón principal: borra los mensajes después de leerlos) o recibir el aviso del proveedor por HTTP.

Esas URLs tienen que seguir siendo públicas. No las tapes con la protección de `/admin`:

| Proveedor | Ruta |
| --- | --- |
| Amazon SES | `/webhooks/service/ses` |
| Sendgrid | `/webhooks/service/sendgrid` |
| Azure Communication Services | `/webhooks/service/azure` |
| Postmark | `/webhooks/service/postmark` |

La URL completa es `https://news.example.com` más esa ruta. Activa el webhook en el panel del proveedor y pon ahí la misma dirección. El detalle de cada uno está en la documentación de rebotes de Listmonk, enlazada al final.

## Cerrar el panel de Listmonk

`/admin` ya pide el usuario de Listmonk. Si quieres además limitarlo por IP, edita `caddy/Caddyfile` en el sitio de Listmonk: borra el `reverse_proxy` suelto y quita las almohadillas del bloque que ya está comentado. Cambia `203.0.113.10` (es una dirección de documentación, no un servidor) por tu IP.

Ese bloque deja fuera `/admin` y `/api`, y deja pasar `/api/public`. No cierres `/subscription`, `/link`, `/campaign`, `/public`, `/uploads` ni `/webhooks/service`: son la alta, la baja, el seguimiento y los rebotes.

Los flujos de n8n llaman a `http://listmonk:9000` por la red de Docker. Ese cierre, si lo activas en Caddy, no los corta.

Recarga con `docker compose up -d caddy` después de editar el archivo. Si Caddy no arranca, `docker compose logs caddy` muestra el error de sintaxis.

## Cerrar el editor de n8n

La cuenta de n8n es la puerta principal. Puedes añadir otra delante del editor, sin tapar los webhooks ni los formularios. Esas rutas ya van en un `handle` aparte: `/webhook`, `/form` y `/healthz`.

Elige una de las dos y sustituye el `handle` abierto del editor.

Contraseña. Genera el hash (Caddy no acepta la clave en claro):

```bash
docker compose exec caddy caddy hash-password --plaintext 'tu-clave'
```

Pega el resultado en `N8N_BASIC_AUTH_HASH` del `.env`. El usuario es `N8N_BASIC_AUTH_USER`. En el `handle` del editor:

```caddyfile
handle {
	basic_auth {
		{$N8N_BASIC_AUTH_USER} {$N8N_BASIC_AUTH_HASH}
	}
	reverse_proxy n8n:5678
}
```

El hash lleva signos `$`. Léelo de la variable, como arriba, en vez de pegarlo a pelo en el Caddyfile.

Por IP, con la variable `N8N_ALLOW_CIDR` (en el ejemplo es `203.0.113.10`; pon la tuya):

```caddyfile
handle {
	@casa client_ip {$N8N_ALLOW_CIDR}
	handle @casa {
		reverse_proxy n8n:5678
	}
	handle {
		respond "Acceso denegado" 403
	}
}
```

Después: `docker compose up -d caddy`.

## Flujos de ejemplo en n8n

Están en `n8n/` y el detalle de la importación está en `n8n/README.md`. Resumen:

1. Crea en n8n una credencial Basic Auth llamada `Listmonk API`. Usuario y token del usuario API de Listmonk. Los JSON solo citan esa credencial: no llevan el token.
2. Importa `alta-formulario.json`, `borrador-desde-rss.json` y `resumen-semanal.json`.
3. En cada nodo HTTP, elige la credencial y cambia `lists: [1]` por el id de tu lista.
4. En el RSS, cambia `https://example.com/feed.xml` por el feed de tu sitio.

El alta hace `POST /api/subscribers` con `preconfirm_subscriptions` en false, así que la doble confirmación sigue en pie. Los otros dos hacen `POST /api/campaigns`. Esa ruta crea un borrador y estos flujos no llaman a la ruta que cambia el estado, así que no envían.

La URL pública del alta, cuando actives el flujo, es `https://n8n.example.com/webhook/alta-suscriptor`. El cuerpo de ejemplo es `{"email": "persona@example.com", "name": "Nombre"}`.

## Copias de seguridad

`scripts/backup.sh` deja una carpeta en `backups/FECHA/` con:

- `listmonk.dump` y `n8n.dump`, en formato custom de `pg_dump`, cada uno con su usuario.
- `n8n-data.tar.gz`, el volumen `/home/node/.n8n` (configuración y datos binarios).
- `n8n-files.tar.gz`, el volumen `/files`.
- `env.copia`, una copia de `.env`. Ahí está `N8N_ENCRYPTION_KEY`. La carpeta no se sube a git y el script la crea con permisos restringidos. Sácala del servidor a otro disco que controles.

Hace falta haber arrancado la pila al menos una vez, para que existan los volúmenes. La primera ejecución descarga la imagen `alpine:3`, que usa para empaquetar.

```bash
./scripts/backup.sh
```

Cron, por ejemplo a las 03:15 UTC. Ajusta la ruta:

```text
15 3 * * * cd /opt/newsletter && ./scripts/backup.sh >> /var/log/newsletter-backup.log 2>&1
```

`BACKUP_RETENTION_DAYS` (14 en el ejemplo) borra las carpetas más viejas. `0` desactiva ese borrado.

Para restaurar hace falta decirlo explícitamente, porque sustituye los datos actuales:

```bash
RESTORE_I_UNDERSTAND=si ./scripts/restore.sh backups/20260101T030000Z
```

Para la pila, restaura las bases y los dos volúmenes de n8n, y la vuelve a levantar. No pisa `.env`. Si restauras en otro servidor, copia a mano `N8N_ENCRYPTION_KEY` desde `env.copia`: tiene que ser la misma clave con la que se cifraron las credenciales. Prueba la restauración en un servidor de prueba antes de necesitarla de verdad.

El script de init de Postgres solo corre con el volumen vacío. En un servidor nuevo, arranca la pila una vez (para crear el usuario de n8n) y después restaura.

## Actualizaciones

Haz una copia antes.

```bash
docker compose pull
docker compose up -d
```

Listmonk aplica las migraciones al arrancar (`--upgrade` en el comando del servicio). n8n migra su base al arrancar.

La etiqueta de `N8N_IMAGE` y la de `N8N_RUNNERS_IMAGE` tienen que ser el mismo número. La guía de n8n publica cuál es la estable. No subas solo una de las dos.

Cambiar el número mayor de Postgres (de 17 a 18, por ejemplo) no es un `pull`. Hay que volcar, cambiar la imagen y restaurar. El directorio de datos no se reutiliza entre versiones mayores. El 18, además, movió la ruta por defecto de los datos: esta plantilla se queda en 17-alpine a propósito.

## Problemas frecuentes

El certificado no sale. El DNS del subdominio todavía no apunta a este VPS, o el cortafuegos tapa el 80. Caddy necesita el 80 para el reto HTTP. `docker compose logs caddy`.

Listmonk abre, pero los enlaces del correo dicen localhost. Falta la URL raíz en Ajustes, General.

n8n muestra webhooks con localhost o con el puerto 5678. Revisa `N8N_WEBHOOK_URL`, `N8N_EDITOR_BASE_URL` y `N8N_PROXY_HOPS=1`, y reinicia el servicio n8n.

Un 502. El programa de detrás aún no está healthy. `docker compose ps` y los logs de ese servicio.

El SMTP hace timeout. El proveedor o el VPS bloquean el puerto. Prueba el 587. Algunos centros de datos también bloquean el 465 hasta que lo pides.

`docker compose` dice que no puede hablar con el daemon. Tu usuario no está en el grupo `docker`, o no has vuelto a entrar en la sesión.

Al importar un flujo, el nodo HTTP pide la credencial. Es lo esperado: el JSON no trae el token. Crea `Listmonk API` y selecciónala.

Activaste la contraseña de Caddy en todo `n8n.example.com` y el formulario público falla. La protección tiene que cubrir solo el editor, no `/webhook` ni `/form`. El Caddyfile ya los separa.

Después de restaurar, n8n no abre las credenciales. `N8N_ENCRYPTION_KEY` no es la de aquella copia. Recupérala de `env.copia`.

La base de n8n no existe. El volumen de Postgres se creó antes de tener el script de init, o se borró a medias. Con el volumen vacío, el script `postgres/init-n8n-db.sh` crea el usuario y la base. Si el volumen ya tiene datos, ese script no vuelve a correr.

El disco se llena. Las copias y los logs. Baja `BACKUP_RETENTION_DAYS` o mueve `backups/` a otro disco. Los contenedores rotan sus logs a 10 MB por 3 archivos.

## Qué queda fuera a propósito

No hay modo cola de n8n, ni Redis, ni workers. En un VPS de 2 GB el modo normal y un runner alcanzan para altas, un RSS y un resumen. Si más adelante el volumen de ejecuciones lo pide, la documentación de n8n explica la cola. Será otro compose, con más RAM.

Tampoco hay un panel de estadísticas propio: el resumen semanal lee los contadores que Listmonk ya calcula.

## Documentación de referencia

Las variables y las imágenes de esta plantilla salen de la documentación actual de cada programa, no de un compose inventado.

- Listmonk, instalación y configuración: <https://listmonk.app/docs/installation/> y <https://listmonk.app/docs/configuration/>. Variables `LISTMONK_` con el punto del TOML convertido en `__`. La URL raíz no está entre esas variables.
- Listmonk, rebotes: <https://listmonk.app/docs/bounces/>.
- n8n con Docker Compose, imagen `n8nio/n8n` y la estable que cita esa página: <https://docs.n8n.io/deploy/host-n8n/install-options/use-a-cloud-provider/use-docker-compose/>.
- n8n detrás de un proxy (`N8N_WEBHOOK_URL`, `N8N_PROXY_HOPS`): <https://docs.n8n.io/deploy/host-n8n/configure-n8n/basic-configuration/configuration-examples/configure-webhook-urls-with-reverse-proxy/>.
- Imagen de n8n en Docker Hub: <https://hub.docker.com/r/n8nio/n8n>. Runners: el mismo número de versión, imagen `n8nio/runners`.
- Caddy, `basic_auth` y el hash: <https://caddyserver.com/docs/caddyfile/directives/basic_auth>. Imagen: <https://hub.docker.com/_/caddy>.
- Postgres 17, la etiqueta del compose oficial de Listmonk: <https://hub.docker.com/_/postgres>. Listmonk: <https://hub.docker.com/r/listmonk/listmonk>.
