; Installe Bulle pour la personne connectée, sans droits d'administration.
Unicode true
!include "MUI2.nsh"
!include "FileFunc.nsh"
!include "LogicLib.nsh"
Name "Bulle"
OutFile "${SORTIE}"
InstallDir "$LOCALAPPDATA\Programs\Bulle"
RequestExecutionLevel user
SetCompressor /SOLID lzma
ShowInstDetails nevershow
VIProductVersion "${VERSION}.0"
VIAddVersionKey "ProductName" "Bulle"
VIAddVersionKey "FileDescription" "Installation de Bulle"
VIAddVersionKey "FileVersion" "${VERSION}"
!define MUI_ICON "bulle.ico"
!define MUI_UNICON "bulle.ico"
!define CLE "Software\Microsoft\Windows\CurrentVersion\Uninstall\Bulle"
!insertmacro MUI_PAGE_INSTFILES
!define MUI_FINISHPAGE_RUN "$INSTDIR\bulle.exe"
!insertmacro MUI_PAGE_FINISH
!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES
!insertmacro MUI_LANGUAGE "English"
!insertmacro MUI_LANGUAGE "French"
!insertmacro MUI_LANGUAGE "Spanish"

; La Bulle ouverte se ferme d'elle-même avant d'être remplacée.
!macro FERMER
  ${If} ${FileExists} "$INSTDIR\bulle.exe"
    nsExec::Exec '"$INSTDIR\bulle.exe" --quitter'
    Pop $3
    Sleep 1500
  ${EndIf}
!macroend

Section
  SetOutPath "$INSTDIR"
  !insertmacro FERMER
  ; Le programme peut rester pris quelques secondes : dix essais, puis abandon sans rien casser.
  SetOverwrite try
  StrCpy $0 0
  ${Do}
    ClearErrors
    File "bulle.exe"
    ${IfNot} ${Errors}
      ${ExitDo}
    ${EndIf}
    IntOp $0 $0 + 1
    ${If} $0 >= 10
      SetErrorLevel 2
      Abort
    ${EndIf}
    Sleep 1000
  ${Loop}
  SetOverwrite on
  WriteUninstaller "$INSTDIR\desinstaller.exe"
  CreateShortcut "$SMPROGRAMS\Bulle.lnk" "$INSTDIR\bulle.exe"
  WriteRegStr HKCU "${CLE}" "DisplayName" "Bulle"
  WriteRegStr HKCU "${CLE}" "DisplayVersion" "${VERSION}"
  WriteRegStr HKCU "${CLE}" "DisplayIcon" "$INSTDIR\bulle.exe"
  WriteRegStr HKCU "${CLE}" "Publisher" "Bulle"
  WriteRegStr HKCU "${CLE}" "UninstallString" '"$INSTDIR\desinstaller.exe"'
  WriteRegStr HKCU "${CLE}" "QuietUninstallString" '"$INSTDIR\desinstaller.exe" /S'
  WriteRegDWORD HKCU "${CLE}" "NoModify" 1
  WriteRegDWORD HKCU "${CLE}" "NoRepair" 1
  ; Mise à jour lancée par Bulle : elle se rouvre toute seule.
  ${GetParameters} $1
  ClearErrors
  ${GetOptions} $1 "/RELANCE" $2
  ${IfNot} ${Errors}
    Exec '"$INSTDIR\bulle.exe" --apres'
  ${EndIf}
SectionEnd

; Les données (notes, tâches, fiches) restent dans %LOCALAPPDATA%\Bulle.
Section "Uninstall"
  !insertmacro FERMER
  Delete "$INSTDIR\bulle.exe"
  Delete "$INSTDIR\desinstaller.exe"
  RMDir "$INSTDIR"
  Delete "$SMPROGRAMS\Bulle.lnk"
  DeleteRegValue HKCU "Software\Microsoft\Windows\CurrentVersion\Run" "Bulle"
  DeleteRegKey HKCU "${CLE}"
SectionEnd
