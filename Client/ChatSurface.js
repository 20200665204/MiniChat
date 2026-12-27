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
  `
};

function miniChatSurface(actor, options) {
  const result = (state, rows = []) => ({state, rows});
  const win = actor.contentWindow;
  if (!win || win !== win.top) return result("waiting");
  const doc = win.document;
  const loc = doc.location;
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
  if (actor.miniSheet && (!ready || !options.enabled)) {
    utils.removeSheetUsingURIString(actor.miniSheet, utils.USER_SHEET);
    actor.miniSheet = null;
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
  if (ready && !actor.miniSheet) {
    const uri = "data:text/css;charset=utf-8," + encodeURIComponent(miniStyles[options.provider]);
    try {
      utils.loadSheetUsingURIString(uri, utils.USER_SHEET);
      actor.miniSheet = uri;
    } catch { /* History can still load if a style is unsupported. */ }
  }
  if (!options.list) return result(ready ? "ready" : "waiting");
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
      if (rows.length >= 150) return result(ready || rows.length ? "ready" : "waiting", rows);
    }
  }
  return result(ready || rows.length ? "ready" : "waiting", rows);
}
