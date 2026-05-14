import AppKit

final class FinderPlugin: LinkagePlugin {
    let id = "finder"
    let displayName = "Files"
    let capturePriority = 10

    private static let finderBundleID = "com.apple.finder"

    func canCapture(fromBundleID bundleID: String?) -> Bool {
        bundleID == FinderPlugin.finderBundleID
    }

    func captureSelection(completion: @escaping (Result<TargetReference, LinkageError>) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let result = self.runFinderSelectionScript()
            DispatchQueue.main.async { completion(result) }
        }
    }

    private func runFinderSelectionScript() -> Result<TargetReference, LinkageError> {
        let source = """
        tell application "Finder"
            set theSelection to selection
            if (count of theSelection) is 0 then
                return ""
            end if
            set firstItem to item 1 of theSelection
            return POSIX path of (firstItem as alias)
        end tell
        """

        guard let script = NSAppleScript(source: source) else {
            return .failure(.scriptFailed("could not compile AppleScript"))
        }

        var errorInfo: NSDictionary?
        let descriptor = script.executeAndReturnError(&errorInfo)

        if let error = errorInfo {
            let code = (error[NSAppleScript.errorNumber] as? Int) ?? 0
            let message = (error[NSAppleScript.errorMessage] as? String) ?? "unknown error"
            if code == -1743 { return .failure(.automationDenied("Finder")) }
            if code == -600 { return .failure(.appNotRunning("Finder")) }
            return .failure(.scriptFailed(message))
        }

        let path = (descriptor.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if path.isEmpty {
            return .failure(.noSelection("No file selected in Finder"))
        }
        return .success(makeReference(forPath: path))
    }

    func makeReference(forPath rawPath: String) -> TargetReference {
        var path = rawPath
        if path.hasSuffix("/") && path.count > 1 {
            path.removeLast()
        }
        var payload: [String: String] = ["path": path]
        let url = URL(fileURLWithPath: path)
        if let bookmark = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) {
            payload["bookmark"] = bookmark.base64EncodedString()
        }
        return TargetReference(pluginID: id, payload: payload)
    }

    func canHandle(_ reference: TargetReference) -> Bool {
        if reference.pluginID == id { return true }
        return reference.payload["path"] != nil && reference.payload["url"] == nil
    }

    func open(_ reference: TargetReference, completion: @escaping (Result<Void, LinkageError>) -> Void) {
        guard let path = currentPath(for: reference) else {
            completion(.failure(.unknownReference))
            return
        }
        let fileURL = URL(fileURLWithPath: path)
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            completion(.failure(.fileNotFound(fileURL.path)))
            return
        }
        NSWorkspace.shared.open(fileURL)
        completion(.success(()))
    }

    func metadata(for reference: TargetReference) -> TargetMetadata {
        let path = reference.payload["path"] ?? ""
        let filename = (path as NSString).lastPathComponent
        let directory = (path as NSString).deletingLastPathComponent
        let exists = FileManager.default.fileExists(atPath: path)
        let icon: NSImage = exists
            ? NSWorkspace.shared.icon(forFile: path)
            : NSWorkspace.shared.icon(for: .data)
        icon.size = NSSize(width: 32, height: 32)
        return TargetMetadata(
            title: filename.isEmpty ? "Untitled" : filename,
            subtitle: collapseHome(directory),
            icon: icon,
            exists: exists
        )
    }

    func dedupeKey(for reference: TargetReference) -> String {
        "finder:\(reference.payload["path"] ?? "")"
    }

    func supportedActions(for reference: TargetReference) -> Set<LinkageAction> {
        Set(LinkageAction.allCases)
    }

    func parentReference(for reference: TargetReference) -> TargetReference? {
        guard let path = reference.payload["path"] else { return nil }
        let parent = (path as NSString).deletingLastPathComponent
        guard parent != path, !parent.isEmpty else { return nil }
        return makeReference(forPath: parent)
    }

    func pasteboardURL(for reference: TargetReference) -> URL? {
        guard let path = currentPath(for: reference) else { return nil }
        return URL(fileURLWithPath: path)
    }

    @discardableResult
    func refresh(_ reference: inout TargetReference) -> Bool {
        guard let bookmarkBase64 = reference.payload["bookmark"],
              let data = Data(base64Encoded: bookmarkBase64) else {
            return false
        }
        var stale = false
        guard let url = try? URL(
            resolvingBookmarkData: data,
            options: [],
            relativeTo: nil,
            bookmarkDataIsStale: &stale
        ) else {
            return false
        }
        var changed = false
        if reference.payload["path"] != url.path {
            reference.payload["path"] = url.path
            changed = true
        }
        if stale,
           let renewed = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) {
            reference.payload["bookmark"] = renewed.base64EncodedString()
            changed = true
        }
        return changed
    }

    private func currentPath(for reference: TargetReference) -> String? {
        if let bookmarkBase64 = reference.payload["bookmark"],
           let data = Data(base64Encoded: bookmarkBase64) {
            var stale = false
            if let url = try? URL(
                resolvingBookmarkData: data,
                options: [],
                relativeTo: nil,
                bookmarkDataIsStale: &stale
            ) {
                return url.path
            }
        }
        return reference.payload["path"]
    }

    private func collapseHome(_ path: String) -> String {
        let home = NSHomeDirectory()
        if path == home { return "~" }
        if path.hasPrefix(home + "/") {
            return "~" + path.dropFirst(home.count)
        }
        return path
    }
}
