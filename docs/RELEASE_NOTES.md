# MultiDiskSearch 2.0.0

- **Relink multiple projects.** Standalone mode searches saved locations for missing media across a queue of projects, then lets you review matches before applying and saving them.
- **Batch relinks by destination folder.** Clips going to the same folder are passed to Resolve together. MultiDiskSearch still verifies each clip’s new path.
- **Find and review footage with an agent, if you opt in.** Install and enable the local MCP server to let an agent inspect missing media, search saved locations, and compare duplicates. Agents start read-only. Relinking requires explicit permission, selected source paths, and a current search plan. The Resolve integration and standalone relinking work with MCP left out of Setup.
- **Review updates before installing.** The Software update panel shows available versions, release notes, and download progress. Setup includes maintenance and uninstall, preserves user data by default, and shows diagnostics when installation is blocked.

Requires 64-bit Windows 10 or 11 and DaVinci Resolve Studio 21.2. Enable local external scripting for Standalone mode. On 1.1.0 through 1.1.2, use **Settings → Check for updates**. On 1.0.0 or 1.0.1, run the Windows installer directly.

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
