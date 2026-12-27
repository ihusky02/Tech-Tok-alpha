/* SPDX-License-Identifier: GPL-3.0-or-later */
/* Tech-Tok Content Script - Input focus reporting & native Maliit keyboard insertion */
(function () {
  if (window.__techTokContentLoaded) return;
  window.__techTokContentLoaded = true;

  const NON_TEXT_TYPES = {
    button: 1, submit: 1, reset: 1, checkbox: 1, radio: 1,
    file: 1, hidden: 1, image: 1, range: 1, color: 1
  };

  let lastFocusedEl = null;
  let lastStateKey = "";

  function deepActiveElement() {
    let el = document.activeElement;
    while (el && el.shadowRoot && el.shadowRoot.activeElement) {
      el = el.shadowRoot.activeElement;
    }
    return el;
  }

  function isEditable(el) {
    if (!el || !el.tagName) return false;
    const tag = el.tagName.toUpperCase();
    if (tag === "TEXTAREA") return !el.readOnly && !el.disabled;
    if (tag === "INPUT") {
      const tp = (el.type || "text").toLowerCase();
      return !NON_TEXT_TYPES[tp] && !el.readOnly && !el.disabled;
    }
    return !!el.isContentEditable;
  }

  function reportFocus() {
    const el = deepActiveElement();
    const ed = isEditable(el);
    if (ed) lastFocusedEl = el;
    const placeholder = ed ? String(el.placeholder || el.getAttribute("aria-label") || "").slice(0, 60) : "";
    const isPassword = ed && el.tagName.toUpperCase() === "INPUT" && (el.type || "").toLowerCase() === "password";
    const key = (ed ? "1" : "0") + "|" + placeholder + "|" + (isPassword ? "1" : "0");
    if (key === lastStateKey) return;
    lastStateKey = key;
    try {
      chrome.runtime.sendMessage({
        type: "focus",
        focused: ed,
        placeholder: placeholder,
        isPassword: isPassword
      }).catch(() => {});
    } catch (e) {}
  }

  window.addEventListener("focusin", () => setTimeout(reportFocus, 20), true);
  window.addEventListener("focusout", () => setTimeout(reportFocus, 60), true);
  window.addEventListener("click", () => setTimeout(reportFocus, 60), true);
  window.addEventListener("touchend", () => setTimeout(reportFocus, 80), true);

  (function keepAlive() {
    if (window !== window.top) return;
    try {
      const p = chrome.runtime.connect({ name: "techtok-keepalive" });
      p.onDisconnect.addListener(() => setTimeout(keepAlive, 1500));
    } catch (e) {
      setTimeout(keepAlive, 3000);
    }
  })();

  function setNativeValue(el, val) {
    const proto = el.tagName === "TEXTAREA" ? HTMLTextAreaElement.prototype : HTMLInputElement.prototype;
    const desc = Object.getOwnPropertyDescriptor(proto, "value");
    if (desc && typeof desc.set === "function") {
      desc.set.call(el, val);
    } else {
      el.value = val;
    }
  }

  function insertTextInto(el, text) {
    if (!el) return;
    try { el.focus(); } catch (e) {}
    const isInput = el.tagName === "INPUT" || el.tagName === "TEXTAREA";
    const before = isInput ? el.value : null;
    let ok = false;
    try {
      ok = document.execCommand("insertText", false, text);
    } catch (e) {}
    if (isInput && (!ok || el.value === before)) {
      const start = typeof el.selectionStart === "number" ? el.selectionStart : el.value.length;
      const end = typeof el.selectionEnd === "number" ? el.selectionEnd : el.value.length;
      const next = el.value.slice(0, start) + text + el.value.slice(end);
      setNativeValue(el, next);
      try { el.setSelectionRange(start + text.length, start + text.length); } catch (e) {}
      try {
        el.dispatchEvent(new InputEvent("input", { bubbles: true, composed: true, data: text, inputType: "insertText" }));
      } catch (e) {
        el.dispatchEvent(new Event("input", { bubbles: true, composed: true }));
      }
      el.dispatchEvent(new Event("change", { bubbles: true, composed: true }));
    }
  }

  function deleteCharsFrom(el, count) {
    if (!el || count <= 0) return;
    try { el.focus(); } catch (e) {}
    const isInput = el.tagName === "INPUT" || el.tagName === "TEXTAREA";
    if (isInput) {
      let start = typeof el.selectionStart === "number" ? el.selectionStart : el.value.length;
      let end = typeof el.selectionEnd === "number" ? el.selectionEnd : el.value.length;
      if (start === end) {
        start = Math.max(0, start - count);
      }
      const next = el.value.slice(0, start) + el.value.slice(end);
      setNativeValue(el, next);
      try { el.setSelectionRange(start, start); } catch (e) {}
      el.dispatchEvent(new Event("input", { bubbles: true, composed: true }));
      el.dispatchEvent(new Event("change", { bubbles: true, composed: true }));
      return;
    }
    for (let i = 0; i < count; i++) {
      try { document.execCommand("delete", false, null); } catch (e) {}
    }
  }

  function sendEnter(el) {
    if (!el) return;
    try { el.focus(); } catch (e) {}
    const opts = { key: "Enter", code: "Enter", keyCode: 13, which: 13, bubbles: true, cancelable: true };
    el.dispatchEvent(new KeyboardEvent("keydown", opts));
    el.dispatchEvent(new KeyboardEvent("keypress", opts));
    el.dispatchEvent(new KeyboardEvent("keyup", opts));
    const form = el.form || (el.closest ? el.closest("form") : null);
    if (form) {
      const btn = form.querySelector("button[type='submit'], input[type='submit']");
      if (btn && !btn.disabled) {
        btn.click();
      } else if (typeof form.requestSubmit === "function") {
        try { form.requestSubmit(); } catch (e) {}
      }
    }
  }

  chrome.runtime.onMessage.addListener((msg) => {
    if (!msg || msg.type !== "im_cmd" || !msg.cmd) return;
    const cmd = msg.cmd;
    const el = isEditable(deepActiveElement()) ? deepActiveElement() : lastFocusedEl;
    if (cmd.op === "type" && cmd.text) {
      insertTextInto(el, String(cmd.text));
    } else if (cmd.op === "backspace") {
      deleteCharsFrom(el, Math.max(1, Number(cmd.count || 1)));
    } else if (cmd.op === "enter") {
      sendEnter(el);
    } else if (cmd.op === "blur") {
      if (el && typeof el.blur === "function") {
        try { el.blur(); } catch (e) {}
      }
      lastFocusedEl = null;
      lastStateKey = "0||0";
    }
  });
})();
