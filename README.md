# Mac Switch

![Mac Switch overview](docs/images/dashboard.png)

## [Download Latest Release](https://github.com/%69%54%76%58/mac-switch/releases/latest)

Download the current notarized Mac Switch build from GitHub Releases.

Mac Switch is a native macOS menu bar utility for the small system controls you reach for every day. Keep the app tucked away in the menu bar, open one compact panel, and toggle common Mac actions without digging through System Settings.

## Highlights

- Fast access to essential Mac toggles from one menu bar panel.
- Real system actions, not placeholder UI.
- Customizable dashboard visibility and drag-to-reorder menu items.
- Lightweight native SwiftUI/AppKit app built for macOS 14 and later.
- Open source under the MIT License, with permission to use, modify, and redistribute.

## Controls

Mac Switch currently includes:

| Everyday toggles | System utilities |
| --- | --- |
| Keep Awake | Screen Saver |
| Stage Manager | Display Sleep |
| Hide Widgets | Screen Resolution |
| Mute Microphone | Screen Cleaning |
| Hide Desktop Icons | Lock Keyboard |
| Dark Mode | Lock Screen |
| Bluetooth Audio | Xcode Cache Clean |
| Handoff | Empty Trash |
| Hide Dock | Eject Disk |
| Night Shift | Empty Pasteboard |
| True Tone, when available | Hide Windows |
| Play Music | |
| Show Hidden Files | |
| Low Power Mode | |
| Energy Mode | |
| Charge Limit, on Apple silicon notebooks with macOS 27 | |

Software Update checks are included for official builds distributed through the app's update feed. An automatic check that fails, for example because the Mac was asleep, runs again once the display is on. When a new version is available, the menu shows it with an **Update** button.

## Customize

![Mac Switch customize preferences](docs/images/preferences.png)

Choose which switches appear in the menu, hide what you do not use, and drag visible menu items directly in the dashboard to match your workflow. Preferences include General, Customize, and About panels, with per-switch options where a control needs extra setup.

Keep Awake has a timer button directly in its dashboard row. Click it, or right-click the row, to select a duration and toggle **Keep awake when the lid is closed**. The selected duration is marked, and the same settings stay synchronized with Customize. Changing the lid option during a running session preserves its deadline; changing the duration restarts the timer with that duration. Lid-closed operation uses a bundled signed helper. The first time you turn on **Keep awake when the lid is closed** (or choose **Authorize Keep Awake** in Customize > Keep Awake), macOS asks for your administrator password once; there is nothing to approve in System Settings, and later changes and Mac Switch updates do not ask again. The helper restores the original sleep policy when the session ends, the app disconnects, or a timed session expires. It accepts only the signed Mac Switch app and exposes only the lid-closed sleep setting, the charge limit, and its own update.

**About the helper.** It is installed as a launchd daemon at `/Library/PrivilegedHelperTools/com.maxyu.macswitch.helper`. It is copied there before its signature is checked, so what is checked is what runs. When Mac Switch updates, the installed helper replaces itself with the new build only if that build carries Mac Switch's signature and a newer signing timestamp, so no password is needed and an older app cannot put an older helper back. If that update fails, Mac Switch says so and offers **Update Helper**, which installs it with the password instead. **Remove Helper** in Customize > Keep Awake or Customize > Charge Limit takes it off the Mac; removing a system component asks for the administrator password again. Deleting Mac Switch leaves the idle helper behind, so remove it first, or by hand: `sudo launchctl bootout system/com.maxyu.macswitch.helper`, then delete `/Library/LaunchDaemons/com.maxyu.macswitch.helper.plist` and the executable above.

Night Shift follows the macOS model: like Control Center, the dashboard switch makes a temporary change that lasts until the next scheduled time, and the row shows when that is, such as **On until 07:00** or **Off until sunset**. Open the clock button beside Night Shift in the menu bar (or right-click the row) to choose **Off**, **Sunset to Sunrise**, **Custom**, or **Always On**. Custom start/end times are available in the same quick panel, without opening Customize. **Always On** keeps Night Shift on around the clock, and with it the switch stays as you set it: turning it off turns the macOS schedule off, so nothing turns Night Shift back on, and turning it on brings Always On back. macOS has no permanent setting, so Always On is a schedule from 05:00 to 04:59; around that minute macOS briefly turns Night Shift off and on again. Modes hold Night Shift through scheduled times and restore the exact schedule they replaced. The panel also shows what last changed Night Shift, such as the macOS schedule or Control Center.

Charge Limit controls the charge limit that macOS itself enforces, the one under System Settings > Battery > Charging. System Settings offers 80% to 100%; Mac Switch can set any level from 50% to 99%. Open the level button beside Charge Limit in the menu bar (or right-click the row) to step the level by 1% or pick 50%, 60%, 70%, 80% or 90%; choosing a level applies it. Turning the switch off removes the limit and the Mac charges to 100%. The switch always shows the system's setting: a limit changed in System Settings appears here, and Mac Switch does not write its own value back.

Changing the limit uses the same bundled signed helper as Keep Awake. The first time you turn the switch on or pick a level, macOS asks for your administrator password once, and the level you chose is applied right after. If you already authorized Keep Awake there is nothing to do. Later changes and Mac Switch updates do not ask again. The helper only passes the level to macOS: it does not write to the SMC, cut adapter power, or restart system services.

What to expect with a limit in place:

