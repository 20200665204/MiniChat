"""Install the shared Google storage container and the scoped chat panel hooks."""
from pathlib import Path
import sys
ROOT = 'Frameworks/GeckoView.framework/'
SCRIPT = 'Frameworks/chrome/geckoview/content/geckoview.js'
NAVIGATION = 'Frameworks/modules/GeckoViewNavigation.sys.mjs'
SEAL = '_CodeSignature/CodeResources'
ACTOR = 'Frameworks/actors/GeckoViewContentChild.sys.mjs'
FILES = {'GeckoView': 'GeckoView', SEAL: 'CodeResources', SCRIPT: 'geckoview.js', ACTOR:'GeckoViewContentChild.sys.mjs'}
CLIENT = Path(__file__).resolve().parent/'Client'
ANCHOR = '    this._settings = initData.settings;'
CONFIG = '''    // MiniChat: native window names come from GeckoSession.open(windowId:).
    // Only the trusted chrome window is examined, before any page is loaded.
    this._settings = { ...initData.settings };
    const miniGoogleContext =
      window.name.startsWith("MiniChatGemini-") ||
      window.name.startsWith("MiniChatGoogle-") ||
      this._settings.buildIDOverride === "minichat-ctx:gvctx67656d696e69";
    if (this._settings.buildIDOverride === "minichat-ctx:gvctx67656d696e69") {
      this._settings.buildIDOverride = null;
    }
    if (miniGoogleContext) {
      this._settings.sessionContextId = "gvctx67656d696e69";
      this._settings.unsafeSessionContextId = "gemini";
    }'''
CHECK = '''    if (miniGoogleContext &&
        browser.getAttribute("geckoViewSessionContextId") !== "gvctx67656d696e69") {
      throw new Error("MiniChat: missing Google container");
    }
'''
APPEND = '    window.document.documentElement.appendChild(browser);'
CONTENT_EVENT_ANCHOR = '                pageshow: { mozSystemGroup: true },'
CONTENT_EVENT_HOOK = (
    '                pageshow: { mozSystemGroup: true },\n'
    '                DOMContentLoaded: { mozSystemGroup: true },'
)

def patched(data, navigation):
    text = data.decode()
    if text.count(ANCHOR) != 1 or text.count(APPEND) != 1 or text.count(CONTENT_EVENT_ANCHOR) != 1 or not (
        text.index(ANCHOR) < text.index('const browser = createBrowser(this.settings)') < text.index(APPEND)
    ):
        raise ValueError('GeckoView window initialization changed')
    if not all(x in navigation for x in (b'onInitBrowser()', b'"geckoViewSessionContextId"', b'this.settings.sessionContextId')):
        raise ValueError('GeckoView container API changed')
    bridge=(CLIENT/'PanelBridge.js').read_text(encoding='utf-8')
    hook='\n    try { installMiniChatPanel(window, browser, EventDispatcher); } catch { /* keep website available */ }'
    return (
        text.replace(ANCHOR, CONFIG)
            .replace(CONTENT_EVENT_ANCHOR, CONTENT_EVENT_HOOK)
            .replace(APPEND, CHECK + APPEND + hook)
        + '\n' + bridge
    ).encode()

def patched_actor(data):
    anchor='      case "GetFocusedInputMetrics":'
    pageshow_anchor='      case "pageshow": {\n        this.receivedPageShow();\n        break;\n      }'
    text=data.decode()
    if text.count(anchor)!=1 or text.count(pageshow_anchor)!=1 or 'receiveMessage(message)' not in text:
        raise ValueError('GeckoView content actor changed')
    hook='      case "MiniChat:Surface":\n        return miniChatSurface(this, message.data);\n'
    early_hook=(
        '      case "DOMContentLoaded": {\n'
        '        try { miniChatEarlyInject(this); } catch {}\n'
        '        break;\n'
        '      }\n'
        '      case "pageshow": {\n'
        '        this.receivedPageShow();\n'
        '        try { miniChatEarlyInject(this); } catch {}\n'
        '        break;\n'
        '      }'
    )
    code=(CLIENT/'ChatSurface.js').read_text(encoding='utf-8')
    return (text.replace(anchor,hook+anchor).replace(pageshow_anchor,early_hook)+'\n'+code).encode()

if __name__ == '__main__':
    import subprocess
    gv=Path(sys.argv[1])
    path=gv/SCRIPT
    path.write_bytes(patched(path.read_bytes(),(gv/NAVIGATION).read_bytes()))
    actor=gv/ACTOR
    actor.write_bytes(patched_actor(actor.read_bytes()))
    for file in (path,actor):
        subprocess.run(['node','--check',str(file)],check=True)
    subprocess.run(['node',str(Path(__file__).parent/'Tests'/'containers.js'),str(path),str(gv/NAVIGATION)],check=True)
    subprocess.run(['node',str(CLIENT.parent/'Tests'/'surface.js'),str(path),str(actor)],check=True)
