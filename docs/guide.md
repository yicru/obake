# Using obake

[Install obake](../README.md#install) on an Apple silicon Mac running macOS 26. Look for the ghost in the menu bar. obake has no Dock icon.

## Put the divider in place

Hold ⌘ while dragging each movable menu bar icon into position. From left to right, arrange the icons you want to hide, the vertical divider, the icons you want to keep, and the ghost. Some system icons stay in fixed positions.

| Ghost | What a click does |
| --- | --- |
| Solid | Widens the divider to push the icons on its left out of view |
| Outline | Returns the divider to its usual width |

First launch opens **Arrange & Recovery** in Settings. Click **Try Hiding Now** to test the divider. Choose **Show All Icons** to restore the divider or press Escape to restore it and close Settings. Leaving this pane or switching apps also ends the trial.

In the default layout, icons stay hidden until you bring them back or the divider resets. Opening Settings, opening a help screen, or changing the display configuration resets the divider. The default layout starts with the divider at its usual width.

## Choose an expansion layout

Right-click the ghost and open **Settings… → Expansion**. Changes take effect immediately. Use the play button in the toolbar to try the selected style.

| Layout | Click the ghost or press the registered shortcut |
| --- | --- |
| Menu Bar (default) | Hide or restore icons in place. No extra permissions are needed. |
| Floating Bar | Toggle a row of icons below the menu bar. Hover to read an app name. |
| Vertical List | Toggle a list of icons and names. Press ↑ or ↓ to select, then Return to open. Enable the optional filter in Settings and type part of an app name to narrow the list. |

The panel layouts fold the divider when selected and on subsequent normal launches. Both close on selection or focus loss by default. Turn this off to leave the panel open. Press Esc to dismiss it. Right-click the ghost and choose **Show All** to return to the usual divider width. The next panel toggle folds the divider again.

For either panel, go to **Permissions**, choose **Open System Settings…** and grant obake **Accessibility** to list and open other apps’ items. Reopen the panel to see the list. You can always use **Show All** without granting access. With optional Screen Recording access, obake captures menu icons before folding, including at startup, and tries to refresh them when you open a panel. If you grant access while the icons are hidden, choose **Show All** and open the panel again. If macOS asks you to quit and reopen obake, do so. If no thumbnail is available, obake shows the app icon. Items whose app can’t be identified have numbered labels. Some apps have several items, or use a system process to host them.

With multiple displays, move the pointer to the screen you want before using the shortcut. If the first scan finds no icons, obake checks again automatically. Choose **Retry** to scan the same display again. If the menu bar still can’t be read, or the divider has no icons to its left, choose **Show All** to check the layout. If an app doesn’t respond, choose **Show All** and click the original icon.

## Change the keyboard shortcut

Right-click the ghost and choose **Settings… → Shortcut**. Under **Keyboard Shortcut**, select a modifier combination and a letter, then click **Apply**. **Reset to Default** selects ⌃⌥⌘M in the pickers. **Apply** is available only when the selection differs from the active shortcut.

Settings warns if the selected keys match an enabled system shortcut reported by macOS. Check **System Settings → Keyboard → Keyboard Shortcuts** or use the suggested combination. Click **Use** to register a suggested shortcut immediately, or select your own combination and click **Apply**. If registration fails, the previous registration and saved choice stay unchanged. The keys follow the physical positions on a US keyboard.

To test the registered shortcut, press it with the Shortcut pane open. The icons should toggle and **Last received** should show the current time. Clicking the ghost also toggles the icons but leaves that time unchanged. The time clears when you change the registration or quit obake.

macOS can accept the same shortcut for more than one app. obake can’t see all other apps’ shortcuts or guarantee that a suggestion is free. If the time doesn’t update or the other app stops responding, choose another combination and test both apps again. If you can’t reach the ghost, reopen the same obake.app in Finder to get back to Settings.

## Open at login

Quit obake, move obake.app to Applications, then open it again from there. In **Settings… → General**, turn on **Open at Login**. If macOS requests approval, select **Open System Settings…** and allow obake under **General → Login Items & Extensions**.

Login items may be unavailable with an ad hoc signature. You can still open the app manually. To stop automatic launches, turn off **Open at Login** or choose **Remove Login Item** if approval is pending.

## Updates

In **Settings… → General**, click **Check for Updates…** next to the version. The same command is in the ghost’s menu. Automatic checks are off by default. To turn them on, enable **Automatically Check for Updates**. Sparkle checks GitHub for a new version and verifies the signed update.

## Recover missing icons

- **If the ghost is visible**, right-click it and select **Show All**. You can repeat this safely.
- **If the ghost is missing**, reopen the same copy of obake.app in Finder. This brings back the usual divider width and opens Settings. In the default layout you can also press the shortcut again to bring them back.
- **If icons still don’t fit**, switch to Finder to shorten the app menus. Try a larger display or choose **More Space** in System Settings under Displays. Once you can see the divider and ghost, ⌘-drag them farther right.

obake can only resize its own divider. You control where other apps’ icons go. For instructions inside the app, choose **Can’t See the Icon?** from the ghost’s menu.

## Coming from the Rust preview

These steps also apply to earlier Swift previews. Turn off **Open at Login** in the old copy and quit it before installing the new one. In **System Settings → General → Login Items & Extensions**, remove any leftover login entry for the old copy. Enable login again in the new app if desired.

The bundle identifier has changed. On first launch obake copies your shortcut, setup history and any saved positions for its two menu bar items. Existing settings in the new app take priority. The old preferences are left in place. If you’ve already seen the setup window, right-click the ghost and choose **How to Arrange…** to open it again. Check the position of both items and try your saved shortcut.
