# Framewell

A native macOS menu-bar app for screenshots, scrolling captures and screen recording. Annotate an image, edit a recording, or export a GIF. Captures and projects stay on your Mac. There’s no account, analytics, upload service or webcam capture.

[Download for Mac](https://github.com/perkinsjr/framewell/releases/latest/download/Framewell.zip) · [Website](https://framewell-www-james-projects.unkey.app/) · [Report an issue](https://github.com/perkinsjr/framewell/issues)

![Framewell screenshot editor with numbered steps, an arrow and a redaction on an order page](Docs/Previews/Window-Markup.png)

## Install

Framewell requires **macOS 15 or later**. The universal build supports Apple silicon and Intel Macs.

Framewell 1.4.0 is signed with Developer ID and notarized by Apple.

1. Download [Framewell.zip](https://github.com/perkinsjr/framewell/releases/latest/download/Framewell.zip). To verify the ZIP, compare the output of `shasum -a 256 ~/Downloads/Framewell.zip` with the checksum on the [release page](https://github.com/perkinsjr/framewell/releases/latest).
2. Double-click the ZIP if your browser hasn’t already expanded it. Quit any running copy of Framewell, then drag the app into Applications.
3. Open Framewell from Applications. Look for the overlapping frames in the menu bar. There is no Dock icon.
4. On the [welcome screen](Docs/Previews/Installed-Welcome.png), drag or resize the selection on the sample and choose **Copy** or **Edit**. Choose **Try sample** for the video editor. Both work before you grant screen recording access.

### Updates

Framewell looks for a new version when it opens and once a day. It downloads an update in the background and installs it when you quit or when your Mac is idle. A dot on the menu bar icon means an update is waiting. Click the icon and choose **Restart** to install it right away.

To decide each time, turn off **Settings → General → Install updates automatically**. The dot still appears, and **Update** downloads, installs and reopens Framewell in one step. Versions up to 1.4.0 don’t have the updater, so replace those by hand once.

If you’re upgrading from an earlier signature, macOS may ask you to allow screen recording again.

## Start in the menu bar

Click the overlapping frames to choose **Capture area**, **Capture window**, **Capture display** or **Record screen**. The arrow keys move through the capture commands, Return runs the selected command and Escape closes the panel. The gear opens Settings. The **•••** menu includes clipboard editing, pin controls, the sample, Welcome and Quit. Right-click or Control-click the icon for a standard Mac menu. During a recording it shows Pause, Resume or Stop as appropriate.

After a capture, choose **Edit last** to reopen it or **Preview** to restore the floating thumbnail. The menu bar panel keeps your recent images out of view.

## First capture

1. If the welcome window shows **Allow Access**, choose it. If macOS requests it, enable Framewell in **System Settings → Privacy & Security → Screen & System Audio Recording** and quit and reopen the app. Microphone access is optional and requested only when you enable it for a recording.
2. Press **⌃⌥1** and drag an area. Release to capture it. While the selection is active, Space switches between an area and a window. Escape or a right-click cancels.
3. The screenshot is already on the clipboard. Drag the preview into another app, click to annotate, or use the preview buttons to copy, save, pin or extract text. The preview closes after eight seconds by default and stays open while the pointer is over it.

Choose **Try sample** in the welcome window or **••• → Try Sample Video** in the menu bar to explore the editor before granting access. It opens a fresh local copy of a sample [editable project](Docs/Examples/Walkthrough.framewell) with two clips, three zooms, a cursor track and a title. [Watch its 8.5-second export](Docs/Examples/Walkthrough.mp4). You can also choose **Open file** or drop a local file into Capture History.

## Shortcuts

⌃ means Control, and ⌥ means Option. These shortcuts are separate from Apple's screenshot shortcuts. Change or disable any of them under **Settings → Shortcuts**.

| Shortcut | Action |
| --- | --- |
| ⌃⌥1 | Select an area |
| ⌃⌥2 | Choose a window |
| ⌃⌥3 | Capture the display under the pointer |
| ⌃⌥4 | Capture scrolling content |
| ⌃⌥5 | Set up a recording or stop the current one |
| ⌃⌥6 | Select text or a QR code and copy the result |
| ⌃⌥7 | Open capture history |
| ⌃⌥8 | Capture the last area again |
| ⌃⌥9 | Select an area or window for a delayed screenshot |

## Scrolling and pinning

Select the scrolling content without browser chrome or fixed sidebars. Slowly scroll down, or select **Right** before scrolling sideways. Watch the pixel dimensions grow. If the matcher loses its place, scroll back until it finds an overlap. Click **Finish** or press ⌃⌥4 again. Rapid scrolling, animation, repeated patterns and changes to the layout can prevent a reliable match. A capture stops growing at 100 megapixels or a length of 65,530 pixels.

Drag a pin to move it, scroll or pinch to resize, and right-click for opacity and click-through. The menu-bar command **Unlock Pinned Images** restores interaction.

## Find an earlier capture

![History in dark mode with example captures](Docs/Previews/Window-History-Dark.png)

Open **Capture History** with **⌃⌥7**. Use the sidebar to switch between screenshots, recordings and scrolling captures. In a compact window the same choices appear in a menu. Choose the grid or list at the top right. Framewell remembers the layout.

- Press **⌘F** to search by name, type, date or dimensions such as **1440x900**. Escape clears the search.
- Click a thumbnail to edit it. For Quick Look, hover and click the eye, use the **•••** menu, or press Space with the thumbnail focused. Return opens the editor.
- Quick Look, dragging from history and the copy, pin and save actions in history use the **original**, even if you added redactions. Use the editor to share a flattened, edited file.

## Annotate

- Choose a tool from the toolbar, then drag on the image. **V** selects a mark. Move it with the mouse or nudge it with the arrow keys. Shift nudges ten pixels at a time. Hold Shift while drawing to constrain the angle or proportions.
- Use **A** for arrows, **R** for rectangles, **O** for ellipses, **L** for lines, **P** for pencil, **H** for highlighter, **T** for text, **N** for steps and **S** for spotlight. Double-click text to edit it.
- **X** adds a solid redaction. **M** pixelates and **B** blurs. Use solid redaction for private information. Copy, Save As and Drag PNG flatten the visible result. **History retains the unredacted original.** After editing, copy again if you want the clipboard to contain the redacted version.
- **C** crops. Drag and press Return to apply. **G** adds an image. You can also paste an image with ⌘V or drop it onto the canvas. The **Markup** tab lists each annotation so you can select an obscured mark. Click the number above a slider to set an exact value.
- Choose **Canvas** for aspect ratio, padding, corner radius, shadow, solids and gradients. New images and movies start with no background. **Poppy** and **Iris** add photographs, and **Blueprint** and **Vermilion** add line patterns. Projects saved in 1.1 with Headlands or Afterglow keep their original artwork.
- ⌘Z undoes an edit, ⇧⌘Z redoes it, ⌘D duplicates a selection and Delete removes it. Pinch to zoom, hold Space and drag to pan, and use ⌘0 to fit.
- ⌘C copies the rendered image. ⌘S saves a PNG, JPEG or TIFF. Choose the format below the canvas. The **•••** menu rotates, flips, resizes, pins and copies text. Resize changes the exported width and preserves the aspect ratio.

## Record and edit video

![Video editor with a filmstrip, zooms and timed layers](Docs/Previews/Window-Video-Editor.png)

1. Press ⌃⌥5. Choose **Area**, **Window** or **Display**, then choose microphone, Mac audio and cursor tracking. Both audio sources start off. **Settings → Recording** controls capture resolution, frame rate and initial effects.
2. Select the target. Use the floating controls or menu bar to pause, resume or stop. Pausing stops the capture stream. Resuming starts a new section that Framewell joins to the first.
3. Hover over the timeline to read a time or drag the ruler to scrub. Click the current time to jump to a position. The time fields accept seconds and timecodes such as **1:03.25**. The magnifying glasses change the timeline scale around the playhead. Click the scale to fit the full timeline. Space plays or pauses, Left and Right step through frames, and Shift with an arrow moves one second. **⌘B** splits. Drag the ends of the selected clip to trim, or use **I** and **O** at the playhead. Reorder, duplicate, change speed, set fades and remove clips in the Clip inspector. **+ Media → Add Video** appends another local movie and fits it to the first video's canvas.
4. Add a zoom, then click the preview or drag in the **Zoom** map. The blue box shows the view at full magnification. Setting the focus manually turns off **Follow cursor** for that zoom. Change magnification, timing, easing, pointer following or motion blur. Smart zooms group recorded clicks. Cursor controls change visibility, style, size, smoothing, color, halo and click animation. The editable cursor track is separate from the raw recording. Imported movies with a baked-in pointer have no editable cursor data.
5. Use **Layer** for text, a still image, an outline, a spotlight, blur or a solid redaction. Drag in the preview to position a layer. Drag the corner handle to resize a selected shape or image. **Match clip** sets the layer to the source range of the clip at the playhead. Check the full covered range before sharing. The Canvas inspector controls backgrounds and crop.
6. Drag a zoom or layer on its timeline row to move it. Drag either end of the selection or use **I** and **O** to set the range. These effects follow the source footage, so duplicating a clip also duplicates its effects. When two effects overlap, use the inspector picker to select either one.
7. Set the level of each available recording track in **Audio**. Use **+ Media → Add Audio** to place a local audio file at the playhead. Drag its waveform or use **At Playhead** to move it. Select it to trim, split with **⌘B**, duplicate, apply fades or adjust the volume. Added audio stays at its timeline position when video cuts change. Export trims sound at the end of the video.
8. Use the camera button to open an edited frame as an image. **⌘E** or **⌘S** opens export. Choose MP4 with audio or a silent looping GIF, a maximum edge and a frame rate. A canceled export leaves a previous destination intact.

![Cursor choices and the timeline at 2×](Docs/Previews/Window-Timeline-Detail.png)

[View the audio editor](Docs/Previews/Audio.png) · [MP4 export](Docs/Previews/Export.png) · [GIF export](Docs/Previews/Export-GIF.png)

## Keep an editable project

Choose **Save project** or press **⇧⌘S** in either editor. Save the resulting **.framewell** file outside history to keep the original, your edits, and any referenced media together. Reopening a project makes a new working copy in history. Use Save project again to keep later changes. Files saved separately survive history cleanup.

**Editable projects contain the unredacted originals**, including any footage you cut from the timeline. For sharing, use Copy or Save As for images, or Export for video. Check that private information is covered for the entire relevant time range.

## Local files and retention

- Originals, imported copies, thumbnails, cursor tracks and edits are stored inside **~/Library/Application Support/Framewell/Library**. The default history is seven days. Cleanup runs at launch, on wake and periodically while the app is running. An open editor keeps its original available until the editor closes.
- History shows originals. Click a tile to reopen the editable project. Dragging an original from history does not include your changes. Use the editor's Copy, Save As or Export for the finished result. Save anything you want to keep beyond the history period.
- The recorder uses **~/Library/Application Support/Framewell/Recordings** while writing. On launch, Framewell checks for finished files that were interrupted before reaching history. An incomplete MP4 may not be playable.
- Text and QR recognition run on this Mac. The text-only shortcut copies the result without adding a screenshot to history. macOS Universal Clipboard and folders you choose may have their own sync settings.
- **Launch at login** and automatically saving a separate PNG are opt-in. Quit from the menu bar. If another app has taken a shortcut, Settings shows a conflict next to that action.

## Build and verify

Framewell uses Swift, AppKit, SwiftUI, ScreenCaptureKit, AVFoundation, Core Image, Image I/O and Vision. The Mac app has no third-party dependencies. Use a Mac with Xcode and its command line tools installed. This release was built with Xcode 27.3.

```sh
git clone https://github.com/perkinsjr/framewell.git
cd framewell
swift test
swift test -c release -Xswiftc -DFRAMEWELL_TEST_MEDIA
Tools/build.sh
open dist/Framewell.app
```

Quit any running copy first. To install a locally built version in Applications, run `Tools/install.sh`. The local build script selects an available Apple Development identity and falls back to ad hoc signing. Use `SIGN_IDENTITY=-` for an explicitly ad hoc build. A change in signature or install location can cause macOS to request capture permission again.

### Publish a signed release

With your Apple Developer account signed in to Xcode, run `Tools/release.sh submit`. The script builds both architectures and submits an archive for Developer ID signing and notarization. If you belong to more than one team, set `SIGN_IDENTITY` to the Apple Development identity for the intended team.

After Apple accepts the build, run `Tools/release.sh finish <archive>` with the archive path printed in the first step. It verifies both signatures, checks the stapled ticket and runs Gatekeeper against the unpacked app. The public artifacts are `dist/public/Framewell.zip` and `dist/public/Framewell.zip.sha256`. See [the website guide](Site/README.md) for updating the download.

Publishing the GitHub release also sends it to everyone with automatic updates. The app reads the latest release, so the tag must be `v` followed by `CFBundleShortVersionString`, and the ZIP must be named `Framewell.zip`. It only installs a build signed by the same Developer ID team. Drafts and prereleases are ignored.

To make a disk image with a local Developer ID Application certificate, set `SIGN_IDENTITY` and `NOTARY_PROFILE` and run `Tools/package.sh`. Without these values the disk image is for local testing only.

The [app icon](Tools/Icon.swift), [frame outlines](Sources/Framewell/Support/Identity.swift) and [canvas patterns](Sources/Framewell/Support/Style.swift) are drawn locally. The bundle includes an editable sample project, a sample screenshot and the original backgrounds for older projects.

## Privacy and support

Framewell never sends your captures to a server. The update check asks GitHub for the latest version and doesn’t include captures or personal details. If you [open an issue](https://github.com/perkinsjr/framewell/issues/new), include your macOS version, Framewell version and steps to reproduce the problem. Remove private information from any attached screenshot or recording before sharing it.
