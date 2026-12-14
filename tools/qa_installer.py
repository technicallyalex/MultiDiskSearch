"""Windows-only installer integration checks. Run after tools/build_installer.py.

Builds non-elevating copies of the setup engines in a temporary tree. The only
registry keys used are under a newly generated HKCU test key. Historical
packages are extracted as fixtures, never executed as installers.
"""
import hashlib
import json
import os
from pathlib import Path
import sqlite3
import subprocess
import sys
import tempfile
from threading import Event
import uuid
import winreg

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from version import VERSION
from search_engine import FileIndex, search

BUILD = ROOT/'build'
PAYLOAD = BUILD/'bundle/MultiDiskSearch'
FRAMEWORK = Path(os.environ['WINDIR'])/'Microsoft.NET/Framework64/v4.0.30319'
NSIS = ROOT/'build-tools/nsis-3.12/makensis.exe'
REFS = [f'/lib:{FRAMEWORK/"WPF"}', '/reference:System.Xaml.dll,System.Web.Extensions.dll,System.Windows.Forms.dll',
        '/reference:WindowsBase.dll,PresentationCore.dll,PresentationFramework.dll,System.Drawing.dll,System.Management.dll']


def digest(path):
    with path.open('rb') as f:
        return hashlib.file_digest(f, 'sha256').hexdigest()


def run(*args, env=None, timeout=90, **kwargs):
    subprocess.run(args, cwd=ROOT, env=env, timeout=timeout, check=True, **kwargs)


def fixture(root, key):
    dest = root/'Applications with spaces'/'MultiDiskSearch'
    profile = root/'Account'/'MultiDiskSearch'
    menu = root/'Start Menu'
    data = root/'ProgramData'
    for folder in (profile, menu, data):
        folder.mkdir(parents=True)
    env = dict(os.environ, PROGRAMDATA=str(data), APPDATA=str(profile.parent),
               QT_QPA_PLATFORM='offscreen', MDS_SETTINGS_PATH=str(profile/'settings.json'))
    spec = (ROOT/'packaging/installer.nsi').read_text()
    spec = spec.replace('RequestExecutionLevel admin', 'RequestExecutionLevel user').replace(
        'SetCompressor /SOLID lzma', 'SetCompress off').replace('$SMPROGRAMS', str(menu))
    spec = spec.replace('HKLM "Software\\', 'HKCU "' + key + '\\').replace('$PROGRAMFILES64\\MultiDiskSearch', str(dest))
    spec = spec.replace('Global\\MultiDiskSearch.Setup', 'Local\\'+root.name)
    spec = spec.replace('Section "MultiDiskSearch" Main', 'Section "MultiDiskSearch" Main\n    StrCmp "$INSTDIR" "'+str(dest)+'" +2\n    Abort')
    spec = spec.replace('Section "Remove"', 'Section "Remove"\n    StrCmp "$INSTDIR" "'+str(dest)+'" +2\n    Abort')
    assert not any(x in spec for x in ('HKLM', '$SMPROGRAMS', '$PROGRAMFILES', 'RequestExecutionLevel admin'))
    (root/'fixture.nsi').write_text(spec, encoding='utf-8-sig')
    for action in ('install', 'remove'):
        run(NSIS, '/V1', f'/DPAYLOAD={PAYLOAD}', f'/DLISTS={BUILD}', f'/DOUTPUT={root/(action+".exe")}',
            *(['/DREMOVE'] if action=='remove' else []), root/'fixture.nsi')
    setup = (ROOT/'packaging/Setup.cs').read_text()
    setup = setup.replace('HKEY_LOCAL_MACHINE\\Software\\', 'HKEY_CURRENT_USER\\'+key+'\\')
    for name, folder in [('ApplicationData', profile.parent), ('ProgramFiles', dest.parent), ('CommonPrograms', menu)]:
        setup = setup.replace('Environment.GetFolderPath(Environment.SpecialFolder.'+name+')', '@"'+str(folder)+'"')
    setup = setup.replace('UseShellExecute = true, Verb = "runas"', 'UseShellExecute = false')
    setup = setup.replace('Window window = CreateWindow();', '''Window window = CreateWindow();
        window.ShowInTaskbar = false; window.WindowStartupLocation = WindowStartupLocation.Manual;
        window.Left = -3000;''')
    assert 'HKEY_LOCAL_MACHINE' not in setup and 'runas' not in setup
    (root/'Setup.cs').write_text(setup, encoding='utf-8-sig')
    removal = (ROOT/'packaging/Removal.cs').read_text(encoding='utf-8')
    removal = removal.replace('{ "MultiDiskSearch", "MultiDiskSearchCLI" }', '{ "MdsQaApp", "MdsQaCli" }')
    removal = removal.replace('name == "MultiDiskSearchCLI"', 'name == "MdsQaCli"')
    (root/'Removal.cs').write_text(removal, encoding='utf-8-sig')
    for app, engine in [('Fixture', 'install'), ('RemoveMultiDiskSearch', 'remove')]:
        run(FRAMEWORK/'csc.exe', '/nologo', '/platform:x64', '/codepage:65001', '/target:winexe',
            f'/out:{root/app}.exe', *REFS, f'/resource:{root/engine}.exe,installer',
            *(['/define:REMOVE'] if engine=='remove' else [f'/resource:{root/"remove.exe"},remover']),
            f'/resource:{BUILD/"Setup.xaml"},layout', f'/resource:{BUILD/"activity.txt"},activity',
            f'/resource:{BUILD/"setup-wordmark.png"},wordmark',
            BUILD/'setup-version.cs', root/'Setup.cs', root/'Removal.cs')
    return dest, profile, menu, data, env


