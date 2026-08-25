"use strict";

const { contextBridge, ipcRenderer } = require("electron");

contextBridge.exposeInMainWorld("GRES_DESKTOP", Object.freeze({
  platform: "linux",
  beginGoogleSignIn: () => ipcRenderer.invoke("gres:desktop-google-sign-in"),
}));
