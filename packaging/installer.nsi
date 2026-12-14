Unicode true
!include "LogicLib.nsh"
!include "x64.nsh"
!include "WinVer.nsh"
!include "FileFunc.nsh"

!ifndef APP_VERSION
!define APP_VERSION "2.0.0"
!endif
!ifndef PAYLOAD
!error "PAYLOAD must point to the bundled application"
!endif
!ifndef OUTPUT
!error "OUTPUT must name the setup executable"
!endif

Name "MultiDiskSearch"
OutFile "${OUTPUT}"
InstallDir "$PROGRAMFILES64\MultiDiskSearch"
!ifndef REMOVE
Var Mcp
Var ComponentId
!endif
RequestExecutionLevel admin
SetCompressor /SOLID lzma
ShowInstDetails show
ShowUninstDetails show
VIProductVersion "${APP_VERSION}.0"
VIAddVersionKey "ProductName" "MultiDiskSearch"
VIAddVersionKey "ProductVersion" "${APP_VERSION}"
VIAddVersionKey "FileVersion" "${APP_VERSION}"
!ifdef REMOVE
VIAddVersionKey "FileDescription" "MultiDiskSearch ${APP_VERSION} Uninstall"
VIAddVersionKey "OriginalFilename" "MultiDiskSearch-${APP_VERSION}-Uninstall.exe"
!else
VIAddVersionKey "FileDescription" "MultiDiskSearch ${APP_VERSION} Setup"
VIAddVersionKey "OriginalFilename" "MultiDiskSearch-${APP_VERSION}-Setup.exe"
!endif
VIAddVersionKey "LegalCopyright" "MultiDiskSearch"
Icon "${PAYLOAD}\app.ico"
SilentInstall silent
SetOverwrite on
Var Activity
!include "${LISTS}\ids.nsh"

Function .onInit
!ifdef REMOVE
    StrCpy $R6 "$INSTDIR"
!endif
    System::Call 'kernel32::CreateMutexW(p 0, i 0, w "Global\MultiDiskSearch.Setup") p.r3 ?e'
    Pop $4
    ${If} $3 P= 0
    ${OrIf} $4 == 183
        SetErrorLevel 1618
        Abort
    ${EndIf}
    ${IfNot} ${AtLeastWin10}
        SetErrorLevel 1150
        Abort
    ${EndIf}
    ${IfNot} ${RunningX64}
        SetErrorLevel 1633
        Abort
    ${EndIf}
    SetRegView 64
    SetShellVarContext all
    ReadRegStr $1 HKLM "Software\MultiDiskSearch" "InstallDir"
    ${If} $1 == ""
        ReadRegStr $1 HKLM "Software\Microsoft\Windows\CurrentVersion\Uninstall\MultiDiskSearch" "InstallLocation"
    ${EndIf}
    ${If} $1 != ""
        StrCpy $INSTDIR "$1"
    ${EndIf}
    ${GetParameters} $0
    ClearErrors
    ${GetOptions} $0 "/ACTIVITY=" $Activity
    ${If} ${Errors}
        StrCpy $Activity 0
    ${EndIf}
    ClearErrors
    ${GetOptions} $0 "/UPDATEPID=" $2
    ${IfNot} ${Errors}
        Call WaitForUpdateExit
    ${EndIf}
FunctionEnd

Function WaitForUpdateExit
    ReadRegStr $INSTDIR HKLM "Software\MultiDiskSearch" "InstallDir"
    IfFileExists "$INSTDIR\MultiDiskSearch.exe" +3
        SetErrorLevel 1007
        Abort
    ${If} $2 <= 0
        SetErrorLevel 1007
        Abort
    ${EndIf}
    System::Call 'kernel32::OpenProcess(i 0x00100000, i 0, i r2) p.r3 ?e'
    Pop $4
    ${If} $3 P<> 0
        System::Call 'kernel32::WaitForSingleObject(p r3, i 60000) i.r4'
        System::Call 'kernel32::CloseHandle(p r3)'
    ${ElseIf} $4 == 87
        ; The frontend may have exited before setup initialized.
        StrCpy $4 0
    ${EndIf}
    ${If} $4 == 0
        ; A second running frontend must not cause a partly overwritten install.
        StrCpy $5 "$INSTDIR\MultiDiskSearch.exe"
        System::Call 'kernel32::CreateFileW(w r5, i 0x40000000, i 0, p 0, i 3, i 0x80, p 0) p.r3'
        ${If} $3 P<> -1
            System::Call 'kernel32::CloseHandle(p r3)'
            Return
        ${EndIf}
    ${EndIf}
    SetErrorLevel 32
    Abort
