import AppKit

/// Opens a web page, reusing a tab that's already open in Safari or Chrome when possible
/// (via Apple Events, which macOS asks permission for once). Never touches the page itself.
@MainActor
enum BrowserTabs {
    private static let scriptable: [String: String] = [
        "com.apple.Safari": "Safari",
        "com.google.Chrome": "Google Chrome",
    ]

    /// Brings an open tab whose URL contains `host` to the front, or opens `url` in a new tab.
    static func open(_ url: URL, matching host: String) {
        if focusExistingTab(host: host) { return }
        NSWorkspace.shared.open(url)
    }

    private static func focusExistingTab(host: String) -> Bool {
        guard let probe = URL(string: "https://example.com"),
              let appURL = NSWorkspace.shared.urlForApplication(toOpen: probe),
              let bundleID = Bundle(url: appURL)?.bundleIdentifier,
              let name = scriptable[bundleID],
              // Only ask a browser that's already running, so we never launch one just to look.
              !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
        else { return false }

        let safeHost = host.replacingOccurrences(of: "\"", with: "")
        let select = bundleID == "com.apple.Safari"
            ? "set current tab of w to t"
            : "set active tab index of w to i"
        let source = """
        tell application "\(name)"
            repeat with w in windows
                set i to 0
                repeat with t in tabs of w
                    set i to i + 1
                    if (URL of t as text) contains "\(safeHost)" then
                        \(select)
                        set index of w to 1
                        activate
                        return "found"
                    end if
                end repeat
            end repeat
        end tell
        return "none"
        """
        var error: NSDictionary?
        let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
        // Denied permission or any other failure: fall back to a new tab.
        return error == nil && result?.stringValue == "found"
    }
}
