"use strict";

const { app, BrowserWindow, ipcMain, session, shell } = require("electron");
const { createHash, randomBytes } = require("crypto");
const http = require("http");
const path = require("path");

const APP_ORIGIN = "https://resistivity.terracodeanalytics.com";
const AUTH_TIMEOUT_MS = 5 * 60 * 1000;
let mainWindow;

function base64Url(bytes) {
  return Buffer.from(bytes).toString("base64url");
}

function isTrustedAppUrl(value) {
  try { return new URL(value).origin === APP_ORIGIN; }
  catch { return false; }
}

function safeExternalUrl(value) {
  try {
    const url = new URL(value);
    return url.protocol === "https:" || url.protocol === "http:" ? url.toString() : "";
  } catch {
    return "";
  }
}

function callbackPage(success, message) {
  const color = success ? "#087a5b" : "#8b2525";
  return `<!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width"><title>G-RES Desktop</title></head><body style="margin:0;min-height:100vh;display:grid;place-items:center;background:#f1faf6;color:#14382d;font:14px/1.6 Arial,sans-serif"><main style="width:min(440px,calc(100% - 32px));padding:28px;background:#fff;border:1px solid #cfe4dc;border-radius:10px"><h1 style="font-size:21px;color:${color}">${success ? "G-RES Desktop connected" : "Connection not completed"}</h1><p>${message}</p><p>You can close this browser tab.</p></main></body></html>`;
}

async function beginDesktopGoogleSignIn() {
  const verifier = base64Url(randomBytes(48));
  const challenge = createHash("sha256").update(verifier).digest("base64url");
  const state = base64Url(randomBytes(32));

  return new Promise((resolve, reject) => {
    let settled = false;
    let timeout;
    const finish = (error, token) => {
      if (settled) return;
      settled = true;
      clearTimeout(timeout);
      server.close();
      if (error) reject(error); else resolve(token);
    };
    const server = http.createServer(async (req, res) => {
      try {
        const url = new URL(req.url, "http://127.0.0.1");
        if (url.pathname !== "/callback") {
          res.writeHead(404, { "Content-Type": "text/plain; charset=utf-8" });
          res.end("Not found");
          return;
        }
        const code = url.searchParams.get("code") || "";
        const returnedState = url.searchParams.get("state") || "";
        if (!code || returnedState !== state) throw new Error("The desktop sign-in response could not be verified.");
        const response = await fetch(`${APP_ORIGIN}/api/desktop-auth/exchange`, {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({ code, state, code_verifier: verifier }),
        });
        const data = await response.json().catch(() => ({}));
        if (!response.ok || !data.custom_token) throw new Error(data.message || "G-RES could not complete desktop sign-in.");
        res.writeHead(200, { "Content-Type": "text/html; charset=utf-8", "Cache-Control": "no-store" });
        res.end(callbackPage(true, "Your account is now connected securely."));
        finish(null, data.custom_token);
      } catch (error) {
        res.writeHead(400, { "Content-Type": "text/html; charset=utf-8", "Cache-Control": "no-store" });
        res.end(callbackPage(false, "Return to G-RES Desktop and try again."));
        finish(error);
      }
    });
    server.on("error", error => finish(error));
    server.listen(0, "127.0.0.1", async () => {
      const address = server.address();
      const port = typeof address === "object" && address ? address.port : 0;
      if (!port) return finish(new Error("G-RES could not open a secure local sign-in callback."));
      const authUrl = new URL("/desktop-auth", APP_ORIGIN);
      authUrl.searchParams.set("state", state);
      authUrl.searchParams.set("code_challenge", challenge);
      authUrl.searchParams.set("callback_port", String(port));
      try { await shell.openExternal(authUrl.toString()); }
      catch (error) { finish(error); }
    });
    timeout = setTimeout(() => finish(new Error("Desktop sign-in timed out. Please try again.")), AUTH_TIMEOUT_MS);
  });
}

function createWindow() {
  mainWindow = new BrowserWindow({
    width: 1440,
    height: 940,
    minWidth: 900,
    minHeight: 640,
    backgroundColor: "#f1faf6",
    show: false,
    autoHideMenuBar: true,
    icon: path.join(__dirname, "..", "icons", "icon-512.png"),
    webPreferences: {
      preload: path.join(__dirname, "preload.js"),
      contextIsolation: true,
      nodeIntegration: false,
      sandbox: true,
      webSecurity: true,
    },
  });
  mainWindow.once("ready-to-show", () => mainWindow.show());
  mainWindow.webContents.setWindowOpenHandler(({ url }) => {
    const external = safeExternalUrl(url);
    if (external) shell.openExternal(external);
    return { action: "deny" };
  });
  mainWindow.webContents.on("will-navigate", (event, url) => {
    if (isTrustedAppUrl(url)) return;
    event.preventDefault();
    const external = safeExternalUrl(url);
    if (external) shell.openExternal(external);
  });
  mainWindow.loadURL(APP_ORIGIN);
}

if (!app.requestSingleInstanceLock()) app.quit();
else {
  app.on("second-instance", () => {
    if (!mainWindow) return;
    if (mainWindow.isMinimized()) mainWindow.restore();
    mainWindow.focus();
  });
  app.whenReady().then(() => {
    app.setAppUserModelId("com.terracodeanalytics.gres");
    session.defaultSession.setPermissionRequestHandler((webContents, permission, callback) => {
      callback(isTrustedAppUrl(webContents.getURL()) && permission === "geolocation");
    });
    ipcMain.handle("gres:desktop-google-sign-in", () => beginDesktopGoogleSignIn());
    createWindow();
    if (process.env.APPIMAGE) {
      try {
        const { autoUpdater } = require("electron-updater");
        autoUpdater.checkForUpdatesAndNotify().catch(() => {});
      } catch { /* package-manager installs do not use the AppImage updater */ }
    }
  });
  app.on("activate", () => { if (BrowserWindow.getAllWindows().length === 0) createWindow(); });
}

app.on("window-all-closed", () => app.quit());
