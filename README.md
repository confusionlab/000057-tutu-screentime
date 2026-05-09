# Tutu ScreenTime

Minimal macOS background utility to enforce Steam-game breaks outside of Apple's Screen Time.

## Behavior

- Tracks active play time only while a Steam game is the frontmost app.
- Turns on the macOS grayscale display filter while a Steam game is frontmost, then restores the previous display color state when focus leaves the game.
- At 18 minutes, sends `SIGSTOP` to the detected Steam game process.
- Shows black full-screen overlay with text: `look out the window`.
- No timer, progress bar, or skip controls.
- Ends break after 2 minutes, or immediately if the game quits.
- Resets play timer after each break end.

## Install

```bash
./scripts/install.sh
```

This builds and installs:

- Binary: `~/Library/Application Support/TutuScreenTime/bin/tutu-screentime`
- LaunchAgent: `~/Library/LaunchAgents/com.tutu.screentime.agent.plist`

## Uninstall

```bash
./scripts/uninstall.sh
```

## Notes

- The app targets macOS 15+.
- You may need to grant permissions in System Settings (if macOS prompts) for consistent frontmost-window detection, overlay behavior, and display color filter changes.
