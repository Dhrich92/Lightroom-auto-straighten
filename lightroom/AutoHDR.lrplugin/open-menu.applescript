tell application id "com.adobe.LightroomClassicCC7" to activate
delay 0.5
tell application "System Events" to tell (first process whose bundle identifier is "com.adobe.LightroomClassicCC7")
  set m to menu 1 of menu item "Plug-in Extras" of menu 1 of menu bar item "Library" of menu bar 1
  set names to name of every menu item of m
  repeat with n in names
    if n is not missing value and (n as text) starts with "Auto HDR Merge" then
      click menu item (n as text) of m
      return "OK"
    end if
  end repeat
  set AppleScript's text item delimiters to " | "
  return "NOTFOUND: " & (names as text)
end tell
