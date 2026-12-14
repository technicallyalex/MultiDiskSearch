# MultiDiskSearch validation

Platform: Windows x64. Resolve API baseline: DaVinci Resolve Studio 21.2.0.6.

## Version 2.0.0 release candidate

- All 78 automated tests passed, covering search and indexing, timeline scope, duplicate review, batch relink verification, project covers, and the updater.
- A rendered Settings test verified that inactive tabs retain a subtle outline on hover, while the selected tab connects to its panel.
- Isolated Windows setup tests passed for clean install, optional components, repair, reinstall, and uninstall. The rebuilt 2.0.0 installer upgraded public 1.1.2 and replaced local test builds 2.1.4 and 2.1.27 in place, preserving settings, indexes, and component choices. It rejected synthetic 2.1.28 and 3.0.0 version markers.
- Installer failure tests covered running applications, locked executables and runtime files, wrong folders, stale versions, diagnostics, and retry. Settings, project covers, and indexes followed the requested retention choices. The uninstaller rejected a database it did not own.
- The packaged app rendered without QML warnings after fixture installs. The packaged MCP server passed initialization, exposed read-only tools, and rejected calls after its access switch was turned off.
- The published 2.0.0 installer and SHA-256 checksum are available on [GitHub Releases](https://github.com/technicallyalex/MultiDiskSearch/releases/tag/v2.0.0). The published installer matches the tested package.
- Isolated upgrades from the exact public 1.0.0 through 1.1.2 installers preserved settings and a usable index, re-registered Workflow Integration, and launched 2.0.0. The 1.1.0 through 1.1.2 fixtures exercised the same silent update arguments used by their built-in updater, including waiting for the previous process to exit.

The installer tests used synthetic data, isolated registration, and non-elevated fixtures. This candidate still needs an end-to-end UAC and live Resolve relink check on a disposable Windows installation.

## Version 1.1.0

- 43 regression tests passed. Coverage includes automatic storage scheduling, recursive file notifications, index snapshots and fallback, timeline scope, version comparison and installer checksum validation.
- The local in-place installer was exercised against an existing installation. Setup waited for the supplied process to exit, replaced the registered build and passed the installed startup check.
- Filesystem change notifications were exercised on an installed build using temporary files and subfolders. The timeline filter was also checked against an open Resolve project without changing its media.
- A full upgrade initiated by the app from a future public release remains untested. Scheduling behavior is covered by simulated storage layouts rather than performance benchmarks across physical disks and network shares.

## Version 1.0.1 baseline

## Automated coverage

20 passing regression checks cover launcher execution in Resolve's integration context, bundled-runtime selection, recursive scanning, duplicates, unavailable locations, protected folders, cancellation counts, project-switch protection, target verification, retries, saved-settings validation, filtering, progress, logo rendering and QML loading at normal and compact sizes.

The packaged executable is checked independently for QML/plugin loading, window-icon rendering and startup without an external Python installation. Installer registration is checked for a valid absolute application path and ownership-safe removal. Saved settings and media are outside the uninstall targets.

## Compatibility scope

Windows x64 is the launch platform. Automatic matching is filename/extension based. Image sequences, renamed footage, spanned camera packages and advanced synced-media/subclip workflows are not covered. Production-scale NAS behavior, high-DPI/multi-monitor layouts and broad camera-format compatibility require additional testing. Interface preview images are not presented as evidence of a live relink.

## Package results

- Windows setup executable compiled successfully with no compiler warnings.
- Bundled executable starts, loads its QML interface and SVG icon, and renders without QML warnings.
- The same check passes after relocation into a folder containing spaces, with Python removed from PATH.
- Resolve registration and version/path metadata pass. Removal protects registrations belonging to another application directory.
- Original Resolve registration and saved search settings were preserved during validation.
- Payload hashes, setup SHA-256 and executable version resources are verified.
- The elevated setup wizard itself has not been run end-to-end under an administrator account here. Full interactive installed-plugin and clean-machine checks remain separate from the payload checks above.
