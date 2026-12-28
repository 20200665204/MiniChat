"""Validate the final archive independently of the packager's intermediate files."""
from package import *
import struct
def codesign(data):
    app=lief.parse(data)
    ok, reason=lief.MachO.check_layout(app)
    require(ok,reason)
    require(app.header.cpu_type==lief.MachO.Header.CPU_TYPE.ARM64,'not ARM64')
    sig=data[app.code_signature.data_offset:]
    magic,length,n=struct.unpack_from('>III',sig)
    require(magic==0xfade0cc0 and length<=len(sig),'Invalid signature header')
    pages=0
    for i in range(n):
        slot,off=struct.unpack_from('>II',sig,12+8*i)
        if slot: continue
        directory=sig[off:]
        magic,_,_,_,hashoff,_,_,count,limit,size,kind,_,exponent=struct.unpack_from('>9I4B',directory)
        require(magic==0xfade0c02 and limit==app.code_signature.data_offset,'Bad code limit')
        step=1<<exponent
        require(count==(limit+step-1)//step,'Wrong page count')
        for j in range(count):
            digest=hashlib.new({1:'sha1',2:'sha256'}[kind],data[j*step:min((j+1)*step,limit)]).digest()
            require(digest==directory[hashoff+j*size:hashoff+(j+1)*size],'Page integrity failed')
        pages+=count
    require(pages>0,'No page hashes')
    return pages
def verify():
    feed=json.loads((OUT/'updatefeed.json').read_text(encoding='utf-8'))
    row=feed['apps'][0]['trollstore'][0]
    file=OUT/'MiniChat.tipa'
    require(file.stat().st_size==row['size'] and sha(file)==row['sha256'],'Archive mismatch')
    require((OUT/'SHA256SUMS.txt').read_text(encoding='ascii').splitlines()==[f"{row['sha256']}  {file.name}"],
            'Expected a single checksum for MiniChat.tipa')
    require(row['downloadURL']==f"https://github.com/{REPO}/releases/download/v{row['version']}/MiniChat.tipa",'URL mismatch')
    with zipfile.ZipFile(file) as z, zipfile.ZipFile('Reynard-TrollStore.tipa') as src:
        require(z.testzip() is None,'ZIP CRC failed')
        require(len(z.namelist())==len(set(z.namelist())),'Duplicate names')
        require(not any('OpenIn.appex' in s or '..' in s.split('/') or not s.startswith('Payload/') for s in z.namelist()),'Unexpected entries')
        for sub in ['',HELP]:
            info=plistlib.loads(z.read(APP+sub+'Info.plist'))
            require(info['CFBundleIdentifier']==BUNDLE+('.Helper' if sub else ''),'Bad identifier')
            require(info['CFBundleShortVersionString']==row['version'],'Bad version')
            require(set(info['UIDeviceFamily'])=={1,2},'Both device types required')
            require(tuple(map(int,info['MinimumOSVersion'].split('.'))) <= (15,6,1),'Requires newer iOS')
            if not sub:
                for family in ('iphone','ipad'):
                    modes=set(info.get('UISupportedInterfaceOrientations~'+family,info.get('UISupportedInterfaceOrientations',[])))
                    require({'UIInterfaceOrientation'+x for x in ('Portrait','LandscapeLeft','LandscapeRight')} <= modes,
                            'Missing orientation for '+family)
                schemes=[s for entry in info.get('CFBundleURLTypes',[]) for s in entry.get('CFBundleURLSchemes',[])]
                require(schemes==['minichat'],'Unexpected URL schemes: '+str(schemes))
                for perm_key in ('NSCameraUsageDescription','NSPhotoLibraryUsageDescription','NSPhotoLibraryAddUsageDescription'):
                    require(bool(info.get(perm_key)),'Missing usage description: '+perm_key)
                require(info.get('UIFileSharingEnabled') is True,'Missing UIFileSharingEnabled')
        for filename,expected in icons():
            data=z.read(APP+filename)
            require(data==expected,'Icon mismatch: '+filename)
            with Image.open(BytesIO(data)) as icon:
                require(icon.mode=='RGB' and icon.size==(ICON_SIZES[filename],)*2,'Incorrect icon dimensions')
        print('PASS: phone and tablet icon sizes, TIPA checksum')
        pages=0
        for name in ['Reynard',HELP+'Reynard Helper','Frameworks/MiniChat.dylib']:
            require(z.getinfo(APP+name).external_attr>>16 & 0o111,'Not executable')
            pages+=codesign(z.read(APP+name))
        prefix=APP+containers.ROOT
        script=z.read(prefix+containers.SCRIPT)
        expected=containers.patched(src.read(prefix+containers.SCRIPT),src.read(prefix+containers.NAVIGATION))
        require(script==expected, "Incorrect context logic")
        resources=plistlib.loads(z.read(prefix+containers.SEAL))
        require(resources['files2'][containers.SCRIPT]['hash2']==hashlib.sha256(script).digest(), "Incorrect resource seal")
        actor=z.read(prefix+containers.ACTOR)
        require(actor==containers.patched_actor(src.read(prefix+containers.ACTOR)), 'Incorrect chat panel actor')
        require(resources['files2'][containers.ACTOR]['hash2']==hashlib.sha256(actor).digest(), 'Incorrect actor seal')
        before=lief.parse(src.read(prefix+'GeckoView'))
        after=lief.parse(z.read(prefix+'GeckoView'))
        require(bytes(before.get_section('__text').content)==bytes(after.get_section('__text').content), "Modified GeckoView code")
        require(z.getinfo(prefix+'GeckoView').external_attr>>16 & 0o111,'Not executable')
        pages+=codesign(z.read(prefix+'GeckoView'))
        for item in src.infolist():
            if item.filename.removeprefix(prefix) in containers.FILES: continue
            if item.filename.startswith(APP+'Frameworks/') or item.filename==APP+'ts_ptrace_jit':
                require(z.getinfo(item.filename).CRC==item.CRC,'Engine changed: '+item.filename)
        require(hashlib.sha256(z.read(APP+'Frameworks/XUL')).digest()==hashlib.sha256(src.read(APP+'Frameworks/XUL')).digest(),'XUL changed')
        b=z.read(APP+'Reynard')
        require(FEED.encode() in b and ORIGINAL.encode() not in b,'Update channel mismatch')
        app=lief.parse(b)
        require(LIB in [lib.name for lib in app.libraries],'Missing UI')
        ui=lief.parse(z.read(APP+'Frameworks/MiniChat.dylib'))
        manifest=plistlib.loads(z.read(APP+'Info.plist'))['UIApplicationSceneManifest']
        scenes=manifest['UISceneConfigurations']['UIWindowSceneSessionRoleApplication']
        require(len(scenes)==1 and scenes[0]['UISceneDelegateClassName']=='MiniChatSceneDelegate','Wrong entry point')
        data=z.read(APP+'Frameworks/MiniChat.dylib')
        check_layout_support(data)
        require(b'notifyScreenOrientationChanged' in z.read(prefix+'GeckoView'),
                'Missing GeckoView orientation API')
        for key in [b'MiniChatSceneDelegate',b'https://gemini.google.com/app',b'https://antigravity.google.com/',b'https://drive.google.com/drive/my-drive',b'https://photos.google.com/',b'MiniChat.lastPlatform',b'PlatformHost',b'https://chatgpt.com/auth/login',b'https://chatgpt.com/',b'GPTBrowserViewController',FEED.encode().split(b'/download')[0]]:
            require(key in data,'Missing UI feature '+str(key))
        require(b'newTabKeyCommand:' not in data and b'Reynard.BrowserChrome' not in data,'Old UI')
        require('@rpath/GeckoView.framework/GeckoView' in [lib.name for lib in ui.libraries],'No GeckoView link')
        path=CACHE/'verified-ui.dylib'
        path.write_bytes(data)
        exports=run(LLVM/'llvm-objdump.exe','--macho','--exports-trie',path)
        require(b'_OBJC_CLASS_$_MiniChatSceneDelegate' in exports, 'Scene class not exported')
        require(b'scene:willConnectToSession:options:' in data,'Scene callback missing')
        print('PASS: dual site, separate GeckoView context, signed resource, login routes, native UI')
        print('PASS: both device families, unchanged XUL and GeckoView code, update feed, ZIP CRC, arm64, signed pages:',pages)
if __name__=='__main__': verify()

