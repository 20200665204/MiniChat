"""Configure GeckoView window storage before Gecko creates the first content browser."""
from pathlib import Path
import sys
ROOT = 'Frameworks/GeckoView.framework/'
SCRIPT = 'Frameworks/chrome/geckoview/content/geckoview.js'
NAVIGATION = 'Frameworks/modules/GeckoViewNavigation.sys.mjs'
SEAL = '_CodeSignature/CodeResources'
FILES = {'GeckoView': 'GeckoView', SEAL: 'CodeResources', SCRIPT: 'geckoview.js'}
ANCHOR = '    this._settings = initData.settings;'
CONFIG = '''    // MiniChat: native window names come from GeckoSession.open(windowId:).
    // Only the trusted chrome window is examined, before any page is loaded.
    this._settings = { ...initData.settings };
    if (window.name.startsWith("MiniChatGemini-")) {
      this._settings.sessionContextId = "gvctx67656d696e69";
      this._settings.unsafeSessionContextId = "gemini";
    }'''
CHECK = '''    if (window.name.startsWith("MiniChatGemini-") &&
        browser.getAttribute("geckoViewSessionContextId") !== "gvctx67656d696e69") {
      throw new Error("MiniChat: missing Gemini container");
    }
'''
APPEND = '    window.document.documentElement.appendChild(browser);'

def patched(data, navigation):
    text = data.decode()
    if text.count(ANCHOR) != 1 or text.count(APPEND) != 1 or not (
        text.index(ANCHOR) < text.index('const browser = createBrowser(this.settings)') < text.index(APPEND)
    ):
        raise ValueError('GeckoView window initialization changed')
    if not all(x in navigation for x in (b'onInitBrowser()', b'"geckoViewSessionContextId"', b'this.settings.sessionContextId')):
        raise ValueError('GeckoView container API changed')
    return text.replace(ANCHOR, CONFIG).replace(APPEND, CHECK + APPEND).encode()

if __name__ == '__main__':
    import subprocess
    gv=Path(sys.argv[1])
    path=gv/SCRIPT
    path.write_bytes(patched(path.read_bytes(),(gv/NAVIGATION).read_bytes()))
    subprocess.run(['node',str(Path(__file__).parent/'Tests'/'containers.js'),str(path),str(gv/NAVIGATION)],check=True)
