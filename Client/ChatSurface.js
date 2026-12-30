// SPDX-License-Identifier: MPL-2.0
// A top frame actor owns a per-document user sheet. It only returns the
// labels and canonical paths of sidebar links; never read chat bodies or input.
const miniStyles = {
  chatGPT: `
    :root { --sidebar-width: 0px !important; --sidebar-rail-width: 0px !important; --header-height: 0px !important }
    #stage-sidebar-tiny-bar, #page-header, header[data-testid="page-header"],
    [data-testid="create-new-chat-button"], [data-testid="open-sidebar-button"] { display:none !important }
    #stage-sidebar {
      position:fixed !important; top:0 !important; left:0 !important; width:260px !important; height:100vh !important;
      opacity:0 !important; visibility:hidden !important; pointer-events:none !important; z-index:-1 !important;
      clip-path:inset(100%) !important
    }
    main, #thread-bottom-container { min-width:0 !important }
    #thread-bottom-container, #thread-bottom-container form { max-width:100% !important }
    form:has(#prompt-textarea) { margin-inline:auto !important; width:100% !important; max-width:760px !important }
    form:has(#prompt-textarea) [data-composer-surface],
    form:has(#prompt-textarea) .bg-token-composer-surface {
      border-radius:26px !important; box-shadow:none !important;
      background:light-dark(#f3f3f5,#29292c) !important
    }
    #prompt-textarea { font-size:17px !important; line-height:1.45 !important }
    [data-message-author-role="user"] .user-message-bubble { border-radius:21px !important }
    [data-message-author-role] { font-size:16px !important; min-width:0 !important }
    [data-message-author-role] p { overflow-wrap:anywhere !important }
    [data-message-author-role] pre { overflow-x:auto !important }
  `,
  gemini: `
    :is(top-bar-actions, bard-header):not(:has(rich-textarea, textarea)),
    .top-bar:has([data-test-id="bard-mode-menu-button"]), .top-bar:has(model-selector),
    button[data-test-id="side-nav-menu-button"] { display:none !important }
    :is(bard-sidenav, side-navigation-v2, mat-sidenav, mat-drawer.mat-drawer-side,
        .bard-sidenav-container > .sidenav):not(:has(rich-textarea, textarea)) {
      position:fixed !important; top:0 !important; left:0 !important; width:260px !important; height:100vh !important;
      opacity:0 !important; visibility:hidden !important; pointer-events:none !important; z-index:-1 !important;
      clip-path:inset(100%) !important
    }
    mat-sidenav-content, mat-drawer-content, .mat-drawer-content {
      margin-inline:0 !important; width:100% !important; min-width:0 !important
    }
    input-container, .input-area-container { max-width:min(100%,760px) !important; margin-inline:auto !important }
    .input-area:has(rich-textarea), .text-input-field:has(rich-textarea) {
      background:light-dark(#eef3fb,#232832) !important; border-radius:26px !important;
      box-shadow:none !important; border-color:transparent !important
    }
    rich-textarea [contenteditable=true] { font-size:17px !important; line-height:1.45 !important }
    .greeting-title, .greeting-text {
      background:linear-gradient(112deg,#1682f8,#8061e5) !important;
      background-clip:text !important; color:transparent !important
    }
    .suggestion-chip, .prompt-suggestion { border-radius:18px !important }
    message-content, user-query { min-width:0 !important; overflow-wrap:anywhere !important }
    message-content pre { overflow-x:auto !important }
  `,
  driveMobile: `
    header, [role="banner"], [data-minichat-drive-bar="1"] {
      background-color:light-dark(#f8fafd,#1e1f20) !important;
      color:light-dark(#1f1f1f,#e3e3e3) !important;
      box-shadow:none !important;
      border-bottom:0.5px solid rgba(128,128,128,0.18) !important
    }
    [data-minichat-drive-bar="1"] * {
      color:inherit !important
    }
    .goog-menu, [role="menu"], [role="listbox"] {
      height:auto !important;
      max-height:min(72vh,420px) !important;
      min-width:168px !important;
      overflow-x:hidden !important;
      overflow-y:auto !important;
      clip:auto !important;
      clip-path:none !important;
      z-index:2147483000 !important;
      border-radius:12px !important;
      border:0.5px solid rgba(128,128,128,0.22) !important;
      box-shadow:0 8px 28px rgba(0,0,0,0.16) !important;
      outline:none !important;
      padding-block:6px !important
    }
    .goog-menu *:focus, [role="menu"] *:focus, [role="menuitem"]:focus {
      outline:none !important
    }
    .goog-menuitem, .goog-menuitem-content, [role="menuitem"] {
      height:auto !important;
      min-height:40px !important;
      white-space:nowrap !important
    }
  `
};

