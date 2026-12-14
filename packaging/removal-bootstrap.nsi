; Generate a self-relocating uninstaller. Only the machine cleanup engine
; requests elevation. The WPF UI and profile cleanup run as the calling user.
Unicode true
RequestExecutionLevel user
Name "MultiDiskSearch"
OutFile "${OUTPUT}"
SilentInstall silent
SilentUnInstall silent
UninstallIcon "${PAYLOAD}\app.ico"
VIProductVersion "${APP_VERSION}.0"
VIAddVersionKey "ProductName" "MultiDiskSearch"
VIAddVersionKey "FileDescription" "MultiDiskSearch ${APP_VERSION} Uninstall"
VIAddVersionKey "FileVersion" "${APP_VERSION}"
VIAddVersionKey "LegalCopyright" "MultiDiskSearch"
!include "FileFunc.nsh"
Section
    WriteUninstaller "${PAYLOAD}\Uninstall.exe"
SectionEnd
Section "Uninstall"
    InitPluginsDir
    SetOutPath "$PLUGINSDIR"
    File "${UI}"
    ${un.GetParameters} $0
    StrCpy $1 ""
    StrCmp $0 "/S" 0 +2
        StrCpy $1 "/S"
    ExecWait '"$PLUGINSDIR\RemoveMultiDiskSearch.exe" $1' $2
    IfErrors 0 +2
        StrCpy $2 1
    SetErrorLevel $2
SectionEnd
