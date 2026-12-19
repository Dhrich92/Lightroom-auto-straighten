-- check: returns "open" if the HDR Merge Preview window is showing, else "none"
-- press: presses its Merge button (falls back to Return), returns "pressed" or "none"
on run argv
  set mode to "check"
  if (count of argv) > 0 then set mode to item 1 of argv
  tell application "System Events" to tell (first process whose bundle identifier is "com.adobe.LightroomClassicCC7")
    repeat with w in windows
      if (name of w as text) contains "Merge Preview" then
        if mode is "check" then return "open"
        try
          set bs to (buttons of entire contents of w whose name is "Merge")
          if (count of bs) > 0 then
            set b to item 1 of bs
            if not (enabled of b) then return "waiting"
            perform action "AXPress" of b
            return "pressed"
          end if
        end try
        set frontmost to true
        keystroke return
        return "pressed"
      end if
    end repeat
    return "none"
  end tell
end run
