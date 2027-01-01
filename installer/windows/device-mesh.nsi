; DeviceMesh Windows 安装器（NSIS 3）。
;
; 由 `release.yml` 在 windows-latest 上调用：
;   makensis /DVERSION=0.4.0 /DSRC=apps\desktop\build\windows\x64\runner\Release \
;            /DOUTFILE=device-mesh-windows-0.4.0-setup.exe installer\windows\device-mesh.nsi
;
; 设计取舍：
; - 装到 $LOCALAPPDATA\Programs\DeviceMesh，`RequestExecutionLevel user` 不弹 UAC。
;   这台机器上很多是公司电脑，能不给管理员权限就不给。
; - 版本、源目录、输出名全部由命令行 define 传进来，脚本里不写死——发版只改 tag。
; - 卸载只删程序目录与快捷方式，`%LOCALAPPDATA%\DeviceMesh`（配对记录、设置、
;   日志）保留。误删配对记录等于让用户重新配一次，不如留着让用户自己决定。

Unicode true
SetCompressor /SOLID lzma

!ifndef VERSION
  !define VERSION "0.0.0"
!endif
!ifndef SRC
  !define SRC "..\..\apps\desktop\build\windows\x64\runner\Release"
!endif
!ifndef OUTFILE
  !define OUTFILE "device-mesh-setup.exe"
!endif

Name "DeviceMesh"
OutFile "${OUTFILE}"
InstallDir "$LOCALAPPDATA\Programs\DeviceMesh"
InstallDirRegKey HKCU "Software\DeviceMesh" "InstallDir"
RequestExecutionLevel user
BrandingText "DeviceMesh ${VERSION}"

!include "MUI2.nsh"
!include "FileFunc.nsh"

!define MUI_ABORTWARNING
!define MUI_ICON "${NSISDIR}\Contrib\Graphics\Icons\modern-install.ico"
!define MUI_UNICON "${NSISDIR}\Contrib\Graphics\Icons\modern-uninstall.ico"

!insertmacro MUI_PAGE_WELCOME
!insertmacro MUI_PAGE_DIRECTORY
!insertmacro MUI_PAGE_INSTFILES
!define MUI_FINISHPAGE_RUN "$INSTDIR\device_mesh.exe"
!define MUI_FINISHPAGE_RUN_TEXT "立即启动 DeviceMesh"
!define MUI_FINISHPAGE_SHOWREADME ""
!define MUI_FINISHPAGE_SHOWREADME_TEXT "创建桌面快捷方式"
!define MUI_FINISHPAGE_SHOWREADME_FUNCTION CreateDesktopShortcut
!insertmacro MUI_PAGE_FINISH

!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES

!insertmacro MUI_LANGUAGE "SimpChinese"
!insertmacro MUI_LANGUAGE "English"

Section "DeviceMesh（必需）" SecMain
  SectionIn RO
  SetOutPath "$INSTDIR"
  ; Flutter Windows 产物：exe + data/ + 各插件 DLL，整目录照搬。
  File /r "${SRC}\*.*"

  WriteUninstaller "$INSTDIR\uninstall.exe"

  CreateDirectory "$SMPROGRAMS\DeviceMesh"
  CreateShortcut "$SMPROGRAMS\DeviceMesh\DeviceMesh.lnk" "$INSTDIR\device_mesh.exe"
  CreateShortcut "$SMPROGRAMS\DeviceMesh\卸载 DeviceMesh.lnk" "$INSTDIR\uninstall.exe"

  ; 控制面板「应用和功能」里能看到、能卸。
  WriteRegStr HKCU "Software\DeviceMesh" "InstallDir" "$INSTDIR"
  WriteRegStr HKCU "Software\DeviceMesh" "Version" "${VERSION}"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\DeviceMesh" \
      "DisplayName" "DeviceMesh"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\DeviceMesh" \
      "DisplayVersion" "${VERSION}"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\DeviceMesh" \
      "Publisher" "DeviceMesh"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\DeviceMesh" \
      "DisplayIcon" "$INSTDIR\device_mesh.exe"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\DeviceMesh" \
      "UninstallString" "$\"$INSTDIR\uninstall.exe$\""
  WriteRegDWORD HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\DeviceMesh" \
      "NoModify" 1
  WriteRegDWORD HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\DeviceMesh" \
      "NoRepair" 1

  ${GetSize} "$INSTDIR" "/S=0K" $0 $1 $2
  IntFmt $0 "0x%08X" $0
  WriteRegDWORD HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\DeviceMesh" \
      "EstimatedSize" "$0"
SectionEnd

; 刻意不做「安装时顺手写开机自启」：自启是应用内「设置 → 开机自启」的开关在管，
; 安装器再写一遍就成了两个主子，谁关都关不干净。卸载时反而要把它摘掉（见下）。

Function CreateDesktopShortcut
  CreateShortcut "$DESKTOP\DeviceMesh.lnk" "$INSTDIR\device_mesh.exe"
FunctionEnd

Section "Uninstall"
  ; 先摘自启，再删文件——顺序反了会留下指向空路径的启动项。
  DeleteRegValue HKCU "Software\Microsoft\Windows\CurrentVersion\Run" "DeviceMesh"
  DeleteRegKey HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\DeviceMesh"
  DeleteRegKey HKCU "Software\DeviceMesh"

  Delete "$SMPROGRAMS\DeviceMesh\DeviceMesh.lnk"
  Delete "$SMPROGRAMS\DeviceMesh\卸载 DeviceMesh.lnk"
  RMDir "$SMPROGRAMS\DeviceMesh"
  Delete "$DESKTOP\DeviceMesh.lnk"

  ; 先删目录内容再删目录：Flutter 产物的 data/ 有多层。
  RMDir /r "$INSTDIR\data"
  Delete "$INSTDIR\*.dll"
  Delete "$INSTDIR\*.exe"
  Delete "$INSTDIR\*.json"
  Delete "$INSTDIR\*.txt"
  RMDir "$INSTDIR"

  ; 有意保留 $LOCALAPPDATA\DeviceMesh（设置 / 配对 / 日志）。删配对记录等于
  ; 逼用户重新配一次，这个决定留给用户：想彻底清就手动删那个目录。
SectionEnd
