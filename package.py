"""MiniChat packaging for Windows with Apple arm64 cross-target LLVM."""
from pathlib import Path
import sys, os, shutil, plistlib, hashlib, zipfile, json, subprocess, re, datetime, copy
from collections import defaultdict
sys.path.insert(0, '.buildlibs')
import lief
from PIL import Image, ImageDraw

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
SHELL='1.0.0'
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

def compile_shell():
    obj=CACHE/'MiniChat.o'
    dll=CACHE/'MiniChat.dylib'
    run(LLVM/'clang.exe','-target','arm64-apple-ios15.0','-fobjc-arc','-fblocks','-Oz','-Wall','-Werror','-c','src/MiniChat.m','-o',obj)
    # Supply linker import declarations only. Do not ship any SDK libraries.
    defs=defaultdict(list)
    for s in run(LLVM/'llvm-nm.exe','-u',obj).decode().split():
        if s.startswith(('_UI','_OBJC_CLASS_$_UI')): name='UIKit'
        elif s.startswith(('_NS','_OBJC_')): name='Foundation'
        elif s.startswith(('_objc','__objc')): name='objc'
        elif s=='___CFConstantStringClassReference': name='CoreFoundation'
        elif s in ['__NSConcreteStackBlock','___stack_chk_fail','___stack_chk_guard','_memcpy','_memset','_bzero']: name='System'
        else: raise RuntimeError('Unknown import '+s)
        defs[name].append(s)
    stubs=[]
    for name,syms in defs.items():
        install={'System':'/usr/lib/libSystem.B.dylib','objc':'/usr/lib/libobjc.A.dylib'}.get(name,f'/System/Library/Frameworks/{name}.framework/{name}')
        path=CACHE/(name+'.tbd')
        path.write_text(f"""--- !tapi-tbd
tbd-version: 4
targets: [ arm64-ios ]
install-name: '{install}'
exports:
  - targets: [ arm64-ios ]
    symbols: [ {', '.join(syms)} ]
...
""",encoding='ascii')
        stubs.append(path)
    run(LLVM/'ld64.lld.exe','-arch','arm64','-platform_version','ios','15.0','15.6','-dylib','-install_name',LIB,'-o',dll,obj,*stubs)
    run(LDID,'-S','-I'+BUNDLE+'.ui',dll)
    return dll.read_bytes()

def icon(n):
    # Original vector-style chat bubble with a four-point star.
    g=Image.new('RGB',(1024,1024))
    d=ImageDraw.Draw(g)
    for y in range(1024):
        t=y/1023
        d.line((0,y,1024,y),fill=(int(23-18*t),int(182-75*t),int(154-45*t)))
    d.rounded_rectangle((171,201,853,762),radius=231,fill='white')
    d.polygon([(267,638),(230,851),(493,726)],fill='white')
    d.polygon([(514,296),(573,425),(702,485),(573,541),(514,674),(455,541),(324,485),(455,425)],fill=(12,141,127))
    import io
    buf=io.BytesIO()
    g.resize((n,n),Image.Resampling.LANCZOS).save(buf,format='PNG')
    return buf.getvalue()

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
        for token in ['_TtC7Reynard13BrowserChrome','_TtC7Reynard19AddressBarTextField','_TtC7Reynard11ContentView','_TtC7Reynard14WebContentView','Settings.AppUpdateAvailable','customURL','newTabDisplayOption','scrollToHideToolbarEnabled','newTabKeyCommand:','reloadPageKeyCommand:','goBackKeyCommand:','showDownloadsKeyCommand:','closeOtherTabsKeyCommand:']:
            require(token.encode() in binary,'Upstream interface changed: '+token)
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
    ui=compile_shell()
    version=tag.rsplit('.',1)[0]+'.'+str(int(tag.split('.')[-1])*100+1)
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
        pl['UIApplicationSceneManifest']['UIApplicationSupportsMultipleScenes']=False
        pl.pop('CFBundleURLTypes',None)
        helper.update(CFBundleIdentifier=BUNDLE+'.Helper',CFBundleDisplayName='MiniChat Helper')
        for item in (pl,helper):
            item['CFBundleShortVersionString']=version
            item['CFBundleVersion']=version
        pl['CFBundleIcons']={'CFBundlePrimaryIcon':{'CFBundleIconFiles':['Mini60']}}
        pl['CFBundleIcons~ipad']={'CFBundlePrimaryIcon':{'CFBundleIconFiles':['Mini60','Mini76','Mini83']}}
        edits={'Info.plist':plistlib.dumps(pl),HELP+'Info.plist':plistlib.dumps(helper),
               'Reynard':signed(z,'','Reynard',BUNDLE),
               HELP+'Reynard Helper':signed(z,HELP,'Reynard Helper',BUNDLE+'.Helper'),
               'Frameworks/MiniChat.dylib':ui}
        for filename,n in [('Mini60@2x',120),('Mini60@3x',180),('Mini76@2x~ipad',152),('Mini83@2x~ipad',167)]:
            edits[filename+'.png']=icon(n)
        with zipfile.ZipFile(appFile,'w',compression=zipfile.ZIP_DEFLATED,compresslevel=4) as out:
            for i in z.infolist():
                rel=i.filename.removeprefix(APP)
                if rel.startswith('PlugIns/OpenIn.appex/') or rel in edits: continue
                out.writestr(copy.copy(i),z.read(i))
            for k,data in edits.items():
                item=zipfile.ZipInfo(APP+k)
                item.create_system=3
                item.external_attr=(0o100755 if k in ['Reynard',HELP+'Reynard Helper','Frameworks/MiniChat.dylib'] else 0o100644)<<16
                out.writestr(item,data,compress_type=zipfile.ZIP_DEFLATED)
    row=dict(version=version,date=datetime.datetime.now(datetime.timezone.utc).strftime('%Y-%m-%dT%H:%M:%SZ'),
             minOSVersion='15.0',size=appFile.stat().st_size,sha256=sha(appFile),upstreamSHA256=digest,
             downloadURL=f'https://github.com/{REPO}/releases/download/v{version}/MiniChat.tipa',
             localizedDescription=f'MiniChat {SHELL} · Reynard {tag} · Gecko {gecko}. 非官方 ChatGPT 网页客户端。')
    feed=dict(apps=[dict(name='MiniChat',bundleIdentifier=BUNDLE,trollstore=[row],versions=[],jailbroken=[])])
    (OUT/'updatefeed.json').write_text(json.dumps(feed,indent=2,ensure_ascii=False),encoding='utf-8')
    (OUT/'SHA256SUMS.txt').write_text(row['sha256']+'  MiniChat.tipa\n',encoding='ascii')
    print(json.dumps(row))
if __name__=='__main__':
    pack(*(fetch() if '--latest' in sys.argv else INITIAL))