FunctionEnd

; The unelevated setup window owns these per-run events. They only report
; milestones. Silent installs work without a listener.
!macro ReportStage stage
    ${GetFileName} "$EXEDIR" $R8
    System::Call 'kernel32::OpenEventW(i 2, i 0, w "$R8-${stage}") p.r3'
    ${If} $3 P<> 0
        System::Call 'kernel32::SetEvent(p r3)'
        System::Call 'kernel32::CloseHandle(p r3)'
    ${EndIf}
!macroend

!macro FailIfErrors id code
    ${If} ${Errors}
        !insertmacro Activity ${id} 4
        SetErrorLevel ${code}
        Abort
    ${EndIf}
!macroend

!macro Activity id operation
    ${If} $Activity != 0
        System::Call 'user32::PostMessageW(p $Activity, i 0x8521, p ${id}, p ${operation})'
    ${EndIf}
!macroend

; Test both entry points before changing registration or replacing any files.
; This also protects silent updates when a second client opens during UAC.
!macro CheckUnlocked filename id
    ${If} ${FileExists} "$INSTDIR\${filename}"
        StrCpy $5 "$INSTDIR\${filename}"
        System::Call 'kernel32::CreateFileW(w r5, i 0x40000000, i 0, p 0, i 3, i 0x80, p 0) p.r3'
        ${If} $3 P= -1
            !insertmacro Activity ${id} 4
            SetErrorLevel 32
            Abort
        ${EndIf}
        System::Call 'kernel32::CloseHandle(p r3)'
    ${EndIf}
!macroend