const miniSheetURIs = {
  chatGPT: "data:text/css;charset=utf-8," + encodeURIComponent(miniStyles.chatGPT),
  gemini: "data:text/css;charset=utf-8," + encodeURIComponent(miniStyles.gemini),
  driveMobile: "data:text/css;charset=utf-8," + encodeURIComponent(miniStyles.driveMobile)
};

function stopMiniEarlyObserver(actor) {
  if (actor.miniEarlyObserver) {
    try { actor.miniEarlyObserver.disconnect(); } catch {}
    actor.miniEarlyObserver = null;
  }
  if (actor.miniEarlyTimer && actor.contentWindow && typeof actor.contentWindow.clearTimeout === "function") {
    try { actor.contentWindow.clearTimeout(actor.miniEarlyTimer); } catch {}
  }
  actor.miniEarlyTimer = null;
}

function loadMiniSheet(actor, utils, styleKey) {
  const uri = miniSheetURIs[styleKey];
  if (!uri || !utils) return;
  if (actor.miniSheet === uri) return;
  if (actor.miniSheet) {
    try { utils.removeSheetUsingURIString(actor.miniSheet, utils.USER_SHEET); } catch {}
    actor.miniSheet = null;
  }
  try {
    utils.loadSheetUsingURIString(uri, utils.USER_SHEET);
    actor.miniSheet = uri;
  } catch { /* Keep site usable if sheet injection fails. */ }
}

function removeMiniSheet(actor, utils) {
  if (!actor.miniSheet || !utils) return;
  try { utils.removeSheetUsingURIString(actor.miniSheet, utils.USER_SHEET); } catch {}
  actor.miniSheet = null;
}

function computeMiniRowsHash(rows) {
  let h = 2166136261 >>> 0;
  for (let i = 0; i < rows.length; i++) {
    const r = rows[i];
    const line = r.url + "\t" + r.title + "\t" + r.section + "\n";
    for (let j = 0; j < line.length; j++) {
      h ^= line.charCodeAt(j);
      h = Math.imul(h, 16777619) >>> 0;
    }
  }
  return rows.length + ":" + h.toString(36);
}

// 在 DOMContentLoaded / pageshow 早期本地同步挂载样式，消除等待 Swift IPC 导致的 FOUC 闪跳
function miniChatEarlyInject(actor) {
  const win = actor && actor.contentWindow;
  const doc = win && win === win.top ? win.document : null;
  if (!win || !doc || actor.miniOptOut === true) return;
  const loc = doc.location;
  if (!loc || loc.protocol !== "https:") return;
  const utils = win.windowUtils;
  if (!utils) return;

  if (loc.origin === "https://drive.google.com" &&
      /^\/drive\/(?:u\/\d+\/)?mobile(?:\/|$)/.test(loc.pathname)) {
    normalizeDriveMobileTopBar(win, doc);
    loadMiniSheet(actor, utils, "driveMobile");
    return;
  }

  let provider = null;
  if (loc.origin === "https://chatgpt.com" &&
      /^\/(?:c\/[\w-]+|g\/[\w-]+(?:\/(?:c\/[\w-]+|project))?)?\/?$/.test(loc.pathname)) {
    provider = "chatGPT";
  } else if (loc.origin === "https://gemini.google.com" &&
      /^\/(?:u\/\d+\/)?app(?:\/[\w-]+)?\/?$/.test(loc.pathname)) {
    provider = "gemini";
  }
  if (!provider) return;

  const excluded = 'article, [data-message-author-role], message-content, user-query';
  const visible = el => el && !el.closest(excluded) && el.getClientRects().length > 0;
  const composerSel = provider === "gemini"
    ? 'rich-textarea [contenteditable=true], textarea[data-test-id="input-area"]'
    : '#prompt-textarea';

  const tryApply = () => {
    if (actor.miniOptOut === true) {
      stopMiniEarlyObserver(actor);
      return true;
    }
    const signedOut = Boolean(doc.querySelector('input[type="password"]')) ||
      Array.from(doc.querySelectorAll('[data-testid="login-button"], [data-testid="signup-button"], a[href*="accounts.google.com/ServiceLogin"]')).some(visible);
    if (signedOut) {
      stopMiniEarlyObserver(actor);
      return true;
    }
    if (doc.querySelector(composerSel)) {
      loadMiniSheet(actor, utils, provider);
      stopMiniEarlyObserver(actor);
      return true;
    }
    return false;
  };

  if (tryApply()) return;
  if (actor.miniEarlyObserver || typeof win.MutationObserver !== "function" || !doc.documentElement) return;
  let scheduled = false;
  const observer = new win.MutationObserver(() => {
    if (scheduled) return;
    scheduled = true;
    const run = () => {
      scheduled = false;
      tryApply();
    };
    if (typeof win.requestAnimationFrame === "function") {
      win.requestAnimationFrame(run);
    } else {
      run();
    }
  });
  try {
    observer.observe(doc.documentElement, { childList: true, subtree: true });
    actor.miniEarlyObserver = observer;
    if (typeof win.setTimeout === "function") {
      actor.miniEarlyTimer = win.setTimeout(() => stopMiniEarlyObserver(actor), 2500);
    }
  } catch {
    stopMiniEarlyObserver(actor);
  }
}

