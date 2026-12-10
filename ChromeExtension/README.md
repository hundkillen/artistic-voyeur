# Artistic Voyeur for Chrome

Adds these items to Chrome's right-click menu:

- **Analyze in Artistic Voyeur** (on images): the app downloads the image and analyzes it with your
  current targets.
- **Add to Style Collection** (on images): adds just that image to a collection in the app, so you can
  gather images one by one from different sites without downloading them. The app stays in the
  background, and the extension's toolbar icon counts how many you've added.
- **Open Style Collection** (anywhere on a page, or click the toolbar icon): opens **Make a Style from
  Images** with everything you collected, already picked. The collection is kept until you add the mod
  or click Clear Collection.
- **Send Page Images to Artistic Voyeur** (anywhere on a page): sends the addresses of the page's larger
  images to the app, which opens **Make a Style from Images** so you can pick 3–100 of them and turn their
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
