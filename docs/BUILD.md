# Build MultiDiskSearch

Build on 64-bit Windows with Python 3.14, NSIS 3.12 and the Windows .NET Framework 4.x compiler and WPF assemblies.
The branded setup window embeds the NSIS install and removal engines. Silent updates use the install engine with `/S /UPDATEPID=<pid>`. Windows Installed Apps launches a self-relocating uninstaller with the same removal page and engine as setup. Silent uninstall preserves profile data.

1. Create a virtual environment and install requirements.txt and packaging/requirements-build.txt.
2. Download the portable NSIS 3.12 archive from the official NSIS SourceForge project and unpack it under build-tools/nsis-3.12, or pass its compiler path with --nsis.
3. Place the official GNU LGPL v3 and GPL v3 license texts in build-tools/licenses/LGPL-3.0.txt and GPL-3.0.txt. These accompany the bundled Qt runtime.
4. Run the regression suite and installer builder from the repository root:

```powershell
.\.venv\Scripts\python.exe -B -m unittest discover -s tests -v
.\.venv\Scripts\python.exe -B tools\build_installer.py
```

The builder uses PyInstaller with a QML module allowlist, copies the Resolve host components and license notices, generates a payload hash inventory, and compiles packaging/installer.nsi. Output is `dist/MultiDiskSearch-<version>-Setup.exe` with a SHA-256 checksum.

Use `--output dist/release-2.0.0` to stage the 2.0.0 release assets separately from earlier local builds. Set `MDS_QA_SETUP` to the staged installer path when validating that package.

## Windows maintenance tests

After building, run these commands one at a time from the repository root on a Windows desktop. The fixtures use separate process names so an open MultiDiskSearch session can stay running.

```powershell
.\.venv\Scripts\python.exe -B tools\qa_installer.py
.\.venv\Scripts\python.exe -B tools\qa_installer.py --negative
.\.venv\Scripts\python.exe -B tools\qa_installer.py --history
```

The default run covers clean and custom installs, repair, reinstall and all four account cleanup choices. The negative run checks blocked operations, silent maintenance and protection of unrelated data. History uses 7-Zip and archived setup files in `dist` to verify supported upgrades and rejection of newer installations. Use only trusted local archives.

The tests compile non-elevating fixtures with a temporary per-user registry key, installation folder, Start menu, Resolve registration directory and profile. They check the packaged app and index lookup. Validate the unmodified installer separately on a disposable Windows machine for machine-wide registry, UAC and Windows Installed Apps behavior.

The frontend is a bundled Qt Quick executable. The Resolve integration launcher stays with the installed app, and setup registers it in Resolve's Workflow Integration Plugins directory. No Blackmagic SDK binaries or FFmpeg executable are distributed.

Tests and build outputs are separate from the installed application. Source logo outlines can be regenerated with tools/trace_brand.py; the approved design reference is under design/branding/variations/.

References: https://nsis.sourceforge.io/Download, https://nsis.sourceforge.io/License, https://pyinstaller.org/en/stable/.

## Optional server

Fresh installations omit the CLI, McpPanel.qml and MCP_GUIDE.txt by default.
Run setup interactively to add or remove them. Silent updates preserve the
component selection. Setup maintains a local installation identifier so adding
the component back requires enabling access again. Upgrading a bundled CLI
keeps its existing access preference. Each selection has its own file manifest.
