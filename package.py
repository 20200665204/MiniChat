"""Package the signed MiniChat UI and corresponding upstream iOS release."""
from pathlib import Path
import sys, os, shutil, plistlib, hashlib, zipfile, json, subprocess, re, datetime, copy
sys.path.insert(0, '.buildlibs')
import lief
import containers
from PIL import Image
from io import BytesIO

BASE='minh-ton/reynard-browser'
REPO='20200665204/MiniChat'
BUNDLE='io.github.minichat.focus'
FEED=f'https://github.com/{REPO}/releases/latest/download/updatefeed.json'
ORIGINAL=f'https://github.com/{BASE}/releases/latest/download/source.json'
LDID=Path('ldid_w64_x86_64.exe').resolve()
LDID_SHA='731054927436b05090e59ea58dd369eb11fcc4aab460c0ba1ae0c3a86b7ca475'
CACHE=Path('build')
OUT=Path('dist')
APP='Payload/Reynard.app/'
HELP='PlugIns/Reynard Helper.appex/'
GECKO='Frameworks/GeckoView.framework/Frameworks/application.ini'
META=json.loads((Path(__file__).resolve().parent/'version.json').read_text(encoding='utf-8'))
SHELL=META['shell']
BUILD_REVISION=int(META['buildRevision'])
RELEASE_NOTES=META['localizedDescription']
LIB='@executable_path/Frameworks/MiniChat.dylib'
LLVM=Path(os.environ.get('LLVM_PATH',r'C:\Program Files\LLVM\bin'))
INITIAL=('0.26.1','e0cc40bb53c9a7a5ccafa077f2df5a0f7fc8a0717134eab2ad507bcd7845f5ac')
def require(ok, why):
    if not ok: raise RuntimeError(why)
def sha(path):
    with open(path,'rb') as f: return hashlib.file_digest(f,'sha256').hexdigest()
def run(*args):
    return subprocess.check_output([str(arg) for arg in args])
def github(*args): return run('gh',*args).decode().strip()
def fetch():
    data=json.loads(github('release','view','-R',BASE,'--json','tagName,assets'))
    tag=data['tagName']
    require(re.fullmatch(r'\d{1,3}\.\d{1,3}\.\d{1,3}',tag),'Unexpected upstream tag')
    asset=next(a for a in data['assets'] if a['name']=='Reynard-TrollStore.tipa')
    digest=asset['digest'].removeprefix('sha256:')
    require(re.fullmatch('[a-f0-9]{64}',digest),'Missing digest')
    if tag==INITIAL[0]: require(digest==INITIAL[1],'Original release changed')
    package=Path('Reynard-TrollStore.tipa')
    if not package.exists() or sha(package)!=digest:
        github('release','download',tag,'-R',BASE,'-p',package,'--clobber')
    if not LDID.exists():
        github('release','download','v2.1.5-procursus8','-R','ProcursusTeam/ldid','-p',LDID.name)
    return tag,digest

# Swift can dispatch GeckoSession methods through its vtable. The imported
# method name then lives in GeckoView, while the caller is in MiniChat.
def check_layout_support(data):
    for marker in (b'ChatDevice', b'keyboardLayoutGuide', b'setFollowsUndockedKeyboard:', b'syncOrientation',
                   b'SurfaceCallback', b'MiniChat.geminiProfileHome', b'MiniChat.skippedUpdateVersion',
                   b'didReceiveMemoryWarning', b'ChatShell', b'HistorySidebar', b'MiniChat:Surface',
                   b'setShowsMenuAsPrimaryAction:', b'MiniChat.desktopMode.', b'minichat-ctx:gvctx67656d696e69',
                   b'https://antigravity.google.com/', b'https://drive.google.com/drive/my-drive',
                   b'https://photos.google.com/', b'ModalSessionViewController',
                   b'AntigravityQRScannerViewController', b'filesInWebKitDirectory',
                   b'scene:openURLContexts:', b'MiniChat.pageZoom.', b'MiniChat.collapsedHeader.',
                   b'MiniChat.autoCollapseOnScroll', b'MiniChat.tabletAppRailEnabled',
                   b'MiniChat.floatingCapsuleAnchor', b'MiniSettingsViewController',
                   b'MiniAppRailView', b'MiniChat.sessionPoolCapacity',
                   b'MiniChat.pullToRefreshEnabled', b'MiniOverscrollRefreshController',
                   b'extensions.update.enabled'):
        require(marker in data,'Recompile the device-aware client, missing '+marker.decode())

