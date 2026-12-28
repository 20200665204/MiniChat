// Exercise the exact init and GeckoView navigation snippets in the packaged app.
const fs = require("node:fs");
const assert = require("node:assert/strict");
const vm = require("node:vm");
const [chrome,nav] = process.argv.slice(2).map(f=>fs.readFileSync(f,'utf8'));
const config = chrome.slice(chrome.indexOf('// MiniChat:'),chrome.indexOf('this._frozenSettings ='));
const guard = chrome.slice(chrome.indexOf('    if (miniGoogleContext &&'),chrome.indexOf('    window.document.documentElement.appendChild(browser);'));
const navInit = nav.slice(nav.indexOf('    if (this.settings.sessionContextId !== null)'),nav.indexOf('    // There may be a GeckoViewNavigation'));
assert(config && guard && navInit);
function open(name, {skip=false, buildIDOverride=null}={}) {
  const attrs = new Map();
  const ctx = vm.createContext({
    window:{name},
    initData:{settings:{sessionContextId:null,unsafeSessionContextId:null,buildIDOverride}},
    browser:{setAttribute:(k,v)=>attrs.set(k,v),getAttribute:k=>attrs.get(k)}
  });
  vm.runInContext(config,ctx);
  ctx.settings = ctx._settings;
  if (!skip) vm.runInContext(navInit,ctx);
  vm.runInContext(guard,ctx);
  return {contextId: attrs.get("geckoViewSessionContextId"), buildIDOverride: ctx._settings.buildIDOverride};
}
assert.equal(open('MiniChatGPT-01').contextId,undefined);
assert.equal(open('MiniChatGemini-01').contextId,'gvctx67656d696e69');
assert.equal(open('MiniChatGoogle-01').contextId,'gvctx67656d696e69');
assert.equal(open('MiniChatGoogle-02').contextId,open('MiniChatGemini-01').contextId);
const popup = open('a1b2c3d4e5f6', {buildIDOverride:'minichat-ctx:gvctx67656d696e69'});
assert.equal(popup.contextId,'gvctx67656d696e69');
assert.equal(popup.buildIDOverride,null);
assert.equal(open('a1b2c3d4e5f6').contextId,undefined);
assert.equal(open('MiniChatGPT-02').contextId,undefined);
assert.throws(()=>open('MiniChatGemini-03',{skip:true}),/missing Google container/);
assert.throws(()=>open('MiniChatGoogle-03',{skip:true}),/missing Google container/);
assert.throws(()=>open('a1b2c3d4e5f6',{skip:true,buildIDOverride:'minichat-ctx:gvctx67656d696e69'}),/missing Google container/);
console.log('PASS: existing ChatGPT storage, shared persistent Google context, popup context inheritance and missing-context guard');
