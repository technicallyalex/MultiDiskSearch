# MultiDiskSearch 2.0.0

**2.0 is a major overhaul of MultiDiskSearch.** It expands the single-project relinking tool into a Windows app that can search and relink a queue of Resolve projects, batches relinks inside Resolve, and rebuilds how updates, repair, and removal work. Both relinking workflows are available without the optional AI integration.

### Search and relink across projects

- **Standalone mode** searches your saved drives, folders, network shares, and indexes for missing media across several projects in one pass. Select single-user projects from one library folder, then review their matches together before applying changes.
- Find projects by name or notes and sort by name, modification date, or creation date. Load a preview from a project’s edit or assign a saved cover to identify it later.
- **Relink and save** updates each affected project in place. Choose **Back up first** to export a `.drp` for each affected project before updating it. The queue opens projects one at a time in Resolve, so save and close your active project before starting.

### Batch relinking and verification in Resolve

- MultiDiskSearch groups clips by destination folder and sends each group to Resolve in batches. It reads back each clip’s path to verify the result and keeps failed targets available for retry.
- **All sources found** means every missing clip has a candidate. **All missing clips relinked** confirms that Resolve reported and MultiDiskSearch verified the new paths. Save the project in Resolve after reviewing the result.
- Open the integration from **Workspace → Workflow Integrations → MultiDiskSearch** to work on the open project or current timeline.

### Optional agent access with project safeguards

- Install and enable the local MCP server to let an agent inventory missing clips, search saved locations, compare duplicates, and prepare proposed source paths. Access is off by default. When enabled, **Block project changes** defaults to on. Review the proposed paths and start the relink yourself in MultiDiskSearch.
- Agent-driven relinking requires you to turn off **Block project changes** and reconnect with write access. The server requires exact source paths, explicit confirmation, and a current search plan. It rejects stale plans and verifies each relink.
- The server runs locally without opening a network port. Your agent may share project names or file paths with its AI provider.

### Updates, repair, and removal

- **Check for updates** shows release notes before downloading. You can cancel the download. MultiDiskSearch verifies the installer checksum before asking for Windows approval.
- Run Setup again to repair the installation, change standalone or MCP options, or uninstall. Upgrades preserve existing choices and user data by default. During removal, choose separately whether to keep settings and project covers or remove the index.
- When setup is blocked, see which apps or paths are involved and copy diagnostics before retrying. During install or removal, open **Show file activity** to see the latest file operations.

### Install or upgrade

Requires 64-bit Windows 10 or 11 and DaVinci Resolve Studio 21.2. Standalone mode requires local external scripting in Resolve Studio.

- **1.1.0 through 1.1.2.** Use **Settings → Check for updates**. Downloads were verified using each version’s updater.
- **1.0.0 or 1.0.1.** Download and run the Windows installer. Isolated upgrades from all five earlier public versions preserved settings and a working index.

# MultiDiskSearch 1.1.2

### See what’s ready to relink

- **All sources found** now appears when every missing clip has at least one candidate. The results count shows clips ready to relink, clips that need review, and clips still missing.
- If a clip is still missing and search coverage is limited, open **Coverage details** to see which locations were unavailable or checked through the index. After an index search, **Search drives directly** checks the files currently on disk.
- Clips with a single match are ready to relink automatically, including matches from the file index.

### Review duplicate sources

- The source picker shows a thumbnail or file-type icon for each candidate and highlights the folders that distinguish the paths.
- Manual review is the default. To pick automatically when one candidate preserves more of the original folder path than the others, choose **Settings > Multiple matches > Pick closest path**. Ties still need review, and **Change source** lets you override an automatic pick.
- The results and locations panels keep their scroll position as progress and thumbnails update.

### Update

Use **Settings > Check for updates** or run the Windows installer from this release. Approve the Windows prompt, then reopen MultiDiskSearch from **Workspace > Workflow Integrations** in Resolve.

# MultiDiskSearch 1.1.1

- Labeled the duplicate-source action **Choose source** and clarified how relinking shared Media Pool sources affects other timelines.

# MultiDiskSearch 1.1.0

- Search independent drives in parallel with automatic worker scheduling and per-location progress.
- Build a persistent file index in a local folder of your choice. Settings shows its disk usage and offers refresh and rebuild controls.
- Keep the index current while MultiDiskSearch is open. Index-first mode scans disks for filenames with no usable indexed match.
- Scope searches to the current timeline or the entire project.
- Check for and install future stable releases in place through Settings, with Windows administrator approval.
- Use the combined search toolbar and themed Settings panel.

Cached matches require source review. Timeline scope covers direct audio and video sources. Relinking a shared Media Pool item updates every timeline that uses it.

# MultiDiskSearch 1.0.1

- Standardized the app name as **MultiDiskSearch** throughout the interface, wordmark, Windows installer, shortcuts and documentation.
- Updated interface screenshots to match the current branding.

# MultiDiskSearch 1.0.0

Initial release for 64-bit Windows and DaVinci Resolve Studio 21.2.

- Saved disks and folders with readable location names.
- Recursive search for missing project media, including nested media-pool bins.
- Duplicate-source selection and explicit review when search coverage is incomplete.
- Native Resolve relinking with target verification and retry support.
- Local thumbnails, clip/path filters, status filters and progress indicators.
- Rounded MDS identity with a gradient-shadow S and matching blue interface.
- Windows setup wizard with bundled runtime, Resolve registration and uninstaller.

See USER_GUIDE.txt for operation and QA_REPORT.md for validation coverage.
