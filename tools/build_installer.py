"""Build the bundled Windows v1 application and NSIS installer."""
import argparse
import hashlib
import importlib.metadata
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from version import VERSION
from standalone_help import SUMMARY, DETAILS
from xml.sax.saxutils import escape


def setup_layout():
    template = (ROOT/'packaging/Setup.xaml').read_text(encoding='utf-8')
    sections = ''.join(
        f'<TextBlock Margin="0,12,0,4" Foreground="#F1F4FA" FontWeight="SemiBold">{escape(item["title"])}</TextBlock>'
        f'<TextBlock Foreground="#C2C9D3" TextWrapping="Wrap">{escape(item["body"])}</TextBlock>'
        for item in DETAILS)
    return template.replace('__STANDALONE_SUMMARY__', escape(SUMMARY, {'"': '&quot;'})).replace(
        '<!-- STANDALONE_DETAILS -->', sections)



OPTIONAL = {'MultiDiskSearchCLI.exe', '_internal/McpPanel.qml', 'MCP_GUIDE.txt'}


def file_actions(build, payload):
    # The UI resolves numeric activity IDs from this same immutable inventory.
    names = {p.relative_to(payload).as_posix() for p in payload.rglob('*') if p.is_file()}
    names.update(('Uninstall.exe', 'payload-manifest.json', 'standalone-default.txt', 'mcp-install.id'))
    reserved = ['MultiDiskSearch.exe', 'Register-Plugin.ps1', 'VERSION.txt', 'payload-manifest.json', 'Uninstall.exe']
    names = sorted(names.difference(reserved)) + reserved
    (build/'activity.txt').write_text('\n'.join(names), encoding='utf-8')
    copy, optional, remove, drop_optional, check_remove = [], [], [], [], []
    ids = {'DEFAULT_ID': 'standalone-default.txt', 'COMPONENT_ID': 'mcp-install.id', 'MANIFEST_ID': 'payload-manifest.json',
           'APP_ID': 'MultiDiskSearch.exe', 'CLI_ID': 'MultiDiskSearchCLI.exe'}
    (build/'ids.nsh').write_text(''.join(f'!define {k} {names.index(v)}\n' for k, v in ids.items()), encoding='ascii')
    for i, name in enumerate(names):
        path = name.replace('/', '\\').replace('$', '$$')
        check_remove.append(f'!insertmacro CheckUnlocked "{path}" {i}')
        if name not in ('standalone-default.txt', 'mcp-install.id'):
            actions = optional if name in OPTIONAL or name == 'payload-manifest.json' else copy
            folder = path.rpartition('\\')[0]
            actions.extend(['ClearErrors', f'SetOutPath "$INSTDIR\\{folder}"' if folder else 'SetOutPath "$INSTDIR"',
                            f'!insertmacro FailIfErrors {i} 1002',
                            f'!insertmacro Activity {i} 5', f'File "${{PAYLOAD}}\\{path}"',
                            f'!insertmacro FailIfErrors {i} 1002',
                            f'!insertmacro Activity {i} 1'])
        delete = [f'${{If}} ${{FileExists}} "$INSTDIR\\{path}"', 'ClearErrors',
                       f'Delete "$INSTDIR\\{path}"', f'!insertmacro FailIfErrors {i} 1006',
                       f'!insertmacro Activity {i} 2', '${EndIf}']
        remove.extend(delete)
        if name in OPTIONAL or name == 'mcp-install.id':
            drop_optional.extend(delete)
    folders = {parent for name in names for parent in Path(name).parents if parent != Path('.')}
    remove.extend(f'RMDir "$INSTDIR\\{folder}"' for folder in sorted(folders, reverse=True))
    remove.append('RMDir "$INSTDIR"')
    for kind, lines in [('copy', copy), ('optional', optional), ('remove', remove),
                        ('remove-optional', drop_optional), ('check-remove', check_remove)]:
        (build/f'{kind}.nsh').write_text('\n'.join(lines)+'\n', encoding='utf-8-sig')