function parseMiniCssRgba(raw) {
  if (typeof raw !== "string") return null;
  const m = raw.match(/rgba?\(\s*(\d+(?:\.\d+)?)\s*[\s,]\s*(\d+(?:\.\d+)?)\s*[\s,]\s*(\d+(?:\.\d+)?)(?:\s*[,/]\s*(\d+(?:\.\d+)?))?\s*\)/i);
  if (!m) return null;
  const a = m[4] === undefined ? 1 : Number(m[4]);
  if (!(a > 0.02)) return null;
  return [
    Math.max(0, Math.min(255, Math.round(Number(m[1])))),
    Math.max(0, Math.min(255, Math.round(Number(m[2])))),
    Math.max(0, Math.min(255, Math.round(Number(m[3])))),
    Math.max(0, Math.min(1, a))
  ];
}

function normalizeDriveMobileTopBar(win, doc) {
  try {
    if (typeof win.getComputedStyle !== "function" || typeof doc.elementsFromPoint !== "function" || !(win.innerWidth > 0)) return;
    const w = win.innerWidth;
    const hits = doc.elementsFromPoint(Math.min(88, Math.floor(w * 0.25)), 18) || [];
    for (const el of hits) {
      if (!el || el === doc.body || el === doc.documentElement || typeof el.getBoundingClientRect !== "function") continue;
      const rect = el.getBoundingClientRect();
      if (rect.top <= 4 && rect.height >= 36 && rect.height <= 76 && rect.width >= w * 0.85) {
        const bg = parseMiniCssRgba(win.getComputedStyle(el).backgroundColor);
        if (bg && bg[3] >= 0.4) {
          const lum = (0.299 * bg[0] + 0.587 * bg[1] + 0.114 * bg[2]) / 255;
          const spread = Math.max(bg[0], bg[1], bg[2]) - Math.min(bg[0], bg[1], bg[2]);
          if (spread <= 18 && lum >= 0.32 && lum <= 0.72) {
            el.setAttribute("data-minichat-drive-bar", "1");
          }
        }
        break;
      }
    }
  } catch { /* Non-fatal DOM inspection */ }
}