def prepare_ui(tag):
    ui=CACHE/'MiniChat.dylib'
    require((CACHE/'engine-tag').read_text().strip()==tag,'UI was built for another release')
    require(ui.is_file(),'Run compile.sh on macOS first')
    data=ui.read_bytes()
    require(b'MiniChatSceneDelegate' in data, 'No MiniChat scene')
    check_layout_support(data)
    temp=CACHE/'MiniChat-signed.dylib'
    shutil.copyfile(ui,temp)
    run(LDID,'-S','-I'+BUNDLE+'.ui',temp)
    return temp.read_bytes()

ICON_SIZES = {f'Mini{pt}@{scale}x.png':pt*scale for pt in (20,29,40,60) for scale in (2,3)}
ICON_SIZES.update({'Mini76@2x~ipad.png':152,'Mini83@2x~ipad.png':167})

def icons():
    with Image.open(Path(__file__).parent/'Assets'/'MiniChat.png') as artwork:
        require(artwork.width==artwork.height and artwork.width>=1024 and artwork.mode=='RGB','Invalid icon master')
        for filename,size in ICON_SIZES.items():
            buf=BytesIO()
            artwork.resize((size,size),Image.Resampling.LANCZOS).save(buf,format='PNG')
            yield filename,buf.getvalue()

def entitlement(path):
    return plistlib.loads(run(LDID,'-e',path))

def signed(z, sub, name, identifier):
    binary=z.read(APP+sub+name)
    path=CACHE/name
    path.write_bytes(binary)
    ent=entitlement(path)
    require(ent['application-identifier']==identifier.replace(BUNDLE,'com.minh-ton.Reynard'),'Unexpected app identity')
    ent['application-identifier']=identifier
    xml=path.with_suffix('.plist')
    xml.write_bytes(plistlib.dumps(ent))
    if not sub:
        # In-place Mach-O string patch: FEED and ORIGINAL must keep identical byte length (80 bytes).
        require(len(ORIGINAL)==len(FEED) and binary.count(ORIGINAL.encode())==1,'Updater needs review')
        binary=binary.replace(ORIGINAL.encode(),FEED.encode())
        app=lief.parse(binary)
        require(app.available_command_space>128 and not app.has_encryption_info or (app.available_command_space>128 and app.encryption_info.crypt_id==0),'Unsupported release layout')
        app.add_library(LIB)
        app.write(str(path))
    run(LDID,'-S'+str(xml),'-I'+identifier,path)
    require(entitlement(path)==ent,'Entitlement mismatch')
    old=lief.parse(binary)
    result=lief.parse(path.read_bytes())
    require(result.has_code_signature and result.header.cpu_type==lief.MachO.Header.CPU_TYPE.ARM64,'Not signed ARM64')
    require([lib.name for lib in result.libraries]==[lib.name for lib in old.libraries]+([] if sub else [LIB]),'Unexpected libraries')
    for section in old.sections:
        if section.size and section.offset:
            require(bytes(result.get_section(section.name).content)==bytes(section.content) or any(s.name==section.name and s.offset==section.offset and bytes(s.content)==bytes(section.content) for s in result.sections),'Changed section '+section.name)
    return path.read_bytes()

