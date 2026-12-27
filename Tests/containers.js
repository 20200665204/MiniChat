// Exercise the exact init and GeckoView navigation snippets in the packaged app.
const fs = require("node:fs");
const assert = require("node:assert/strict");
const vm = require("node:vm");
const [chrome,nav] = process.argv.slice(2).map(f=>fs.readFileSync(f,'utf8'));
const config = chrome.slice(chrome.indexOf('// MiniChat:'),chrome.indexOf('this._frozenSettings ='));
const guard = chrome.slice(chrome.indexOf('    if (window.name.startsWith("MiniChatGemini-") &&'),chrome.indexOf('    window.document.documentElement.appendChild(browser);'));
const navInit = nav.slice(nav.indexOf('    if (this.settings.sessionContextId !== null)'),nav.indexOf('    // There may be a GeckoViewNavigation'));
assert(config && guard && navInit);
function open(name, skip=false) {
  const attrs = new Map();
  const ctx = vm.createContext({window:{name}, initData:{settings:{sessionContextId:null,unsafeSessionContextId:null}},
    browser:{setAttribute:(k,v)=>attrs.set(k,v),getAttribute:k=>attrs.get(k)}});
  vm.runInContext(config,ctx);
  ctx.settings = ctx._settings;
  if (!skip) vm.runInContext(navInit,ctx);
  vm.runInContext(guard,ctx);
  return attrs.get("geckoViewSessionContextId");
}
assert.equal(open('MiniChatGPT-01'),undefined);
assert.equal(open('MiniChatGemini-01'),'gvctx67656d696e69');
assert.equal(open('MiniChatGemini-02'),open('MiniChatGemini-01'));
assert.equal(open('MiniChatGPT-02'),undefined);
assert.throws(()=>open('MiniChatGemini-03',true),/missing Gemini container/);
console.log('PASS: existing ChatGPT storage, separate persistent Gemini context and missing-context guard');
