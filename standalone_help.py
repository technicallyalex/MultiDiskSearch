"""Shared copy for the installer and the workflow integration."""
SUMMARY = (
    "Standalone mode lets you relink missing footage across multiple DaVinci Resolve projects in one batch. "
    "Launch MultiDiskSearch from Windows, search your saved drives and indexes once, and review all matches together."
)
DETAILS = [
    {"title": "Choose projects from Windows",
     "body": "Open MultiDiskSearch from the Start menu. Select “Choose projects” and then “Connect to Resolve”. "
             "Queue single-user projects from one folder in the current project library."},
    {"title": "How Resolve runs",
     "body": "Save and close your active project first. The queue opens and closes one project at a time, so Resolve must be free to switch projects. "
             "Enable local scripting and leave Resolve idle while the queue runs."},
    {"title": "Review before saving",
     "body": "Scanning leaves projects unchanged. Review duplicate matches, then choose “Relink and save” to update each "
             "affected project in place. “Back up first” creates a .drp copy before each update. Stopping finishes the "
             "current project and keeps earlier changes."},
    {"title": "Change this later",
     "body": "The Resolve workflow integration stays available either way. Open its Settings and select Standalone "
             "to change Windows launch access for your account."},
]