function sampleMiniTopBarColor(win, doc) {
  try {
    if (typeof win.getComputedStyle !== "function" || typeof doc.elementsFromPoint !== "function" || !(win.innerWidth > 0)) {
      return null;
    }
    const w = win.innerWidth;
    const sampleX = Math.max(12, Math.min(88, Math.floor(w * 0.24)));
    const rawHits = (doc.elementsFromPoint(sampleX, 4) || []).concat(doc.elementsFromPoint(sampleX, 16) || []);
    const layers = [];
    const seen = new Set();
    for (const el of rawHits) {
      if (!el || seen.has(el)) continue;
      seen.add(el);
      if (el !== doc.body && el !== doc.documentElement && typeof el.getBoundingClientRect === "function") {
        const rect = el.getBoundingClientRect();
        if (rect.width < w * 0.58 || rect.top > 16 || rect.bottom < 12) continue;
      }
      const parsed = parseMiniCssRgba(win.getComputedStyle(el).backgroundColor);
      if (parsed) {
        layers.push(parsed);
        if (parsed[3] >= 0.98) break;
      }
    }
    for (const root of [doc.body, doc.documentElement]) {
      if (!root || seen.has(root)) continue;
      const parsed = parseMiniCssRgba(win.getComputedStyle(root).backgroundColor);
      if (parsed) {
        layers.push(parsed);
        if (parsed[3] >= 0.98) break;
      }
    }
    if (!layers.length) return null;
    const darkScheme = typeof win.matchMedia === "function" && win.matchMedia("(prefers-color-scheme: dark)").matches;
    let base = darkScheme ? [18, 18, 18] : [255, 255, 255];
    for (let i = layers.length - 1; i >= 0; i--) {
      const [r, g, b, a] = layers[i];
      base = [
        Math.round(r * a + base[0] * (1 - a)),
        Math.round(g * a + base[1] * (1 - a)),
        Math.round(b * a + base[2] * (1 - a))
      ];
    }
    return base;
  } catch {
    return null;
  }
}