def build_setup(build, payload, setup, nsis, environment, removal=False):
    from PySide6.QtGui import QIcon
    wordmark = build/'setup-wordmark.png'
    if not QIcon(str(ROOT/'assets/brand/mds-lockup.svg')).pixmap(1144, 140).save(str(wordmark), 'PNG'):
        raise RuntimeError('Could not render the setup wordmark.')
    engine = build/('removal-engine.exe' if removal else 'installer-engine.exe')
    flags = [str(nsis), '/V2', f'/DAPP_VERSION={VERSION}', f'/DPAYLOAD={payload}', f'/DLISTS={build}']
    subprocess.run([*flags, *(['/DREMOVE'] if removal else []),
                    f'/DOUTPUT={engine}', str(ROOT/'packaging/installer.nsi')], check=True, cwd=ROOT, env=environment)
    framework = Path(environment['WINDIR'])/'Microsoft.NET/Framework64/v4.0.30319'
    layout = build/'Setup.xaml'
    layout.write_text(setup_layout(), encoding='utf-8')
    metadata = build/'setup-version.cs'
    role = 'Uninstall' if removal else 'Setup'
    metadata.write_text(f'[assembly: System.Reflection.AssemblyVersion("{VERSION}.0")]\n'
                        f'[assembly: System.Reflection.AssemblyInformationalVersion("{VERSION}")]\n'
                        f'[assembly: System.Reflection.AssemblyTitle("MultiDiskSearch {VERSION} {role}")]\n', encoding='utf-8')
    subprocess.run([
        str(framework/'csc.exe'), '/nologo', '/target:winexe', '/platform:x64', '/optimize+', '/codepage:65001',
        f'/out:{setup}', f'/win32icon:{payload/"app.ico"}', '/reference:System.Windows.Forms.dll',
        '/reference:System.Xaml.dll,System.Web.Extensions.dll,System.Drawing.dll,System.Management.dll', f'/lib:{framework/"WPF"}',
        *(['/define:REMOVE'] if removal else [f'/resource:{build/"removal-engine.exe"},remover']),
        f'/resource:{build/"activity.txt"},activity', str(ROOT/'packaging/Removal.cs'),
        '/reference:WindowsBase.dll,PresentationCore.dll,PresentationFramework.dll',
        f'/resource:{engine},installer', f'/resource:{wordmark},wordmark',
        f'/resource:{layout},layout', str(metadata), str(ROOT/'packaging/Setup.cs')
    ], check=True, cwd=ROOT, env=environment)
    if removal:
        generator = build/'generate-removal.exe'
        subprocess.run([*flags, f'/DUI={setup}', f'/DOUTPUT={generator}', str(ROOT/'packaging/removal-bootstrap.nsi')],
                       check=True, cwd=ROOT, env=environment)
        subprocess.run([str(generator)], cwd=build, check=True, env=environment)
        if not (payload/'Uninstall.exe').is_file():
            raise RuntimeError('Missing uninstaller')


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--nsis', type=Path, default=ROOT/'build-tools/nsis-3.12/makensis.exe')
    parser.add_argument('--output', type=Path, default=ROOT/'dist', help='Directory for the installer and checksum.')
    args = parser.parse_args()
    if sys.platform != 'win32' or not args.nsis.is_file():
        raise RuntimeError('Build on Windows with the NSIS compiler available via --nsis.')
    build = ROOT/'build'
    output = args.output.resolve()
    build.mkdir(exist_ok=True)
    output.mkdir(exist_ok=True)
    environment = os.environ.copy()
    windows = Path(os.environ.get('WINDIR', 'C:/Windows'))
    environment['PATH'] = os.pathsep.join(str(p) for p in (
        Path(sys.executable).parent, Path(sys.base_prefix), Path(sys.base_prefix)/'DLLs',
        windows/'System32', windows))
    for key in ('QT_PLUGIN_PATH','QT_QPA_PLATFORM_PLUGIN_PATH','QML2_IMPORT_PATH','PYTHONPATH'):
        environment.pop(key, None)
    from PySide6.QtGui import QGuiApplication, QIcon
    app = QGuiApplication.instance() or QGuiApplication([])
    icon = build/'app.ico'
    if not QIcon(str(ROOT/'assets/brand/mds-icon.svg')).pixmap(256,256).save(str(icon), 'ICO'):
        raise RuntimeError('Could not generate installer icon.')
    parts = tuple(int(n) for n in VERSION.split('.')) + (0,)
    version_info = build/'version-info.txt'
    version_info.write_text(f'''VSVersionInfo(ffi=FixedFileInfo(filevers={parts!r}, prodvers={parts!r}, mask=0x3f, flags=0, OS=0x40004, fileType=1, subtype=0, date=(0,0)), kids=[StringFileInfo([StringTable('040904B0', [StringStruct('ProductName','MultiDiskSearch'), StringStruct('FileDescription','MultiDiskSearch'), StringStruct('FileVersion','{VERSION}'), StringStruct('ProductVersion','{VERSION}')])]), VarFileInfo([VarStruct('Translation',[1033,1200])])])''', encoding='utf-8')
    command = [sys.executable, '-m', 'PyInstaller', '--noconfirm', '--clean', '--onedir', '--windowed',
               '--name', 'MultiDiskSearch', '--icon', str(icon), '--version-file', str(version_info),
               '--distpath', str(build/'bundle'), '--workpath', str(build/'pyinstaller'),
               '--specpath', str(build), '--additional-hooks-dir', str(ROOT/'packaging/hooks'),
               '--hidden-import', 'PySide6.QtSvg', '--hidden-import', 'watchdog.observers.read_directory_changes']
    for name in ('Main.qml','ProjectQueue.qml','Theme.qml','ActionButton.qml','ChoiceBox.qml','NumberBox.qml','PanelDialog.qml','SettingsLink.qml','qmldir'):
        command += ['--add-data', f'{ROOT/name}:.']
    command += ['--add-data', f'{ROOT/"assets"}:assets', str(ROOT/'qt_app.py')]
    subprocess.run(command, cwd=ROOT, check=True, env=environment)
    payload = build/'bundle/MultiDiskSearch'
    subprocess.run([sys.executable, '-m', 'PyInstaller', '--noconfirm', '--onefile', '--console',
                    '--name', 'MultiDiskSearchCLI', '--version-file', str(version_info),
                    '--distpath', str(payload), '--workpath', str(build/'pyinstaller-cli'),
                    '--specpath', str(build), str(ROOT/'headless.py')], cwd=ROOT, check=True, env=environment)
    shutil.copy2(ROOT/'McpPanel.qml', payload/'_internal/McpPanel.qml')
    shutil.copy2(ROOT/'docs/MCP_GUIDE.txt', payload/'MCP_GUIDE.txt')
    for name in ('MultiDiskSearch.py','resolve_bridge.py','relink_core.py'):
        shutil.copy2(ROOT/name, payload/name)
    shutil.copy2(ROOT/'packaging/Register-Plugin.ps1', payload/'Register-Plugin.ps1')
    shutil.copy2(ROOT/'docs/USER_GUIDE.txt', payload/'USER_GUIDE.txt')
    shutil.copy2(ROOT/'packaging/THIRD_PARTY_NOTICES.md', payload/'THIRD_PARTY_NOTICES.md')
    shutil.copy2(icon, payload/'app.ico')
    (payload/'VERSION.txt').write_text(VERSION+'\n', encoding='utf-8')
    licenses = payload/'licenses'
    licenses.mkdir(exist_ok=True)
    for name in ('LGPL-3.0.txt','GPL-3.0.txt'):
        shutil.copy2(ROOT/'build-tools/licenses'/name, licenses/name)
    python_license = Path(sys.base_prefix)/'LICENSE.txt'
    if not python_license.exists():
        raise RuntimeError('Python distribution license is missing.')
    shutil.copy2(python_license, licenses/'Python-LICENSE.txt')
    for package in ('pyside6-essentials','pyside6-addons','shiboken6','pyinstaller','watchdog'):
        distribution = importlib.metadata.distribution(package)
        for entry in distribution.files or []:
            if 'licenses/' in str(entry).replace('\\','/'):
                source = Path(distribution.locate_file(entry))
                if source.is_file():
                    target = licenses/package/source.name
                    target.parent.mkdir(parents=True,exist_ok=True)
                    shutil.copy2(source,target)
    nsis_license = args.nsis.parent/'COPYING'
    if nsis_license.exists(): shutil.copy2(nsis_license, licenses/'NSIS-COPYING.txt')
    forbidden = ('Qt6Charts','Qt6Graphs','Qt6DataVisualization','Qt6WebEngine','Qt6VirtualKeyboard')
    unwanted = [p.name for p in payload.rglob('*.dll') if p.name.startswith(forbidden)]
    if unwanted: raise RuntimeError('Unneeded Qt modules were collected: '+', '.join(unwanted))
    file_actions(build, payload)
    build_setup(build, payload, build/'RemoveMultiDiskSearch.exe', args.nsis, environment, removal=True)
    manifest = {'application':'MultiDiskSearch','version':VERSION,
                'python':sys.version.split()[0], 'PySide6':importlib.metadata.version('PySide6'),
                'files':[{'path':p.relative_to(payload).as_posix(),'bytes':p.stat().st_size,
                          'sha256':hashlib.sha256(p.read_bytes()).hexdigest()}
                         for p in sorted(payload.rglob('*')) if p.is_file()]}
    (payload/'payload-manifest.json').write_text(json.dumps(manifest,indent=2),encoding='utf-8')
    manifest['files'] = [entry for entry in manifest['files'] if entry['path'] not in OPTIONAL]
    (build/'standard-manifest.json').write_text(json.dumps(manifest,indent=2),encoding='utf-8')
    setup = output/f'MultiDiskSearch-{VERSION}-Setup.exe'
    build_setup(build, payload, setup, args.nsis, environment)
    digest = hashlib.sha256(setup.read_bytes()).hexdigest()
    Path(str(setup)+'.sha256').write_text(f'{digest}  {setup.name}\n',encoding='ascii')
    print(json.dumps({'installer':str(setup),'bytes':setup.stat().st_size,'sha256':digest}))


if __name__ == '__main__':
    main()
