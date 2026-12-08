# Flujos de ejemplo

Son tres flujos para importar en n8n. No llevan claves dentro. Cada llamada a Listmonk usa una credencial por nombre, `Listmonk API`, que creas tú en el editor.

Ninguno envía una campaña. Los dos que crean una campaña llaman a `POST /api/campaigns`, y esa ruta la deja en borrador. No llaman a la ruta que cambia el estado.

## Credencial

1. En Listmonk, entra en Usuarios y crea un usuario de tipo API con permiso para gestionar suscriptores y campañas.
2. Copia el usuario y el token. El token se muestra al crearlo.
3. En n8n, crea una credencial de tipo Basic Auth.
4. Ponle el nombre `Listmonk API`. Usuario: el usuario API. Contraseña: el token.
5. Importa cada JSON (menú del flujo, Import from File) y, en cada nodo HTTP, elige esa credencial. El id `placeholder-listmonk-api` del archivo no existe en tu n8n: por eso hay que elegirla a mano.

La URL de Listmonk en los nodos es `http://listmonk:9000`. Es el nombre del contenedor en la red interna. No hace falta salir a internet ni usar el dominio público.

En el cuerpo de las peticiones, `lists` vale `[1]`. Cámbialo por el número de tu lista (se ve en Listmonk, en el listado de listas).

## Alta desde formulario

Archivo: `alta-formulario.json`.

Recibe un POST en `https://n8n.example.com/webhook/alta-suscriptor` con un JSON asi:

```json
{"email": "persona@example.com", "name": "Nombre"}
```

Si falta el correo, responde 400. Si está, crea el suscriptor con `preconfirm_subscriptions` en false. En una lista de doble confirmación, Listmonk manda el correo de confirmación y la persona no entra del todo hasta que lo acepta.

Activa el flujo cuando el SMTP de Listmonk ya envíe ese correo. Hasta entonces la prueba se queda a medias.

## Borrador desde el RSS

Archivo: `borrador-desde-rss.json`.

Cada día, a las 08:00 de la zona `TZ`, lee `https://example.com/feed.xml`. Cambia esa URL por el feed de tu sitio. Se queda con la primera entrada del feed (en la mayoría de los blogs es la más nueva) y crea un borrador. No lo envía.

## Resumen semanal

Archivo: `resumen-semanal.json`.

Los lunes a las 09:00 lee `GET /api/dashboard/counts` y crea un borrador con el total de suscriptores, listas, campañas y mensajes. Revisa el borrador en Listmonk. El envío lo haces tú, si quieres hacerlo.
