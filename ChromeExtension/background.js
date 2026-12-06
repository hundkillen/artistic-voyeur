// Adds "Analyze in Artistic Voyeur" to the right-click menu on images.
// Clicking it hands the image's address to the app through its artisticvoyeur:// link;
// the app downloads the image and analyzes it. Nothing else on the page is read.

chrome.runtime.onInstalled.addListener(() => {
  chrome.contextMenus.create({
    id: "analyze-image",
    title: "Analyze in Artistic Voyeur",
    contexts: ["image"],
  });
});

chrome.contextMenus.onClicked.addListener((info, tab) => {
  if (info.menuItemId !== "analyze-image" || !info.srcUrl) return;
  const link = "artisticvoyeur://analyze?url=" + encodeURIComponent(info.srcUrl);
  // Opening an app link doesn't leave the page; Chrome may ask once to allow opening the app.
  if (tab && tab.id !== undefined) {
    chrome.tabs.update(tab.id, { url: link });
  } else {
    chrome.tabs.create({ url: link });
  }
});