def qa(root, key):
    dest, profile, menu, data, env = fixture(root, key)
    harness = root/'InstallerQA.exe'
    run(FRAMEWORK/'csc.exe','/nologo','/platform:x64',f'/out:{harness}',f'/win32icon:{PAYLOAD/"app.ico"}',*REFS,ROOT/'tests/InstallerQA.cs')
    package_path = Path(os.environ.get('MDS_QA_SETUP', ROOT/'dist'/f'MultiDiskSearch-{VERSION}-Setup.exe')).resolve()
    for binary in (package_path, BUILD/'RemoveMultiDiskSearch.exe'):
        run(harness, binary, 'activity', env=env)
    for binary in (root/'Fixture.exe', root/'RemoveMultiDiskSearch.exe'):
        run(harness, binary, 'blockers', env=env)
    run(harness, package_path, 'switches', env=env)
    setup = root/'Fixture.exe'
    link = menu/'MultiDiskSearch.lnk'
    plugin = data/'Blackmagic Design/DaVinci Resolve/Support/Workflow Integration Plugins/MultiDiskSearch.json'
    settings = profile/'settings.json'
    covers = profile/'project-covers.sqlite3'
    override = profile/'standalone.txt'
    index = root/'Custom index'/'files.sqlite3'
    movie = root/'Custom index'/'unrelated.mov'
    registration = key+r'\Microsoft\Windows\CurrentVersion\Uninstall\MultiDiskSearch'

    def ui(action):
        run(harness, setup, action, env=env)

    def verify(mcp, shortcut, mode):
        assert link.exists()==shortcut and json.loads(plugin.read_text(encoding='utf-8-sig'))['version']==VERSION
        assert (dest/'standalone-default.txt').read_text().startswith(str(int(mode))+'-')
        assert (dest/'MultiDiskSearchCLI.exe').exists()==mcp
        with winreg.OpenKey(winreg.HKEY_CURRENT_USER,registration) as k:
            assert winreg.QueryValueEx(k,'DisplayVersion')[0]==VERSION
            assert winreg.QueryValueEx(k,'UninstallString')[0]=='"'+str(dest/'Uninstall.exe')+'"'
        manifest=json.loads((dest/'payload-manifest.json').read_text())
        assert manifest['version']==VERSION
        for item in manifest['files']:
            assert digest(dest/item['path'])==item['sha256'],item['path']
        report=root/'smoke.json'
        run(dest/'MultiDiskSearch.exe','--smoke-test','--report',report,env=env)
        result=json.loads(report.read_text())
        assert result['version']==VERSION and result['rendered'] and not result['warnings']
        print('Verified manifest, registration, shortcut, startup',mcp,shortcut,mode,flush=True)

    def removed():
        assert not plugin.exists() and not link.exists()
        assert not (dest/'Uninstall.exe').exists() and not (dest/'MultiDiskSearch.exe').exists()
        try:
            winreg.OpenKey(winreg.HKEY_CURRENT_USER,registration)
        except FileNotFoundError:
            return
        raise AssertionError('Uninstall registration left behind')

    media = root/'Test media'
    media.mkdir()
    clip = media/'clip.mov'
    clip.write_bytes(b'fixture')

    def create_data():
        settings.write_text(json.dumps({'index_folder':str(index.parent), 'roots':[str(media)],
                                       'worker_limit':2, 'method':'index_first', 'auto_index':False}))
        search([str(media)], set(), Event(), refresh=True, index_folder=str(index.parent))
        movie.touch()

    def check_index():
        matches, _, _ = search([str(media)], {'clip.mov'}, Event(), indexed=True, readonly_index=True,
                               index_folder=str(index.parent))
        assert matches['clip.mov'] and clip.read_bytes()==b'fixture'

    if '--negative' in sys.argv:
        run(harness, package_path, 'problem', env=env)
        ui('fresh-custom')
        create_data()
        saved=[digest(p) for p in (settings,index,plugin,dest/'MultiDiskSearch.exe')]
        def reject(exe, expected, *args):
            # NSIS requires /D last and unquoted, including paths with spaces.
            code=subprocess.run(f'"{root/exe}" /S ' + ' '.join(args),env=env,timeout=30).returncode
            assert code==expected,(code,expected)
            assert saved==[digest(p) for p in (settings,index,plugin,dest/'MultiDiskSearch.exe')]
        reject('remove.exe',1638,'/EXPECTED=0.0.0',f'/D={dest}')
        reject('remove.exe',2,f'/EXPECTED={VERSION}',f'/D={root}')
        for locked in ('MultiDiskSearch.exe','MultiDiskSearchCLI.exe'):
            with (dest/locked).open('rb'):
                reject('remove.exe',32,f'/EXPECTED={VERSION}',f'/D={dest}')
                reject('install.exe',32,f'/D={dest}')
        with (dest/'_internal/Main.qml').open('rb'):
            reject('remove.exe',32,f'/EXPECTED={VERSION}',f'/D={dest}')
            reject('install.exe',32,f'/D={dest}')
        print('Locked QML file detected and removable after release',flush=True)
        print('Stale version, wrong folder and locked binaries rejected before changes',flush=True)
        run(setup,'/S',env=env)
        verify(True,False,False)
        run(root/'RemoveMultiDiskSearch.exe','/S',env=env)
        removed()
        assert saved[:2]==[digest(settings),digest(index)]
        check_index()
        print('Silent update and removal kept settings and working index',flush=True)
        ui('fresh')
        index.unlink()
        with sqlite3.connect(index) as db:
            db.execute('CREATE TABLE unrelated(id integer)')
        db.close()
        before=digest(index)
        run(harness,root/'RemoveMultiDiskSearch.exe','remove-foreign',env=env)
        removed()
        assert before==digest(index) and movie.exists()
        print('Standalone removal rejected foreign database',flush=True)
        return

    if '--history' in sys.argv:
        seven = Path(os.environ['ProgramFiles'])/'7-Zip/7z.exe'
        create_data()
        saved = [digest(p) for p in (settings,index)]
        cases = [('1.1.2','upgrade'), ('2.1.4','upgrade'), ('2.1.6','remove')]
        if VERSION == '2.0.0':
            cases.append(('2.1.27','upgrade'))
        for version, mode in cases:
            package = ROOT/'dist'/f'MultiDiskSearch-{version}-Setup.exe'
            archive = package
            if version!='1.1.2':
                archive = root/'historic-engine.exe'
                run(harness,package,'extract',archive)
            run(seven, 'x',archive,'-y','-aos','-x!$PLUGINSDIR',f'-o{dest}',stdout=subprocess.DEVNULL)
            assert (dest/'VERSION.txt').read_text().strip()==version
            with winreg.CreateKey(winreg.HKEY_CURRENT_USER,key+r'\MultiDiskSearch') as k:
                winreg.SetValueEx(k,'InstallDir',0,winreg.REG_SZ,str(dest))
            modern=version!='1.1.2'
            if modern:
                (dest/'standalone-default.txt').write_text('1-123')
                (dest/'mcp-install.id').write_text('555')
            link.touch()
            print('Historical payload',version,mode,flush=True)
            if VERSION == '2.0.0' and version == '2.1.27':
                version_file = dest/'VERSION.txt'
                version_bytes = version_file.read_bytes()
                original = digest(dest/'MultiDiskSearch.exe')
                try:
                    for newer in ('2.1.28', '3.0.0'):
                        version_file.write_text(newer)
                        for app in (setup, root/'RemoveMultiDiskSearch.exe'):
                            result = subprocess.run([str(app), '/S'], cwd=ROOT, env=env, timeout=30)
                            assert result.returncode == 1638, result.returncode
                finally:
                    version_file.write_bytes(version_bytes)
                assert digest(dest/'MultiDiskSearch.exe') == original
                assert saved == [digest(p) for p in (settings,index)]
                check_index()
                print('Unknown newer versions and account data protected from downgrade',flush=True)
            if mode=='upgrade':
                ui(mode)
                verify(modern,True,modern)
                if modern:
                    assert (dest/'mcp-install.id').read_text()=='555'
                    ui('drop-mcp')
                    verify(False,True,True)
                    assert not (dest/'mcp-install.id').exists()
                    assert not (dest/'_internal/McpPanel.qml').exists()
            ui('remove')
            removed()
            assert saved==[digest(p) for p in (settings,index)]
            check_index()
            assert not list(dest.rglob('*.*')),list(dest.rglob('*.*'))[:5]
        print('Historical scenarios passed',flush=True)
        return

    ui('fresh')
    verify(False,True,True)
    ui('back')
    ui('remove')
    removed()
    ui('fresh-custom')
    verify(True,False,False)
    (dest/'MultiDiskSearchCLI.exe').unlink()
    (dest/'_internal/Main.qml').unlink()
    ui('repair')
    verify(True,False,False)
    ui('remove')
    removed()
    create_data()
    override.write_text('0:1-123456')
    with sqlite3.connect(covers) as db:
        db.execute('CREATE TABLE covers (key TEXT PRIMARY KEY, image TEXT NOT NULL)')
        db.execute("INSERT INTO covers VALUES ('fixture', 'synthetic cover')")
    db.close()
    profile_files = (settings, index, override, covers)
    saved = [digest(p) for p in profile_files]
    ui('fresh')
    verify(False,True,False)
    assert saved==[digest(p) for p in profile_files]
    check_index()
    ui('remove')
    removed()
    assert saved==[digest(p) for p in profile_files]
    ui('fresh')
    verify(False,True,False)
    check_index()
    assert saved==[digest(p) for p in profile_files]
    ui('remove-settings')
    removed()
    assert not settings.exists() and not override.exists() and not covers.exists() and digest(index)==saved[1]
    settings.write_text(json.dumps({'index_folder':str(index.parent)}))
    ui('fresh')
    ui('remove-index')
    removed()
    assert not index.exists() and settings.exists() and movie.exists()
    FileIndex(index.parent).close()
    ui('fresh')
    stray=dest/'_internal'/'unrelated.mov'
    stray.touch()
    (profile/'qt.log').touch()
    ui('remove-settings-index')
    removed()
    assert not settings.exists() and not index.exists() and stray.exists() and movie.exists()
    assert not (profile/'qt.log').exists()
    print('All data retention choices and reinstall checks passed',flush=True)


if __name__=='__main__':
    if not __debug__:
        raise RuntimeError('Run without -O')
    key = 'Software\\MDS-QA-'+uuid.uuid4().hex
    with tempfile.TemporaryDirectory(dir=BUILD,prefix='MDS-fixture-') as temp:
        try:
            qa(Path(temp),key)
        finally:
            def cleanup(subkey):
                assert subkey==key or subkey.startswith(key+'\\')
                try:
                    with winreg.OpenKey(winreg.HKEY_CURRENT_USER,subkey) as k:
                        while winreg.QueryInfoKey(k)[0]:
                            cleanup(subkey+'\\'+winreg.EnumKey(k,0))
                    winreg.DeleteKey(winreg.HKEY_CURRENT_USER,subkey)
                except FileNotFoundError:
                    pass
            cleanup(key)
