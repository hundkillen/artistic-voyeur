// Two right-click menu items:
// - "Analyze in Artistic Voyeur" on images: hands the image's address to the app (artisticvoyeur://analyze).
// - "Send Page Images to Artistic Voyeur" on pages: lists the reasonably large images on the current page
//   and hands their addresses to the app (artisticvoyeur://style), which opens Make a Style from Images.
// Only image addresses are sent, only when you click, and only for the tab you clicked in (activeTab).

const MAX_IMAGES = 80;
const MAX_LINK_LENGTH = 60000;

chrome.runtime.onInstalled.addListener(() => {
  chrome.contextMenus.removeAll(() => {
    chrome.contextMenus.create({
      id: "analyze-image",
      title: "Analyze in Artistic Voyeur",
      contexts: ["image"],
    });
    chrome.contextMenus.create({
      id: "send-page-images",
      title: "Send Page Images to Artistic Voyeur",
      contexts: ["page", "image", "link"],
    });
  });
});

function openInApp(link, tab) {
  // Opening an app link doesn't leave the page; Chrome may ask once to allow opening the app.
  if (tab && tab.id !== undefined) {
    chrome.tabs.update(tab.id, { url: link });
  } else {
    chrome.tabs.create({ url: link });
  }
}

// Runs inside the page: the visible-size or natural-size >= 200px images, largest source of each.
function collectPageImages(limit) {
  const seen = new Set();
  const found = [];
  const add = (src) => {
    if (!src || !/^https?:/i.test(src) || seen.has(src)) return;
    seen.add(src);
    found.push(src);
  };
  for (const img of document.images) {
    const w = img.naturalWidth || img.width;
    const h = img.naturalHeight || img.height;
    if (Math.max(w, h) < 200 || Math.min(w, h) < 70) continue;
    // A link wrapping a thumbnail often points at the full-size file.
    const link = img.closest("a");
    if (link && /\.(jpe?g|png|webp|avif|gif)(\?|#|$)/i.test(link.href)) add(link.href);
    else add(img.currentSrc || img.src);
    if (found.length >= limit) break;
  }
  return found;
}

chrome.contextMenus.onClicked.addListener(async (info, tab) => {
  if (info.menuItemId === "analyze-image") {
    if (!info.srcUrl) return;
    openInApp("artisticvoyeur://analyze?url=" + encodeURIComponent(info.srcUrl), tab);
    return;
  }
  if (info.menuItemId !== "send-page-images" || !tab || tab.id === undefined) return;

  let images = [];
  try {
    const [result] = await chrome.scripting.executeScript({
      target: { tabId: tab.id },
      func: collectPageImages,
      args: [MAX_IMAGES],
    });
    images = (result && result.result) || [];
  } catch (e) {
    // Pages Chrome doesn't let extensions read (chrome://, the Web Store): send just the address.
  }

  let link = "artisticvoyeur://style?page=" + encodeURIComponent(tab.url || "");
  for (const src of images) {
    const part = "&img=" + encodeURIComponent(src);
    if (link.length + part.length > MAX_LINK_LENGTH) break;
    link += part;
  }
  openInApp(link, tab);
});
