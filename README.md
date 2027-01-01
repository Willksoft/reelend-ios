# Reelend para iPhone

Abre https://srv2322831.hstgr.cloud a pantalla completa (WKWebView). El panel se actualiza solo: hay que enviar otra versión solo si cambia la propia app. Los avisos no funcionan aquí: para tenerlos, añade la web a la pantalla de inicio desde Safari.

## Binance

La app lee el saldo de Binance.com directamente desde el teléfono, porque Binance rechaza al servidor. Las claves se escriben en una ventana de la app, se guardan en el llavero de ese iPhone y no llegan ni a la página ni al servidor. Solo se aceptan claves de solo lectura. `App/Binance.swift` hace las consultas y `App/PuenteBinance.swift` habla con la tarjeta de Conexiones del panel.

## Compilar

Pestaña **Actions** → **iPhone** → **Run workflow**:

- Sin marcar la casilla: compila y guarda una captura en un iPhone simulado. No necesita cuenta de Apple.
- Con **Enviar a TestFlight**: firma el IPA y lo sube. En unos minutos aparece en TestFlight.

## Una sola vez, antes del primer envío

1. En https://developer.apple.com/account/resources/identifiers/list registra el identificador `com.willksoft.reelend` (App IDs → App).
2. En https://appstoreconnect.apple.com/apps crea la app: iOS, nombre, idioma y ese identificador.
3. En App Store Connect → Usuarios y acceso → Integraciones → API de App Store Connect, crea una clave de equipo con acceso **Admin** (lo pide la firma en la nube) y descarga el `.p8`: solo se puede una vez.
4. En este repositorio, Settings → Secrets and variables → Actions, crea el secreto `ASC_KEY_P8` con todo el contenido del archivo `.p8`.

   El ID de la clave, el Issuer ID y el Team ID no son secretos y están en `.github/workflows/iphone.yml`: si cambias de clave, cambia también `ASC_KEY_ID` allí.

5. En TestFlight crea un grupo interno y añádete. Las pruebas internas no pasan por la revisión de Apple.

El proyecto de Xcode se genera con XcodeGen (`project.yml`) y el icono con `icono.py`; no se guardan aquí.
