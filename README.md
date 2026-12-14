# MultiDiskSearch 2.0

MultiDiskSearch finds and relinks missing media in DaVinci Resolve Studio. It searches saved drives, folders, and network shares using direct scans, a local file index, or both. Use it inside Resolve for the open project or from Windows to search and relink a queue of projects.

**AI integration is optional.** Both relinking workflows work without MCP. Agent access is opt-in and starts read-only.

[Download v2.0.0 for Windows](https://github.com/technicallyalex/MultiDiskSearch/releases/download/v2.0.0/MultiDiskSearch-2.0.0-Setup.exe) · [2.0 overhaul](#20-overhaul) · [User guide](docs/USER_GUIDE.txt)

![MultiDiskSearch results with four ready matches and one duplicate to review](docs/images/v2-search-results.png)

*Screenshots use example projects, media, and paths.*

## 2.0 overhaul

| Area | Before (1.1.2) | After (2.0.0) |
| --- | --- | --- |
| Project scope | Open project or current timeline. | Standalone mode can search and relink across a queue of projects. |
| Relinking | One clip per call, with path verification. | Batches by destination folder and verifies each clip. |
| AI access | Desktop controls only. | Optional MCP server. Project changes are blocked by default. |
| Updates | Downloads an eligible update automatically after a check. | Review release notes before choosing to download. Cancel a download in progress. |
| Setup | Install and uninstall. | Repair the installation, change optional components, choose what data to keep on uninstall, and copy diagnostics when setup stops. |

[Full 2.0 release notes](docs/RELEASE_NOTES.md#multidisksearch-200)

## Install or upgrade

**Requirements** are 64-bit Windows 10 or 11 and DaVinci Resolve Studio 21.2. Setup includes the app runtime. Local FFmpeg is optional for source previews.

1. Download the Windows installer and its SHA-256 checksum from [GitHub Releases](https://github.com/technicallyalex/MultiDiskSearch/releases).
2. Run Setup. Use **Standalone mode** to choose whether to enable Windows launch and add a Start menu shortcut. Select **MCP server** to install the optional AI integration. Setup always registers the Resolve integration.
3. Select **Install** or **Update**, approve the Windows prompt, and restart Resolve Studio.

Setup preserves saved locations, indexes, covers, and existing component choices by default.

On 1.1.0 through 1.1.2, use **Settings → Check for updates**. On 1.0.0 or 1.0.1, download and run the installer directly.

## Relink media in Resolve

1. Open the project in Resolve Studio. Choose **Workspace → Workflow Integrations → MultiDiskSearch**.
2. Use **Add disk or folder** under **Search Locations**. MultiDiskSearch saves each location.
3. Select **Entire project** or **Current timeline**, set the search method, and choose **Find missing media**.
4. Single matches are ready to relink. Use **Choose source** to review duplicates. The optional **Closest folder match** policy under **Settings → Index → Duplicate files** looks for the candidate that preserves the most consecutive parent folders from the original path. Ties and candidates with no shared parent folders require review.
5. Select **Relink _n_ matches**. Review any failures, then save the project in Resolve.

**All sources found** means each missing clip has a candidate. **All missing clips relinked** means Resolve verified the new paths. Use **Coverage details** for limited searches and **Search drives directly** to check files on disk.

## Relink a queue of projects

Enable **Standalone mode** in Setup or in the Resolve integration’s Settings. Turn on local external scripting in Resolve Studio, then launch MultiDiskSearch from Windows.

1. Save and close the active Resolve project, then select **Choose projects → Connect to Resolve**. Standalone mode opens and closes queued projects one at a time in Resolve. Closing your active project first lets the queue switch projects safely. Leave Resolve idle while it runs.
2. Select single-user projects from one library folder and choose **Use selected projects**.
3. Add search locations and choose **Find missing media**. MultiDiskSearch checks the selected projects and searches for their missing files together.
4. Review the matches and select **Relink _n_ matches**. **Relink and save** updates each affected project in place. **Back up first…** exports a `.drp` backup of each affected project before updating it. These backups contain project data. Source footage stays on disk.

Stopping the queue finishes the current project and keeps earlier saves. Review the affected project in Resolve after any relink or save failure.

![Standalone project browser with two projects selected for relinking](docs/images/v2-project-browser.png)

## Search methods and the index

| Method | What it checks |
| --- | --- |
| **Drives directly** | Files currently in the saved locations. |
| **File index** | Saved index snapshots, with candidate files checked on disk. |
| **Index first, then disks** | The index first, then disks for filenames without a usable indexed match. |

The index stores filenames, paths, and metadata from saved locations and their subfolders. Source media stays on the drives. Automatic updates keep the index current while MultiDiskSearch is open. Under **Settings → Index**, choose a local index folder, refresh or rebuild the index, or change **Search workers** from **Auto** to a manual limit. [Index controls screenshot](docs/images/v2-index-settings.png)

## Optional AI integration

Install **MCP server** through Setup, turn on **Enable MCP** under **Settings → MCP Access**, and copy the setup prompt into your agent. Have the agent verify the host, active Resolve project, and permissions before working.

- **Read-only by default.** With **Block project changes** on, the agent can find missing clips, compare sources, and prepare a list of proposed matches. The agent is blocked from relinking. To use its findings, run the search in MultiDiskSearch, review and select the sources, then click **Relink _n_ matches** yourself.
- **Explicit write access.** Turn off **Block project changes**, confirm the permission change, and reconnect the agent with write access. The server requires exact clip-to-file selections, an explicit confirmation flag, and a current search plan. It verifies each relink.
- **Access can be turned off.** Turning MCP off blocks new calls and restores write protection. A relink already inside Resolve can finish.

The server runs locally over stdio without opening a network port. An agent may share project metadata and paths with its AI provider. [MCP and command-line guide](docs/MCP_GUIDE.txt)

## Updates, repair, and uninstall

- **Update.** Open **Settings → Check for updates** to review a release. Choose **Download and install** to start. MultiDiskSearch verifies the installer checksum and waits for active work before requesting Windows approval.
- **Recover from a setup blocker.** Close any listed apps. For a file or folder error, use **Open folder** to inspect the affected location or **Copy details** to collect the diagnostic information before retrying.
- **Repair or uninstall.** Run Setup again to repair, change components, or uninstall. You can also uninstall from **Windows Settings → Apps → Installed apps**. Settings and project covers share one removal option. The index has a separate option. Setup keeps both by default and leaves Resolve projects and media in place.

## Matching and support

MultiDiskSearch matches the original filename and extension. It skips accessible media, protected system folders, and directory links. Automatic matching excludes renamed files, image-sequence patterns, spanned camera packages, and advanced synced-media or subclip workflows.

**Current timeline** covers directly used video and audio sources. Nested timeline, compound clip, and multicam internals are outside that scope. Relinking a shared Media Pool source updates the timelines that use it.

For missing footage, check the saved locations and filenames, then try **Drives directly**. For a missing integration menu item, finish Setup and restart Resolve Studio. Report issues with the app, Windows, and Resolve versions and the relevant diagnostic details. [GitHub Issues](https://github.com/technicallyalex/MultiDiskSearch/issues)

[User guide](docs/USER_GUIDE.txt) · [QA and compatibility](docs/QA_REPORT.md) · [Build instructions](docs/BUILD.md) · [Third-party notices](packaging/THIRD_PARTY_NOTICES.md)

MultiDiskSearch is an independent application. DaVinci Resolve is a trademark of Blackmagic Design.
