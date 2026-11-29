const { app, BrowserWindow, ipcMain, protocol, net } = require('electron');
const path = require('path');
const fs = require('fs');
const { pathToFileURL } = require('url');

/* Skema app://dragonroll/ melayani isi dist/ sebagai akar situs. Halaman memakai <base href="/"> (URL pretty di web);
   lewat file:// "/" jatuh ke akar disk dan semua aset gagal dimuat. Dengan skema ini "/" = dist/, jadi HTML tidak perlu diubah. */
const DIST = path.join(__dirname, 'dist');
protocol.registerSchemesAsPrivileged([
  { scheme: 'app', privileges: { standard: true, secure: true, supportFetchAPI: true, corsEnabled: true, stream: true } }
]);

function registerAppProtocol() {
  protocol.handle('app', (request) => {
    let rel;
    try { rel = decodeURIComponent(new URL(request.url).pathname); } catch (e) { return new Response('Bad request', { status: 400 }); }
    let file = path.normalize(path.join(DIST, rel));
    if (file !== DIST && !file.startsWith(DIST + path.sep)) return new Response('Forbidden', { status: 403 });
    try { if (fs.statSync(file).isDirectory()) file = path.join(file, 'index.html'); } catch (e) { return new Response('Not found', { status: 404 }); }
    if (!fs.existsSync(file)) return new Response('Not found', { status: 404 });
    const headers = {};
    const range = request.headers.get('range');
    if (range) headers.range = range; /* audio butuh Range */
    return net.fetch(pathToFileURL(file).toString(), { headers });
  });
}

let win;

function createWindow() {
  win = new BrowserWindow({
    fullscreen: true,
    width: 1280,
    height: 720,
    minWidth: 960,
    minHeight: 600,
    frame: false,
    resizable: true,
    title: 'Dragon Roll',
    autoHideMenuBar: true,
    webPreferences: {
      nodeIntegration: false,
      contextIsolation: true,
      sandbox: true,
      preload: path.join(__dirname, 'electron-preload.js')
    }
  });

  win.loadURL('app://dragonroll/index.html'); /* hasil vite build, dilayani skema app:// */
}

ipcMain.handle('window:set-fullscreen', (event, value) => {
  const target = BrowserWindow.fromWebContents(event.sender);
  if (!target) return false;

  if (value) {
    target.setFullScreen(true);
  } else {
    target.setFullScreen(false);
    target.setSize(1280, 720);
    target.center();
  }

  return target.isFullScreen();
});

ipcMain.handle('window:get-fullscreen', (event) => {
  const target = BrowserWindow.fromWebContents(event.sender);
  return target ? target.isFullScreen() : false;
});

app.whenReady().then(() => { registerAppProtocol(); createWindow(); });

app.on('window-all-closed', () => {
  if (process.platform !== 'darwin') app.quit();
});
