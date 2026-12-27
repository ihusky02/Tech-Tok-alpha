/* SPDX-License-Identifier: GPL-3.0-or-later */
/* Tech-Tok MV3 UX Bridge - Navigation & native Maliit keyboard relay */
importScripts("config.js");

const BRIDGE = typeof TECHTOK_BRIDGE_URL === "string" ? TECHTOK_BRIDGE_URL : "http://127.0.0.1:19451";
let pollingActive = false;
let lastFocusTabId = null;
let lastFocusFrameId = null;

async function postBridge(path, payload) {
  try {
    await fetch(BRIDGE + path, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(payload || {})
    });
  } catch (e) {
    // Bridge may be starting up
  }
}

async function getActiveTab() {
  const tabs = await chrome.tabs.query({ active: true, lastFocusedWindow: true });
  return tabs && tabs.length > 0 ? tabs[0] : null;
}

async function pushTabState() {
  const tab = await getActiveTab();
  if (!tab) return;
  await postBridge("/ext/state", {
    url: tab.url || "",
    title: tab.title || "Tech-Tok",
    canGoBack: true,
    canGoForward: false
  });
}

async function executeCommand(cmd) {
  if (!cmd || !cmd.op) return;
  const tab = await getActiveTab();
  if (!tab || typeof tab.id !== "number") return;

  if (cmd.op === "navigate" && cmd.url) {
    await chrome.tabs.update(tab.id, { url: String(cmd.url) });
    return;
  }
  if (cmd.op === "back") {
    try {
      await chrome.tabs.goBack(tab.id);
    } catch (e) {}
    return;
  }
  if (cmd.op === "reload") {
    try {
      await chrome.tabs.reload(tab.id);
    } catch (e) {}
    return;
  }
  if (cmd.op === "type" || cmd.op === "backspace" || cmd.op === "enter" || cmd.op === "tab" || cmd.op === "blur") {
    const targetTabId = typeof lastFocusTabId === "number" ? lastFocusTabId : tab.id;
    const opts = typeof lastFocusFrameId === "number" ? { frameId: lastFocusFrameId } : undefined;
    try {
      await chrome.tabs.sendMessage(targetTabId, { type: "im_cmd", cmd: cmd }, opts);
    } catch (e) {
      try {
        await chrome.tabs.sendMessage(tab.id, { type: "im_cmd", cmd: cmd });
      } catch (e2) {}
    }
  }
}

async function pollLoop() {
  if (pollingActive) return;
  pollingActive = true;
  while (true) {
    try {
      const resp = await fetch(BRIDGE + "/ext/poll", { method: "GET", cache: "no-store" });
      if (resp.ok) {
        const data = await resp.json();
        const cmds = Array.isArray(data.commands) ? data.commands : [];
        for (let i = 0; i < cmds.length; i++) {
          await executeCommand(cmds[i]);
        }
      } else {
        await new Promise((r) => setTimeout(r, 800));
      }
    } catch (e) {
      await new Promise((r) => setTimeout(r, 1000));
    }
  }
}

chrome.runtime.onMessage.addListener((msg, sender) => {
  if (!msg || !msg.type) return;
  if (msg.type === "focus") {
    if (msg.focused && sender && sender.tab && typeof sender.tab.id === "number") {
      lastFocusTabId = sender.tab.id;
      lastFocusFrameId = typeof sender.frameId === "number" ? sender.frameId : null;
    } else if (!msg.focused && sender && sender.tab && sender.tab.id === lastFocusTabId) {
      lastFocusTabId = null;
      lastFocusFrameId = null;
    }
    postBridge("/ext/focus", {
      focused: !!msg.focused,
      placeholder: String(msg.placeholder || ""),
      isPassword: !!msg.isPassword
    });
  }
});

chrome.runtime.onConnect.addListener((port) => {
  if (port && port.name === "techtok-keepalive") {
    port.onDisconnect.addListener(() => {});
  }
});

chrome.tabs.onUpdated.addListener((_tabId, info) => {
  if (info.url || info.title || info.status === "complete") {
    pushTabState();
  }
});

chrome.tabs.onActivated.addListener(() => {
  pushTabState();
});

chrome.alarms.create("techtok-keepalive", { periodInMinutes: 1 });
chrome.alarms.onAlarm.addListener(() => {
  pushTabState();
  pollLoop();
});

pushTabState();
pollLoop();
