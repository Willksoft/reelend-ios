// Reelend para escritorio: una ventana propia con el panel del servidor. El panel se actualiza solo.
const { app, BaseWindow, WebContentsView, Menu, shell, session } = require('electron');
const fs = require('node:fs');
const path = require('node:path');

const PANEL = 'https://srv2322831.hstgr.cloud';
const ALTO = 38;
// Solo para pruebas: otra dirección, y siempre en este mismo equipo.
const prueba = process.env.REELEND_PRUEBA_URL || '';
const INICIO = /^http:\/\/(127\.0\.0\.1|localhost)(:\d+)?\/?$/.test(prueba) ? prueba : PANEL;
const ORIGEN = new URL(INICIO).origin;
const NUESTRA = { sandbox: true, contextIsolation: true, nodeIntegration: false };

let ventana = null;

const archivo = () => path.join(app.getPath('userData'), 'ventana.json');
function medidas() {
  try {
    const m = JSON.parse(fs.readFileSync(archivo(), 'utf8'));
    if (m.width >= 380 && m.height >= 560) return m;
  } catch { /* primera vez */ }
  return { width: 1360, height: 880 };
}

const delPanel = (url) => { try { return new URL(url).origin === ORIGEN; } catch { return false; } };
const fuera = (url) => { if (/^https:\/\//.test(url)) shell.openExternal(url); };

function abrir() {
  const { max, ...m } = medidas();
  ventana = new BaseWindow({
    ...m, minWidth: 380, minHeight: 560, title: 'Reelend', backgroundColor: '#07080a',
    titleBarStyle: 'hidden', titleBarOverlay: { color: '#07080a', symbolColor: '#d9c7cc', height: ALTO },
    ...(process.platform === 'linux' && { icon: path.join(process.resourcesPath, 'icon.png') }),
  });
  if (max) ventana.maximize();

  const barra = new WebContentsView({ webPreferences: NUESTRA });
  const panel = new WebContentsView({ webPreferences: NUESTRA });
  for (const v of [barra, panel]) { v.setBackgroundColor('#07080a'); ventana.contentView.addChildView(v); }
  const acomodar = () => {
    const { width, height } = ventana.getContentBounds();
    barra.setBounds({ x: 0, y: 0, width, height: ALTO });
    panel.setBounds({ x: 0, y: ALTO, width, height: Math.max(0, height - ALTO) });
  };
  acomodar();
  ventana.on('resize', acomodar);
  barra.webContents.loadFile('barra.html');

  const web = panel.webContents;
  web.setWindowOpenHandler(({ url }) => { if (delPanel(url)) web.loadURL(url); else fuera(url); return { action: 'deny' }; });
  // La ventana solo muestra el panel: lo demás se abre en el navegador.
  const vigila = (e) => { if (!delPanel(e.url)) { e.preventDefault(); fuera(e.url); } };
  web.on('will-navigate', vigila);
  web.on('will-redirect', vigila);
  // Sin internet se muestra una pantalla propia, que vuelve a intentar sola.
  let espera = null;
  web.on('did-fail-load', (_e, codigo, _d, _u, principal) => {
    if (!principal || codigo === -3) return;
    web.loadFile('sin-conexion.html');
    clearTimeout(espera);
    espera = setTimeout(() => { if (ventana) web.loadURL(INICIO); }, 8000);
  });
  web.on('render-process-gone', () => { if (ventana) web.loadURL(INICIO); });
  web.loadURL(INICIO);
  web.focus();

  ventana.on('close', () => {
    try { fs.writeFileSync(archivo(), JSON.stringify({ ...ventana.getNormalBounds(), max: ventana.isMaximized() })); } catch { /* no es grave */ }
  });
  ventana.on('closed', () => { clearTimeout(espera); ventana = null; barra.webContents.close(); web.close(); });

  const zoom = (n) => () => web.setZoomLevel(n === 0 ? 0 : Math.min(3, Math.max(-3, web.getZoomLevel() + n)));
  Menu.setApplicationMenu(Menu.buildFromTemplate([
    ...(process.platform === 'darwin' ? [{ role: 'appMenu' }] : []),
    { label: 'Edición', submenu: [{ role: 'undo' }, { role: 'redo' }, { role: 'cut' }, { role: 'copy' }, { role: 'paste' }, { role: 'selectAll' }] },
    { label: 'Ver', submenu: [
      { label: 'Recargar', accelerator: 'CmdOrCtrl+R', click: () => (delPanel(web.getURL()) ? web.reload() : web.loadURL(INICIO)) },
      { label: 'Atrás', accelerator: 'Alt+Left', click: () => web.navigationHistory.canGoBack() && web.navigationHistory.goBack() },
      { label: 'Acercar', accelerator: 'CmdOrCtrl+Plus', click: zoom(.5) },
      { label: 'Alejar', accelerator: 'CmdOrCtrl+-', click: zoom(-.5) },
      { label: 'Tamaño normal', accelerator: 'CmdOrCtrl+0', click: zoom(0) },
      { role: 'togglefullscreen' }, { role: 'quit' },
    ] },
  ]));
}

if (!app.requestSingleInstanceLock()) app.quit();
else {
  app.on('second-instance', () => { if (ventana) { if (ventana.isMinimized()) ventana.restore(); ventana.focus(); } });
  app.whenReady().then(() => {
    // Cámara, micrófono, ubicación y demás: no hacen falta.
    const permitido = (permiso, origen) => ['notifications', 'clipboard-sanitized-write', 'fullscreen'].includes(permiso) && delPanel(origen);
    session.defaultSession.setPermissionRequestHandler((_w, permiso, responde, d) => responde(permitido(permiso, d.requestingUrl)));
    session.defaultSession.setPermissionCheckHandler((_w, permiso, origen) => permitido(permiso, origen));
    abrir();
    app.on('activate', () => { if (!ventana) abrir(); });
  });
  app.on('window-all-closed', () => { if (process.platform !== 'darwin') app.quit(); });
}