def pack(tag,digest):
    CACHE.mkdir(exist_ok=True); OUT.mkdir(exist_ok=True)
    require(sha(LDID)==LDID_SHA,'ldid checksum failed')
    source=Path('Reynard-TrollStore.tipa')
    require(sha(source)==digest,'Reynard checksum failed')
    ui=prepare_ui(tag)
    version=tag.rsplit('.',1)[0]+'.'+str(int(tag.split('.')[-1])*100+BUILD_REVISION)
    appFile=OUT/'MiniChat.tipa'
    with zipfile.ZipFile(source) as z:
        pl=plistlib.loads(z.read(APP+'Info.plist'))
        helper=plistlib.loads(z.read(APP+HELP+'Info.plist'))
        require(pl['CFBundleShortVersionString']==tag and pl['CFBundleIdentifier']=='com.minh-ton.Reynard','Unexpected input')
        for item in (pl,helper):
            require(set(item['UIDeviceFamily'])=={1,2} and tuple(map(int,item['MinimumOSVersion'].split('.'))) <= (15,6,1),'Dropped device support')
        gecko=re.search(rb'(?m)^Version=([0-9.]+)',z.read(APP+GECKO))[1].decode()
        pl.update(CFBundleDisplayName='MiniChat',CFBundleIdentifier=BUNDLE,MiniVersion=SHELL,MiniReynardVersion=tag,MiniGeckoVersion=gecko,
                  MinimumOSVersion='15.0',LSApplicationQueriesSchemes=['apple-magnifier'],NSUserActivityTypes=[BUNDLE+'.UserActivity.create-window'])
        pl['UIApplicationSceneManifest']={'UIApplicationSupportsMultipleScenes':False,
            'UISceneConfigurations':{'UIWindowSceneSessionRoleApplication':[
                {'UISceneConfigurationName':'Default Configuration','UISceneDelegateClassName':'MiniChatSceneDelegate'}]}}
        pl.pop('NSUserActivityTypes',None)
        pl['CFBundleURLTypes']=[{'CFBundleURLName':BUNDLE,'CFBundleURLSchemes':['minichat']}]
        helper.update(CFBundleIdentifier=BUNDLE+'.Helper',CFBundleDisplayName='MiniChat Helper')
        for item in (pl,helper):
            item['CFBundleShortVersionString']=version
            item['CFBundleVersion']=version
        pl['CFBundleIcons']={'CFBundlePrimaryIcon':{'CFBundleIconFiles':['Mini20','Mini29','Mini40','Mini60']}}
        pl['CFBundleIcons~ipad']={'CFBundlePrimaryIcon':{'CFBundleIconFiles':['Mini20','Mini29','Mini40','Mini76','Mini83']}}
        edits={'Info.plist':plistlib.dumps(pl),HELP+'Info.plist':plistlib.dumps(helper),
               'Reynard':signed(z,'','Reynard',BUNDLE),
               HELP+'Reynard Helper':signed(z,HELP,'Reynard Helper',BUNDLE+'.Helper'),
               'Frameworks/MiniChat.dylib':ui}
        for rel,local in containers.FILES.items():
            edits[containers.ROOT+rel]=(CACHE/'context'/local).read_bytes()
        edits.update(icons())
        with zipfile.ZipFile(appFile,'w',compression=zipfile.ZIP_DEFLATED,compresslevel=4) as out:
            for i in z.infolist():
                rel=i.filename.removeprefix(APP)
                if rel.startswith('PlugIns/OpenIn.appex/') or rel in edits: continue
                out.writestr(copy.copy(i),z.read(i))
            for k,data in edits.items():
                item=zipfile.ZipInfo(APP+k)
                item.create_system=3
                item.external_attr=(0o100755 if k in ['Reynard',HELP+'Reynard Helper','Frameworks/MiniChat.dylib',containers.ROOT+'GeckoView'] else 0o100644)<<16
                out.writestr(item,data,compress_type=zipfile.ZIP_DEFLATED)
    row=dict(version=version,date=datetime.datetime.now(datetime.timezone.utc).strftime('%Y-%m-%dT%H:%M:%SZ'),
             minOSVersion='15.0',size=appFile.stat().st_size,sha256=sha(appFile),upstreamSHA256=digest,
             downloadURL=f'https://github.com/{REPO}/releases/download/v{version}/MiniChat.tipa',
             localizedDescription=f'MiniChat {SHELL} · Reynard {tag} · Gecko {gecko}. {RELEASE_NOTES} 请用 TrollStore 覆盖安装。')
    feed=dict(apps=[dict(name='MiniChat',bundleIdentifier=BUNDLE,trollstore=[row],versions=[],jailbroken=[])])
    (OUT/'updatefeed.json').write_text(json.dumps(feed,indent=2,ensure_ascii=False),encoding='utf-8')
    for key in ['base-commit','firefox-commit']:
        value=(CACHE/key).read_text().strip()
        require(re.fullmatch('[0-9a-f]{40}',value),'Invalid source revision')
        (OUT/key).write_text(value,encoding='ascii')
    (OUT/'SHA256SUMS.txt').write_text(f"{row['sha256']}  {appFile.name}\n",encoding='ascii',newline='\n')
    print(json.dumps(row))
if __name__=='__main__':
    pack(*(fetch() if '--latest' in sys.argv else INITIAL))