!ifndef REMOVE
Section "MultiDiskSearch" Main
    ClearErrors
    SetOutPath "$INSTDIR"
    ${If} ${Errors}
        SetErrorLevel 1001
        Abort
    ${EndIf}
    ; Detect the previous shortcut before replacing any application files.
    ${GetParameters} $0
    ClearErrors
    ${GetOptions} $0 "/STARTMENU=" $R9
    ${If} ${Errors}
        StrCpy $R9 1
        ${If} ${FileExists} "$INSTDIR\VERSION.txt"
        ${AndIfNot} ${FileExists} "$SMPROGRAMS\MultiDiskSearch.lnk"
        ${AndIfNot} ${FileExists} "$SMPROGRAMS\MultiDiskSearch\MultiDiskSearch.lnk"
        ${AndIfNot} ${FileExists} "$SMPROGRAMS\Multi Disk Search\Multi Disk Search.lnk"
            StrCpy $R9 0
        ${EndIf}
    ${EndIf}
    ClearErrors
    StrCpy $Mcp 0
    StrCpy $ComponentId ""
    ${If} ${FileExists} "$INSTDIR\MultiDiskSearchCLI.exe"
    ${OrIf} ${FileExists} "$INSTDIR\mcp-install.id"
        StrCpy $Mcp 1
        StrCpy $ComponentId "legacy"
        ${If} ${FileExists} "$INSTDIR\mcp-install.id"
            FileOpen $6 "$INSTDIR\mcp-install.id" r
            FileRead $6 $ComponentId
            FileClose $6
        ${EndIf}
    ${EndIf}
    !include "${LISTS}\check-remove.nsh"
    ; Silent updates preserve the installed components. New installs default to core only.
    ; Install default is independent of per-user settings and the workflow launcher.
    StrCpy $8 ""
    ${If} ${FileExists} "$INSTDIR\standalone-default.txt"
        FileOpen $6 "$INSTDIR\standalone-default.txt" r
        FileRead $6 $8
        FileClose $6
    ${EndIf}
    ${GetParameters} $0
    ClearErrors
    ${GetOptions} $0 "/STANDALONE=" $9
    ${If} ${Errors}
        StrCpy $9 $8 1
        ${If} $9 == ""
            StrCpy $9 1
            ${If} ${FileExists} "$INSTDIR\MultiDiskSearch.exe"
            ${OrIf} ${FileExists} "$INSTDIR\payload-manifest.json"
                StrCpy $9 0
            ${EndIf}
        ${EndIf}
    ${EndIf}
    StrCpy $7 $8 1
    ${If} $7 != $9
        ClearErrors
        System::Call 'kernel32::GetSystemTimeAsFileTime(*l .r7)'
        FileOpen $6 "$INSTDIR\standalone-default.txt" w
        FileWrite $6 "$9-$7"
        FileClose $6
        ${If} ${Errors}
            !insertmacro Activity ${DEFAULT_ID} 4
            SetErrorLevel 1001
            Abort
        ${EndIf}
        !insertmacro Activity ${DEFAULT_ID} 3
    ${EndIf}
    ${GetParameters} $0
    ClearErrors
    ${GetOptions} $0 "/MCP=" $1
    ${IfNot} ${Errors}
        StrCpy $Mcp $1
    ${EndIf}
    !insertmacro ReportStage 1
    ClearErrors
    !include "${LISTS}\copy.nsh"
    SetOutPath "$INSTDIR"
    ${If} ${Errors}
        SetErrorLevel 1002
        Abort
    ${EndIf}
    !insertmacro ReportStage 2
    ClearErrors
    ${If} $Mcp == "1"
        !include "${LISTS}\optional.nsh"
        SetOutPath "$INSTDIR"
        ${If} $ComponentId == ""
            System::Call 'kernel32::GetSystemTimeAsFileTime(*l .r7)'
            StrCpy $ComponentId $7
        ${EndIf}
        FileOpen $6 "$INSTDIR\mcp-install.id" w
        FileWrite $6 $ComponentId
        FileClose $6
        ${IfNot} ${Errors}
            !insertmacro Activity ${COMPONENT_ID} 3
        ${EndIf}
    ${Else}
        !include "${LISTS}\remove-optional.nsh"
        File /oname=payload-manifest.json "${PAYLOAD}\..\..\standard-manifest.json"
        ${IfNot} ${Errors}
            !insertmacro Activity ${MANIFEST_ID} 1
        ${EndIf}
    ${EndIf}
    ${If} ${Errors}
        SetErrorLevel 1003
        Abort
    ${EndIf}
    !insertmacro ReportStage 3
    DetailPrint "Registering MultiDiskSearch with Resolve Studio..."
    ClearErrors
    nsExec::Exec '"$SYSDIR\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File "$INSTDIR\Register-Plugin.ps1" -Action Install -ApplicationDirectory "$INSTDIR"'
    Pop $0
    ${If} ${Errors}
    ${OrIf} $0 != 0
        SetErrorLevel 1603
        Abort
    ${EndIf}
    !insertmacro ReportStage 4
    ClearErrors
    ${If} $R9 == 1
        CreateShortcut "$SMPROGRAMS\MultiDiskSearch.lnk" "$INSTDIR\MultiDiskSearch.exe"
    ${Else}
        Delete "$SMPROGRAMS\MultiDiskSearch.lnk"
    ${EndIf}
    ${If} ${Errors}
        SetErrorLevel 1004
        Abort
    ${EndIf}
    Delete "$SMPROGRAMS\MultiDiskSearch\MultiDiskSearch.lnk"
    Delete "$SMPROGRAMS\MultiDiskSearch\User Guide.lnk"
    Delete "$SMPROGRAMS\MultiDiskSearch\Uninstall.lnk"
    RMDir "$SMPROGRAMS\MultiDiskSearch"
    ; Remove the previous installer-created shortcuts when upgrading in place.
    Delete "$SMPROGRAMS\Multi Disk Search\Multi Disk Search.lnk"
    Delete "$SMPROGRAMS\Multi Disk Search\User Guide.lnk"
    Delete "$SMPROGRAMS\Multi Disk Search\Uninstall.lnk"
    RMDir "$SMPROGRAMS\Multi Disk Search"
    ClearErrors
    WriteRegStr HKLM "Software\MultiDiskSearch" "InstallDir" "$INSTDIR"
    WriteRegStr HKLM "Software\Microsoft\Windows\CurrentVersion\Uninstall\MultiDiskSearch" "InstallLocation" "$INSTDIR"
    WriteRegStr HKLM "Software\Microsoft\Windows\CurrentVersion\Uninstall\MultiDiskSearch" "DisplayName" "MultiDiskSearch"
    WriteRegStr HKLM "Software\Microsoft\Windows\CurrentVersion\Uninstall\MultiDiskSearch" "DisplayVersion" "${APP_VERSION}"
    WriteRegStr HKLM "Software\Microsoft\Windows\CurrentVersion\Uninstall\MultiDiskSearch" "Publisher" "technicallyalex"
    WriteRegStr HKLM "Software\Microsoft\Windows\CurrentVersion\Uninstall\MultiDiskSearch" "DisplayIcon" "$INSTDIR\MultiDiskSearch.exe"
    WriteRegStr HKLM "Software\Microsoft\Windows\CurrentVersion\Uninstall\MultiDiskSearch" "UninstallString" '"$INSTDIR\Uninstall.exe"'
    WriteRegStr HKLM "Software\Microsoft\Windows\CurrentVersion\Uninstall\MultiDiskSearch" "QuietUninstallString" '"$INSTDIR\Uninstall.exe" /S'
    WriteRegDWORD HKLM "Software\Microsoft\Windows\CurrentVersion\Uninstall\MultiDiskSearch" "NoModify" 1
    WriteRegDWORD HKLM "Software\Microsoft\Windows\CurrentVersion\Uninstall\MultiDiskSearch" "NoRepair" 1
    ${If} ${Errors}
        SetErrorLevel 1005
        Abort
    ${EndIf}
