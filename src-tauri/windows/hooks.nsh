; The user can cancel the running-app prompt before removal starts.
!macro NSIS_HOOK_POSTUNINSTALL
  ${If} $UpdateMode != 1
    ReadRegStr $0 HKCU "Software\Microsoft\Windows\CurrentVersion\Run" "AILightRust"
    ${If} $0 == '"$INSTDIR\${MAINBINARYNAME}.exe" --background'
      DeleteRegValue HKCU "Software\Microsoft\Windows\CurrentVersion\Run" "AILightRust"
    ${EndIf}
  ${EndIf}
!macroend
