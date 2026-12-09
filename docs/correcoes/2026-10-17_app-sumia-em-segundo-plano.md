# App vanished in the background (windows and alerts hidden)

17/10/2026 — fixed in version 0.1.1.

## Symptom

After the macOS password prompt (Verify, Repair, Apply changes), the Manager or Settings vanished and
the final message did not appear. After a restart it also happened **without a password**: it was enough for the app to go to the
background.

## Evidence

- App window off screen: `CGWindowListCopyWindowInfo` → `Settings of NTFS Oficial onscreen: no`.
  (System Events' `visible` is no good for measuring: on a menu bar app it is always `false`.)
- App log at the time: `AppKit:AutomaticTermination … _NSEnableAutomaticTerminationAndLog` and
  `Setting _kLSApplicationWouldBeTerminatedByTALKey=1` — macOS marked the app as "can be terminated
  automatically" and, in that state, hid the windows.
- Same test on both versions (open Settings, bring the Finder to the front, measure every 10 s):

  | Version | 10 s | 20 s | 30 s |
  |---|---|---|---|
  | 0.1.0 (before) | on screen | **off** | **off** |
  | 0.1.1 (after) | on screen | on screen | on screen |

## Cause

SwiftUI turns on macOS *automatic termination* by default. For an ordinary app that saves memory; for a
menu bar app it is wrong: the system hides (and may even quit) the app when it is not in front, taking the menu bar
icon with it.

## Fix

- `App/NTFSOficialApp.swift`: on launch, `ProcessInfo.processInfo.disableAutomaticTermination(...)` and
  `disableSuddenTermination()`.
- `scripts/montar-app.sh`: `Info.plist` with `NSSupportsAutomaticTermination` and `NSSupportsSuddenTermination` = `false`.
- A reinforcement that had already gone in earlier (`Features/Avisos/Alertas.swift`): `NSApp.unhide(nil)` before each alert.

To revert: remove those lines; the symptom comes back after ~20 s in the background.