- When the battery is above the limit, the Mac runs on battery while plugged in until it reaches the limit. The row shows **Draining to 60%**, then **Holding at 60%**.
- macOS applies a new level on its own schedule: usually within seconds, but while charging it can take a couple of minutes. The row shows **Waiting for macOS to apply 60%** until macOS confirms it. If macOS has still not applied it after ten minutes awake on wall power, the row says **macOS is not applying this limit**: the limit is switched on but not in force, which is what a macOS update that stopped honoring it would look like. Turn the switch off and on again, or set the limit in System Settings.
- macOS occasionally charges to full to calibrate the battery gauge, whatever the limit, Apple's own 80% included. Reports put this anywhere from every few days to every few weeks. Nothing can prevent it; the row shows **macOS is charging to full** while it happens, and the Mac then drains back to the limit, which uses that share of a charge cycle each time.
- Optimized Battery Charging can stay on. With a limit above 80% it may pause at 80% for a while first.
- System Settings may show 0% while the limit is below 80%. Moving its slider sets a limit of 80% or more again.
- The limit is a macOS setting and stays after Mac Switch quits or is removed. Turn the switch off before removing Mac Switch. Hiding the row also turns the limit off, unless Mac Switch was never authorized to change it. You can always change or remove the limit in System Settings > Battery > Charging.
- Levels below 80% rely on macOS behavior that Apple does not document, checked on macOS 27. The switch is offered only on Apple silicon notebooks running macOS 27.
- After choosing a level, Mac Switch checks that macOS took it. If a macOS update stops accepting a level, Mac Switch reports **macOS did not accept this charge limit** and puts your earlier setting back, rather than leaving a different limit on without telling you.
- On a later major macOS version, Mac Switch does not set limits until that version has been checked. If you chose a level before upgrading, the row stays so you can turn that limit off, and shows **Not checked on this macOS**.
- If macOS reports the limit off but still enforces one, the row shows it as on with **Still enforced by macOS**; turn it off again to remove it.

Screen Cleaning turns every display black and blocks the keyboard so you can wipe the screen and the keys. There is nothing on screen to click: the way out, **hold Esc for 3 seconds**, is shown under the switch and for a moment as the screen goes black. You can also swipe to another desktop with the trackpad, lock the screen, or close the lid, and it ends by itself after 3 minutes. The pointer, trackpad gestures and touches are not blocked. Lock Keyboard blocks only the keys: turn the switch off, hold Esc for 3 seconds, or lock the screen to unlock it, and it unlocks by itself after 30 minutes. Both end when the Mac sleeps, switches user, or changes displays. If Mac Switch stops responding, the keyboard is released within a few seconds, and if the black screen is still up 10 seconds later, Mac Switch quits so the screen comes back.

Modes save the original microphone UID, per-channel mute/volume state, and display UUID/resolution before making changes. Switching your default input or selected display does not redirect restoration. If the original device is disconnected, the Mode retains its recovery record until you reconnect it and retry. Interrupted activation or restoration is recovered on the next launch, and completed restoration steps are not repeated. Older sessions that lack device identity ask for manual device recovery in Mode settings.

If the Keep Awake helper disconnects, the menu immediately stops claiming lid-closed protection and reconnects using the session’s original deadline. Night Shift schedule changes retain their recovery data until all writes or rollback succeed; retry the last change if recovery is still pending. A temporary DND observation failure does not disable an otherwise verified setup. Unrelated switches remain responsive while another action waits for power-mode authorization.

## Permissions

Mac Switch only asks for macOS permissions needed by the features you use:

- Apple Events: Dark Mode, Play Music, Empty Trash, and fallback Lock Screen actions.
- Accessibility/Input Monitoring: Lock Keyboard and Screen Cleaning event suppression.
- Bluetooth: paired audio device listing and connection.
- Location: sunrise/sunset Dark Mode scheduling.

## Official Releases

Official downloads are published through the repository's GitHub Releases and the in-app update feed. Downstream builds use their own signing identities and update feeds. Maintainer signing credentials and private keys are not included in the source tree.

## Diagnostic privacy and cache cleanup

Copied support diagnostics include switch state and whether a subtitle, warning,
or error is present, but omit their free-form contents. This keeps device names,
media metadata, disk names, and subprocess error details out of the shared summary.
Home-directory usernames in the remaining technical paths are redacted; the
summary is not intended to be a fully anonymous report.

Xcode Cache Clean requires real directories below your home directory through
`Library/Developer/Xcode/DerivedData`. It refuses symlinked cache paths, unlinks
symlinks inside the cache without following them, and does not cross filesystem
boundaries. Cleanup stays anchored to the directory opened at the start. If you
deliberately relocated DerivedData using a symlink, manage that cache directly.

## License

Mac Switch is open source under the MIT License. Commercial use, modification, redistribution, and distribution of forked versions are permitted, provided the copyright and permission notices are retained. Third-party dependencies retain their own licenses.

See [LICENSE](LICENSE).

## Trademark Notice

Apple, Mac, macOS, Stage Manager, Night Shift, and True Tone are trademarks of Apple Inc., registered in the U.S. and other countries and regions. Mac Switch is not affiliated with or endorsed by Apple Inc.

### Local CI runner

PR builds and release builds run on the dedicated `mac-switch-local` runner.
Handoff compatibility checks exercise the installed macOS/Swift toolchain; they
no longer use the hosted macOS 14/15 matrix. The runner starts at user login.

Keep `NOTARY_PROFILE`, `NOTARY_KEYCHAIN`, `KEYCHAIN_DB`,
`KEYCHAIN_PASSWORD_FILE`, and `SPARKLE_BIN_DIR` in its private environment.
The password file unlocks the dedicated signing Keychain before preflight checks.
Sparkle retains the existing `com.maxyu.macswitch.sparkle` signing account.
A manual Release run with `validate_only` verifies the complete build and signed
update feed without publishing. Supply a tag for a normal manual release.
