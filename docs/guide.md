# Using obake

[Build and launch the preview](../README.md#try-the-preview) on an Apple silicon Mac running macOS 26. Look for the ghost in the menu bar. obake has no Dock icon.

## Put the divider in place

Hold ⌘ while dragging each movable menu bar icon into position. From left to right, arrange the icons you want to hide, the vertical divider, the icons you want to keep, and the ghost. Some system icons stay in fixed positions.

| Ghost | What a click does |
| --- | --- |
| Solid | Widens the divider to push the icons on its left out of view |
| Outline | Returns the divider to its usual width |

During the trial, press Escape to show all icons and close the guide. Switching to another app restores the divider and leaves the guide open.

Outside the guided trial, icons stay hidden until you bring them back or the divider resets. Opening Settings, opening a help screen, or changing the display configuration resets the divider. obake always starts with the divider at its usual width.

## Change the keyboard shortcut

Right-click the ghost and choose **Settings…**. Under **Keyboard Shortcut**, select a modifier combination and a letter, then click **Apply**. **Reset to Default** selects ⌃⌥⌘M in the pickers. **Apply** is available only when the selection differs from the active shortcut.

If registration fails, the previous shortcut stays active. A successful registration can still prevent another app from receiving the same shortcut. macOS may give no warning. Test both apps and choose a different combination if either stops responding. The keys follow the physical positions on a US keyboard.

## Open at login

Quit obake, move obake.app to Applications, then open it again from there. In **Settings…**, turn on **Open at Login**. If macOS requests approval, select **Open System Settings…** and allow obake under **General → Login Items & Extensions**.

Login items may be unavailable with an ad hoc signature. You can still open the app manually. To stop automatic launches, turn off **Open at Login** or choose **Remove Login Item** if approval is pending.

## Recover missing icons

- **If the ghost is visible**, right-click it and select **Show All**. You can repeat this safely.
- **If the ghost is missing**, reopen the same copy of obake.app in Finder. This brings back the usual divider width and opens Settings. If you just hid your icons, press your shortcut again to bring them back.
- **If icons still don’t fit**, switch to Finder to shorten the app menus. Try a larger display or choose **More Space** in System Settings under Displays. Once you can see the divider and ghost, ⌘-drag them farther right.

obake can only resize its own divider. You control where other apps’ icons go. For instructions inside the app, choose **Can’t See the Icon?** from the ghost’s menu.

## Coming from the Rust preview

Quit the old version before launching the Swift build. They share the bundle identifier, saved shortcut, setup history, and menu bar position names. If you’ve already seen the setup window, right-click the ghost and choose **How to Arrange…** to open it again. Check the position of both items and try your saved shortcut.