function miniChatSurface(actor, options) {
  const win = actor.contentWindow;
  const doc = win && win === win.top ? win.document : null;
  const result = (state, rows = [], bg = null, extra = null) => {
    const out = bg ? {state, rows, bg} : {state, rows};
    if (extra) Object.assign(out, extra);
    return out;
  };
  if (!win || !doc) return result("waiting");
  const loc = doc.location;
  if (options.provider === "google") {
    const trustedGoogle = loc.protocol === "https:" && (
      loc.hostname === "antigravity.google.com" ||
      loc.hostname === "drive.google.com" ||
      loc.hostname === "docs.google.com" ||
      loc.hostname === "sheets.google.com" ||
      loc.hostname === "slides.google.com" ||
      loc.hostname === "photos.google.com"
    );
    const utils = win.windowUtils;
    const isDriveMobile = loc.origin === "https://drive.google.com" &&
      /^\/drive\/(?:u\/\d+\/)?mobile(?:\/|$)/.test(loc.pathname);
    if (actor.miniSheet && (!trustedGoogle || !isDriveMobile || !options.enabled)) {
      removeMiniSheet(actor, utils);
    }
    if (!trustedGoogle) return result("waiting");
    if (isDriveMobile && options.enabled) {
      normalizeDriveMobileTopBar(win, doc);
      loadMiniSheet(actor, utils, "driveMobile");
    }
    return result("ready", [], sampleMiniTopBarColor(win, doc));
  }
  const gem = options.provider === "gemini";
  const match = gem
    ? loc.origin === "https://gemini.google.com" && /^\/(?:u\/\d+\/)?app(?:\/[\w-]+)?\/?$/.test(loc.pathname)
    : options.provider === "chatGPT" && loc.origin === "https://chatgpt.com" &&
      /^\/(?:c\/[\w-]+|g\/[\w-]+(?:\/(?:c\/[\w-]+|project))?)?\/?$/.test(loc.pathname);
  // A late reply must not open a menu or collect results for another session.
  const normPath = p => typeof p === "string" ? (p.length > 1 ? p.replace(/\/+$/, "") : p) : "";
  if (match && normPath(options.path) !== normPath(loc.pathname)) return result("waiting");
  const excluded = 'article, [data-message-author-role], message-content, user-query';
  const visible = el => el && !el.closest(excluded) && el.getClientRects().length > 0;
  const signedOut = match && (doc.querySelector('input[type="password"]') ||
    Array.from(doc.querySelectorAll('[data-testid="login-button"], [data-testid="signup-button"], a[href*="accounts.google.com/ServiceLogin"]')).some(visible));
  const composer = gem ? 'rich-textarea [contenteditable=true], textarea[data-test-id="input-area"]' : '#prompt-textarea';
  const ready = match && !signedOut && doc.querySelector(composer);
  const utils = win.windowUtils;
  if (!options.enabled) {
    actor.miniOptOut = true;
    stopMiniEarlyObserver(actor);
  } else {
    actor.miniOptOut = false;
  }
  if (actor.miniSheet && (!ready || !options.enabled)) {
    removeMiniSheet(actor, utils);
  }
  if (!match) return result("waiting");
  if (signedOut) return result("signin");

  const selector = gem
    ? 'bard-sidenav, side-navigation-v2, mat-sidenav, .conversation-items-container, conversations-list, recent-conversations, nav, [role="navigation"]'
    : '#stage-sidebar, #history, nav, [role="navigation"], [data-testid="history-sidebar"], [data-testid="sidebar"], [data-testid="sidebar-history"]';
  if (!options.enabled) {
    if (!options.history) return result("site");
    // An expanded desktop menu must never be toggled shut. Only use actual
    // navigation buttons, never links, account controls or chat content.
    const buttons = gem
      ? 'button[data-test-id="side-nav-menu-button"], button[aria-label="展开菜单"], button[aria-label="Expand menu"], button[aria-label="主菜单"], button[aria-label="Main menu"]'
      : 'button[data-testid="open-sidebar-button"], button[data-testid="mobile-sidebar-toggle-button"], button[aria-label="打开边栏"], button[aria-label="打开侧边栏"], button[aria-label="Open sidebar"]';
    if (Array.from(doc.querySelectorAll(selector)).some(side =>
      !side.closest(excluded) && Array.from(side.querySelectorAll(gem ? 'a[href*="/app/"]' : 'a[href*="/c/"]')).some(visible))) return result("site");
    const button = Array.from(doc.querySelectorAll(buttons)).find(visible);
    if (!button || button.disabled) return result("waiting");
    if (button.getAttribute("aria-expanded") !== "true") button.click();
    return result("site");
  }
  if (ready) {
    stopMiniEarlyObserver(actor);
    loadMiniSheet(actor, utils, options.provider);
  }
  if (!options.list) return result(ready ? "ready" : "waiting", [], sampleMiniTopBarColor(win, doc));
  // A provider can render its history before mounting the composer.
  const sectionNames = new Map([
    ["置顶","置顶"],["已置顶","置顶"],["pinned","置顶"],
    ["今天","今天"],["today","今天"],["昨天","昨天"],["yesterday","昨天"],
    ["近 7 天","近 7 天"],["previous 7 days","近 7 天"],["近 30 天","近 30 天"],["previous 30 days","近 30 天"],
    ["最近","最近对话"],["最近对话","最近对话"],["recent","最近对话"],["chats","最近对话"],["对话","最近对话"]
  ]);
  const monthSection = text => {
    if (/^\d{4}\s*年\s*\d{1,2}\s*月$/.test(text)) return text;
    if (/^(?:January|February|March|April|May|June|July|August|September|October|November|December)(?:\s+\d{4})?$/i.test(text)) {
      return text.charAt(0).toUpperCase() + text.slice(1);
    }
    return "";
  };
  const seen = new Set();
  const rows = [];
  for (const sidebar of doc.querySelectorAll(selector)) {
    if (sidebar.closest('article, [data-message-author-role], message-content')) continue;
    let section = "";
    for (const el of sidebar.querySelectorAll('h2, h3, [role="heading"], a[href]')) {
      if (el.localName !== "a") {
        const heading = el.textContent.trim();
        section = sectionNames.get(heading.toLowerCase()) || monthSection(heading);
        continue;
      }
      if (el.closest('article, [data-message-author-role], message-content, user-query')) continue;
      if (el.origin !== loc.origin || el.username || el.password) continue;
      const path = el.pathname;
      if (gem ? !/^\/(?:u\/\d+\/)?app\/[\w-]+\/?$/.test(path) : !/^\/(?:g\/[\w-]+\/)?c\/[\w-]+\/?$/.test(path)) continue;
      if (gem && path.split("/app/")[0] !== loc.pathname.split(/\/app(?:\/|$)/)[0]) continue;
      const url = loc.origin + path;
      if (seen.has(url)) continue;
      const label = el.querySelector('.conversation-title, [data-test-id="conversation-title"], .truncate') || el;
      const title = (label.textContent.trim() || el.getAttribute("aria-label") || el.getAttribute("title") || "").trim().replace(/\s+/g," ").slice(0,150);
      if (!title) continue;
      seen.add(url);
      rows.push({url, title, section});
      if (rows.length >= 150) break;
    }
    if (rows.length >= 150) break;
  }
  const state = ready || rows.length ? "ready" : "waiting";
  const bg = sampleMiniTopBarColor(win, doc);
  const hash = rows.length ? computeMiniRowsHash(rows) : "";
  if (hash && typeof options.hash === "string" && options.hash === hash) {
    return result(state, [], bg, { hash, unchanged: true });
  }
  return result(state, rows, bg, hash ? { hash } : null);
}