SectionEnd

!else
Section "Remove"
    ${GetParameters} $0
    ${GetOptions} $0 "/EXPECTED=" $R5
    ${If} $INSTDIR == ""
    ${OrIf} $INSTDIR != $R6
    ${OrIf} $1 == ""
    ${OrIf} $R5 == ""
    ${OrIfNot} ${FileExists} "$INSTDIR\payload-manifest.json"
    ${OrIfNot} ${FileExists} "$INSTDIR\Register-Plugin.ps1"
        SetErrorLevel 2
        Abort
    ${EndIf}
    FileOpen $6 "$INSTDIR\VERSION.txt" r
    FileRead $6 $7
    FileClose $6
    ${If} $7 != "$R5$\n"
    ${AndIf} $7 != "$R5$\r$\n"
        SetErrorLevel 1638
        Abort
    ${EndIf}
    !include "${LISTS}\check-remove.nsh"
    !insertmacro ReportStage 1
    SetRegView 64
    SetShellVarContext all
    ClearErrors
    nsExec::Exec '"$SYSDIR\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File "$INSTDIR\Register-Plugin.ps1" -Action Uninstall -ApplicationDirectory "$INSTDIR"'
    Pop $0
    ${If} ${Errors}
    ${OrIf} $0 != 0
        SetErrorLevel 1603
        Abort
    ${EndIf}
    !insertmacro ReportStage 2
    !include "${LISTS}\remove.nsh"
    !insertmacro ReportStage 3
    ClearErrors
    Delete "$SMPROGRAMS\MultiDiskSearch.lnk"
    Delete "$SMPROGRAMS\MultiDiskSearch\MultiDiskSearch.lnk"
    Delete "$SMPROGRAMS\MultiDiskSearch\User Guide.lnk"
    Delete "$SMPROGRAMS\MultiDiskSearch\Uninstall.lnk"
    ${If} ${Errors}
        SetErrorLevel 1004
        Abort
    ${EndIf}
    RMDir "$SMPROGRAMS\MultiDiskSearch"
    !insertmacro ReportStage 4
    DeleteRegKey HKLM "Software\MultiDiskSearch"
    DeleteRegKey HKLM "Software\Microsoft\Windows\CurrentVersion\Uninstall\MultiDiskSearch"
SectionEnd
!endif
