# macOS verification checklist

1. Run `swift test` and `./build-app.sh` on macOS. Confirm the bundle launches and the menu bar item appears. If a build fails, capture the complete output.
2. Scan a small test directory with a large file and a nested folder. Test treemap, selection, navigation, cancellation and history. Scan twice to see comparisons.
3. Open Developer Cleanup Center → Scan Developer Caches. Verify displayed Xcode/Gradle/Flutter paths, especially the current physical iPhone DeviceSupport version. Nothing is preselected. Review one expendable cache in Trash mode; Cancel first, then confirm if desired. Check Finder Trash. Never test permanent deletion on valuable files.
4. Refresh Simulators and confirm the retained iPhone 17 Pro Max and iOS 26.2 appear if still installed. Do not erase/delete a needed device. Runtime removal is in Xcode Components.
5. Refresh Android SDK packages; verify current NDK 27.1/28.2 if installed. Do not uninstall required versions; test install/uninstall only on an expendable package after accepting licenses.
6. Start Docker if present; inspect usage and verify the local socket. Test pruning only if you intend to discard unused caches. Volumes should not be affected.
7. Create a temporary folder containing two copies of a 12 MiB test file and one different same-size file. Run duplicate detection and verify only identical files group. Try cancel, then Trash a test copy. Verify a retained copy remains.
8. Place a disposable ZIP in the test folder, set its modification date more than 90 days ago, and confirm it appears in Old archives. Review and cancel or move it to Trash.
9. Refresh APFS snapshot output; it should only list snapshots and errors. Verify menu bar shows disk space and can reopen the main window.
10. Grant Full Disk Access only if needed, and restart SpaceScope. Review skipped paths; do not disable SIP.

## 2.0.3 branding smoke test (macOS)
- Quit the old app and run build-app.sh. Check the icon in Finder, Dock and Cmd-Tab.
- Open SpaceScope → About SpaceScope, then the sidebar and menu bar About actions. Confirm a single About window, version 2.0.3 (23), Syed Ather, both clickable links and SmartHub copyright.
- Confirm the existing scan and cleanup screens still open.

## 2.1.0 verification

11 Linux Swift core tests passed (7 existing + 4 new: numeric versions, repository validation, CSV escaping, cleanup accounting). macOS sources syntax parsed with `swiftc -frontend -parse -target x86_64-apple-macosx14.0 Sources/SpaceScope/*.swift`. Bash scripts syntax checked. Native macOS UI type checking, notifications, DMG creation, signing/notarization, universal binary and PDF rendering still require macOS; no native installer is included in the source ZIP.

On Mac: `swift test`, `./build-app.sh`, then test Settings toggles, menu bar visibility, alert permission and threshold, a read-only small scan, CSV/PDF export with long paths, and a disposable test cleanup target in Trash mode. Verify cleanup history survives restart; verify failed/skipped items don't inflate totals. Test manual update check with a public repository that has a stable numeric release, including missing repository and invalid tag cases. Run `./build-dmg.sh --universal` and verify `lipo -archs dist/SpaceScope.app/Contents/MacOS/SpaceScope`, mount the DMG, install and launch. For a public build also verify notarization and Gatekeeper on a clean Mac. Never test permanent cleanup on valuable data.
