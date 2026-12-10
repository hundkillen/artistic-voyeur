// Two right-click menu items:
// - "Analyze in Artistic Voyeur" on images: hands the image's address to the app (artisticvoyeur://analyze).
// - "Send Page Images to Artistic Voyeur" on pages: lists the reasonably large images on the current page
//   and hands their addresses to the app (artisticvoyeur://style), which opens Make a Style from Images.
// - "Add to Style Collection" on images: adds that one image's address to a collection in the app
//   (artisticvoyeur://collect), so you can gather images from different sites; the icon shows how many.
// - "Open Style Collection" (or click the toolbar icon): opens the collection in Make a Style from Images.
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
      id: "add-to-collection",
      title: "Add to Style Collection",
      contexts: ["image"],
    });
    chrome.contextMenus.create({
      id: "open-collection",
      title: "Open Style Collection",
      contexts: ["page", "image", "link"],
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

// The count on the toolbar icon: images sent since the collection was last opened.
async function setCount(count) {
  await chrome.storage.local.set({ collected: count });
  chrome.action.setBadgeBackgroundColor({ color: "#7c4dff" });
  chrome.action.setBadgeText({ text: count > 0 ? String(count) : "" });
}

async function openCollection(tab) {
  await chrome.storage.local.set({ sent: [] });
  await setCount(0);
  openInApp("artisticvoyeur://collection", tab);
}

chrome.action.onClicked.addListener((tab) => openCollection(tab));

chrome.runtime.onStartup.addListener(async () => {
  const { collected = 0 } = await chrome.storage.local.get("collected");
  setCount(collected);
});

chrome.contextMenus.onClicked.addListener(async (info, tab) => {
  if (info.menuItemId === "add-to-collection") {
    if (!info.srcUrl || !/^https?:/i.test(info.srcUrl)) return;
    const { sent = [] } = await chrome.storage.local.get("sent");
    if (!sent.includes(info.srcUrl)) {
      const { collected = 0 } = await chrome.storage.local.get("collected");
      await chrome.storage.local.set({ sent: [...sent, info.srcUrl].slice(-500) });
      await setCount(collected + 1);
    }
    let link = "artisticvoyeur://collect?img=" + encodeURIComponent(info.srcUrl);
    if (tab && tab.url) link += "&page=" + encodeURIComponent(tab.url);
    openInApp(link, tab);
    return;
  }
  if (info.menuItemId === "open-collection") {
    await chrome.storage.local.set({ sent: [] });
    openCollection(tab);
    return;
  }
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
