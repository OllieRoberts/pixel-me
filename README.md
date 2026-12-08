# Pixel Me

Pixel Me is a native macOS menu bar ruler. Measure areas and gaps across your apps, check alignment, and pin the results. It works without Screen Recording access.

## Use Pixel Me

Open the app and click the ruler icon in the menu bar. Choose a tool there or press **Control–Shift–M** to start or finish a measurement session. The menu also works if another app already uses the shortcut.

| Tool | How to use it |
| --- | --- |
| **Area** (`1`) | Drag from one corner to the opposite corner to measure width and height. |
| **Distance** (`2`) | Drag between two edges to measure a horizontal or vertical gap. The ruler follows the main direction of your drag. |
| **Crosshair** (`3`) | Move the pointer to check alignment and see coordinates from the top-left of the current display. Click to pin the guides. |

Release a drag to pin the measurement. Click **Done** or press **Esc** to return to your work. If a drag is in progress, the first **Esc** cancels it. The pins stay visible and clicks go through them to the app below. Use **Clear Pins** in the ruler menu to remove them.

While measuring, press **H** to hide or show the tool controls. **⌘Z** undoes a pin, **⇧⌘Z** redoes it, and **⌘C** copies the most recent pin as plain text. You can also copy from the menu after you finish measuring.

Use **px** or **pt** in the overlay to switch units. Points are the units macOS uses to lay out its interface. Pixels are the display's backing pixels, which can differ from the panel's physical pixels in scaled display modes. Each drag is measured on the display where it starts. Changing the display configuration clears the pins.

## Privacy

Pixel Me draws its own overlay and calculates measurements from pointer positions within it. The overlay and registered shortcut work with Screen Recording, Accessibility and Input Monitoring access switched off. The built app runs in the macOS App Sandbox without network access. The unit preference is saved locally. Pins are kept in memory until cleared or the app quits. When you choose to copy a measurement, the text stays on this Mac's clipboard. [Apple clipboard documentation](https://developer.apple.com/documentation/appkit/nspasteboard/contentsoptions/currenthostonly)

## Build and run

You need macOS 14 or later and Xcode with Swift 6 or later. From the repository directory, run:

```sh
app="$(./scripts/build-app.sh)" && open "$app"
```

The script builds a native app for the Mac you run it on and signs the local bundle at `.build/Pixel Me.app`. You can copy it to your Applications folder using Finder. It uses an ad-hoc signature for local use. If a later rebuild changes the signature, macOS can ask to reuse Pixel Me's existing app container, where its unit preference is stored. [Apple App Sandbox documentation](https://developer.apple.com/documentation/security/accessing-files-from-the-macos-app-sandbox)

Run `swift test` from the same directory. The overlay tests briefly use a small test window in a signed-in macOS desktop session.
