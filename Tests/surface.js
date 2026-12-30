// Test the packed, signed-resource inputs without user data or external APIs.
const fs = require("node:fs");
const assert = require("node:assert/strict");
const vm = require("node:vm");
const [chrome,actor]=process.argv.slice(2).map(x=>fs.readFileSync(x,"utf8"));
assert(chrome.includes("installMiniChatPanel(window, browser, EventDispatcher)"));
assert(chrome.includes("DOMContentLoaded: { mozSystemGroup: true }"));
assert(actor.includes("return miniChatSurface(this, message.data)"));
assert(actor.includes("miniChatEarlyInject(this)"));
const ctx=vm.createContext({});
vm.runInContext(chrome.slice(chrome.indexOf("function installMiniChatPanel(")),ctx);
vm.runInContext(actor.slice(actor.indexOf("const miniStyles =")),ctx);
function example(provider,pathname) {
  const gem=provider==="gemini";
  const origin=gem?"https://gemini.google.com":"https://chatgpt.com";
  const path=gem?"/u/1/app/abcd":"/c/test-1";
  const state={loaded:0,clicked:0,composer:true,password:false,expanded:false,loadedList:true,visibleList:false,login:false};
  const link=(p,o=origin)=>({localName:"a",getClientRects(){return state.visibleList?[1]:[]},closest(){return false},origin:o,pathname:p,textContent:"  茶叶   做法  ",querySelector(){return null}});
  const sidebar={closest(){return false},querySelectorAll(s){
    if(!state.loadedList) return [];
    if(s.startsWith('a[')) return [link(path)];
    return [{localName:"h2",textContent:"Today"},link(path),link(path),link(path,origin+".evil.org"),
      {localName:"h2",textContent:"Pinned"},link(gem?"/u/1/app/pinned":"/c/pinned-1"),
      {localName:"h2",textContent:"2026年12月"},link(gem?"/u/1/app/dec":"/c/dec-1"),
      link("/u/2/app/x"),link("/auth/login"),link("/app/wrong"),link("/c/../evil")];
  }};
  const button={closest(){return false},getAttribute(){return String(state.expanded)},getClientRects(){return [1]},click(){state.clicked++}};
  const document={location:{origin,pathname:pathname||path},
    querySelector(s){return s.startsWith("button") ? button : s.includes("password") ? state.password : state.composer},
    querySelectorAll(s){
      if(s.includes("login-button")) return state.login?[button]:[];
      if(s.startsWith("button")) return [button];
      return [sidebar]
    }};
  const win={document,windowUtils:{USER_SHEET:1,
    loadSheetUsingURIString(uri){
      const css=decodeURIComponent(uri);
      assert(css.includes(gem?"rich-textarea":"#prompt-textarea"));
      assert(css.includes("clip-path:inset(100%)"));
      state.loaded++;
    },
    removeSheetUsingURIString(){state.loaded--}}};
  win.top=win;
  const child={contentWindow:win};
  const query=(o={})=>ctx.miniChatSurface(child,{path:document.location.pathname,provider,enabled:true,list:true,...o});
  return {query,state,origin,path,win,document};
}
for (const provider of ["gemini","chatGPT"]) {
  const {query,state,origin,path,win,document}=example(provider);
  const initial=query();
  assert.equal(initial.rows.length,3);
  assert(typeof initial.hash === "string" && initial.hash.startsWith("3:"));
  const cached=query({hash:initial.hash});
  assert.equal(cached.unchanged,true);
  assert.equal(cached.rows.length,0);
  assert.equal(initial.rows[0].url,origin+path);
  assert.equal(initial.rows[0].title,"茶叶 做法");
  assert.equal(initial.rows[0].section,"今天");
  assert.equal(initial.rows[1].section,"置顶");
  assert.equal(initial.rows[2].section,"2026年12月");
  assert.equal(query({path:path+"/"}).rows.length,3);
  if (!provider.startsWith("gem")) {
    document.location.pathname="/g/g-p-proj/project";
    assert.equal(query({path:"/g/g-p-proj/project"}).state,"ready");
    document.location.pathname=path;
  }
  assert.equal(query({list:false}).rows.length,0);
  assert.equal(state.loaded,1);
  assert.equal(state.clicked,0);
  query({enabled:false,history:true});
  assert.equal(state.clicked,1);
  assert.equal(state.loaded,0);
  state.visibleList=true;
  query({enabled:false,history:true}); assert.equal(state.clicked,1);
  state.visibleList=false; state.expanded=true;
  query({enabled:false,history:true}); assert.equal(state.clicked,1);
  state.expanded=false;
  assert.equal(query({path:"/stale"}).state,"waiting");
  state.login=true; assert.equal(query().state,"signin");
  query({enabled:false,history:true}); assert.equal(state.clicked,1);
  state.login=false; state.loadedList=false;
  state.composer=false; assert.equal(query().state,"waiting");
  state.composer=true; assert.equal(query().state,"ready"); assert.equal(query().rows.length,0);
  state.loadedList=true; assert.equal(query().rows.length,3);
  state.composer=false; assert.equal(query().rows.length,3);
  state.composer=true; state.password=true; assert.equal(query().rows.length,0);
  state.password=false; query(); document.location.pathname="/auth/login";
  assert.equal(query().rows.length,0); assert.equal(state.loaded,0);
  document.location.pathname=path; win.top={}; assert.equal(query().rows.length,0);
  win.top=win; document.location.origin=origin+".evil.org"; assert.equal(query().rows.length,0);
  assert.equal(state.loaded,0);
}
(async()=>{
  let handler,unload,request;
  const name="MiniChatGemini-"+"a".repeat(32);
  const host={name,addEventListener(t,f){unload=f}};
  const dispatchers={byName(id){
    assert.equal(id,"chat-"+name);
    return {registerListener(l){handler=l},unregisterListener(){handler=null}};
  }};
  const browser={browsingContext:{currentWindowGlobal:{getActor(){return {
    async sendQuery(event,opts){request=opts;return {state:"ready",rows:[{title:"OK"}]}}
  }}}}};
  ctx.installMiniChatPanel({...host,name:"foreign"},browser,dispatchers);
  assert.equal(handler,undefined);
  ctx.installMiniChatPanel(host,browser,dispatchers);
  const run=()=>new Promise(resolve=>handler.onEvent("MiniChat:Surface",{enabled:true,list:true},{onSuccess:resolve}));
  assert.equal(JSON.parse(await run()).rows[0].title,"OK");
  assert.equal(request.provider,"gemini");
  const stale=run(); browser.browsingContext.currentWindowGlobal=null;
  assert.equal(await stale,"null");
  unload(); assert.equal(handler,null);

  // Verify Google web-app panel bridge, Drive mobile gray-bar normalization, USER_SHEET & top-bar color sampling
  let gHandler,gRequest;
  const gName="MiniChatGoogle-"+"b".repeat(32);
  ctx.installMiniChatPanel({name:gName,addEventListener(){}},{browsingContext:{currentWindowGlobal:{getActor(){return {
    async sendQuery(event,opts){gRequest=opts;return {state:"ready",rows:[],bg:[248,250,253]}}
  }}}}},{byName(id){assert.equal(id,"chat-"+gName);return {registerListener(l){gHandler=l},unregisterListener(){}};}});
  const gRes=await new Promise(resolve=>gHandler.onEvent("MiniChat:Surface",{enabled:true,list:false},{onSuccess:resolve}));
  assert.equal(gRequest.provider,"google");
  assert.deepEqual(JSON.parse(gRes).bg,[248,250,253]);

  let driveSheets=0,barAttr=null;
  const driveBar={
    getBoundingClientRect(){return {top:0,bottom:52,height:52,width:375}},
    setAttribute(k,v){if(k==="data-minichat-drive-bar")barAttr=v}
  };
  const driveDoc={
    location:{protocol:"https:",hostname:"drive.google.com",origin:"https://drive.google.com",pathname:"/drive/mobile/my-drive"},
    body:{},documentElement:{},
    elementsFromPoint(){return [driveBar]}
  };
  const driveWin={
    innerWidth:375,
    document:driveDoc,
    getComputedStyle(el){
      if(el===driveBar) return {backgroundColor:barAttr?"rgb(248, 250, 253)":"rgb(126, 126, 126)"};
      return {backgroundColor:"rgba(0, 0, 0, 0)"};
    },
    windowUtils:{USER_SHEET:1,
      loadSheetUsingURIString(uri){assert(decodeURIComponent(uri).includes(".goog-menu"));driveSheets++},
      removeSheetUsingURIString(){driveSheets--}}
  };
  driveWin.top=driveWin;
  const driveActor={contentWindow:driveWin};
  ctx.miniChatEarlyInject(driveActor);
  assert.equal(barAttr,"1");
  assert.equal(driveSheets,1);
  const driveReply=ctx.miniChatSurface(driveActor,{provider:"google",enabled:true,list:false});
  assert.equal(driveSheets,1);
  assert.deepEqual(Array.from(driveReply.bg),[248,250,253]);
  driveDoc.location={protocol:"https:",hostname:"accounts.google.com",origin:"https://accounts.google.com",pathname:"/signin"};
  assert.equal(ctx.miniChatSurface(driveActor,{provider:"google",enabled:true,list:false}).state,"waiting");
  assert.equal(driveSheets,0);

  // Verify early zero-FOUC chat injection respects signed-out guard & opt-out flag
  const early = example("chatGPT");
  const earlyActor = { contentWindow: early.win };
  early.win.document.location.protocol = "https:";
  ctx.miniChatEarlyInject(earlyActor);
  assert.equal(early.state.loaded, 1);
  const optOutActor = { contentWindow: early.win, miniOptOut: true };
  early.state.loaded = 0;
  ctx.miniChatEarlyInject(optOutActor);
  assert.equal(early.state.loaded, 0);

  console.log("PASS: delayed history and sign-in, site fallback, hash diff, early zero-FOUC injection, isolated named panel, Drive mobile normalization & top-bar color sampling, login and iframe exclusions");
})().catch(e=>{console.error(e);process.exitCode=1});
