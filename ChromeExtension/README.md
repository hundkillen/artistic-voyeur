# Artistic Voyeur for Chrome

Adds two items to Chrome's right-click menu:

- **Analyze in Artistic Voyeur** (on images): the app downloads the image and analyzes it with your
  current targets.
- **Send Page Images to Artistic Voyeur** (anywhere on a page): sends the addresses of the page's larger
  images to the app, which opens **Make a Style from Images** so you can pick 3–20 of them and turn their
  shared look into a Quick Mod.

## Install (once)

1. Open `chrome://extensions` in Chrome.
2. Turn on **Developer mode** (top right).
3. Click **Load unpacked** and choose this `ChromeExtension` folder.

Updating from the older version: click the ↻ reload button on the extension's card in `chrome://extensions`.

The first time, Chrome asks whether to open Artistic Voyeur: tick "Always allow" and click Open.

## Privacy

Only image addresses (and the page's address) are sent to the app on your Mac, and only when you click a
menu item. The extension reads the page only in the tab you right-clicked, at that moment (Chrome's
`activeTab` permission). The app then downloads the images itself, without your cookies, so images that
need a login won't load. If a site blocks downloads, right-click → Copy Image and use the menu bar icon →
Analyze Copied Image, or save the images and drop them into Make a Style from Images.
