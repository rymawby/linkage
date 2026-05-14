import AppKit

struct TargetReference: Codable, Equatable, Hashable {
    let pluginID: String
    var payload: [String: String]
}
 
struct TargetMetadata {
    var title: String
    var subtitle: String?
    var icon: NSImage?
    var exists: Bool
}

enum LinkageError: Error {
    case noSelection(String)
    case appNotRunning(String)
    case automationDenied(String)
    case scriptFailed(String)
    case unsupportedAction(String)
    case fileNotFound(String)
    case unknownReference
    case openFailed(String)

    var userMessage: String {
        switch self {
        case .noSelection(let msg): return msg
        case .appNotRunning(let app): return "\(app) is not running"
        case .automationDenied(let app): return "Linkage needs permission to control \(app)"
        case .scriptFailed(let detail): return "Could not read selection (\(detail))"
        case .unsupportedAction(let detail): return detail
        case .fileNotFound(let path): return "File not found:\n\(path)"
        case .unknownReference: return "Linkage cannot open this entry"
        case .openFailed(let detail): return "Could not open: \(detail)"
        }
    }
}

protocol LinkagePlugin: AnyObject {
    var id: String { get }
    var displayName: String { get }

    var capturePriority: Int { get }
    func canCapture(fromBundleID bundleID: String?) -> Bool
    func captureSelection(completion: @escaping (Result<TargetReference, LinkageError>) -> Void)

    func canHandle(_ reference: TargetReference) -> Bool
    func open(_ reference: TargetReference, completion: @escaping (Result<Void, LinkageError>) -> Void)

    func metadata(for reference: TargetReference) -> TargetMetadata
    func dedupeKey(for reference: TargetReference) -> String
    func supportedActions(for reference: TargetReference) -> Set<LinkageAction>
    func parentReference(for reference: TargetReference) -> TargetReference?
    func pasteboardURL(for reference: TargetReference) -> URL?

    @discardableResult
    func refresh(_ reference: inout TargetReference) -> Bool
}

extension LinkagePlugin {
    var capturePriority: Int { 0 }
    func canCapture(fromBundleID bundleID: String?) -> Bool { false }
    func captureSelection(completion: @escaping (Result<TargetReference, LinkageError>) -> Void) {
        completion(.failure(.unsupportedAction("Capture not supported by \(displayName)")))
    }
    func parentReference(for reference: TargetReference) -> TargetReference? { nil }
    func pasteboardURL(for reference: TargetReference) -> URL? { nil }

    @discardableResult
    func refresh(_ reference: inout TargetReference) -> Bool { false }
}

final class PluginRegistry {
    static let shared = PluginRegistry()

    private(set) var plugins: [LinkagePlugin] = []
    private var didBootstrap = false

    private init() {}

    func bootstrap() {
        guard !didBootstrap else { return }
        didBootstrap = true
        register(FinderPlugin())
        register(OutlookPlugin())
        register(ObsidianPlugin())
        register(URLPlugin())
    }

    func register(_ plugin: LinkagePlugin) {
        plugins.append(plugin)
    }

    func plugin(forID id: String) -> LinkagePlugin? {
        plugins.first { $0.id == id }
    }

    func plugin(for reference: TargetReference) -> LinkagePlugin? {
        plugin(forID: reference.pluginID) ?? plugins.first { $0.canHandle(reference) }
    }

    func captureFromFrontmostApp(completion: @escaping (Result<TargetReference, LinkageError>) -> Void) {
        let frontmost = NSWorkspace.shared.frontmostApplication
        let bundleID = frontmost?.bundleIdentifier
        let appName = frontmost?.localizedName ?? bundleID ?? "this app"

        let candidates = plugins
            .filter { $0.canCapture(fromBundleID: bundleID) }
            .sorted { $0.capturePriority > $1.capturePriority }

        guard let plugin = candidates.first else {
            completion(.failure(.noSelection("Linkage has no plugin for \(appName)")))
            return
        }
        plugin.captureSelection(completion: completion)
    }

    func metadata(for reference: TargetReference) -> TargetMetadata {
        plugin(for: reference)?.metadata(for: reference) ?? TargetMetadata(
            title: reference.payload["title"] ?? reference.payload["url"] ?? "Unknown entry",
            subtitle: nil,
            icon: NSImage(systemSymbolName: "questionmark.circle", accessibilityDescription: nil),
            exists: false
        )
    }

    func dedupeKey(for reference: TargetReference) -> String {
        plugin(for: reference)?.dedupeKey(for: reference)
            ?? "\(reference.pluginID):\(reference.payload.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: "|"))"
    }

    func supportedActions(for reference: TargetReference) -> Set<LinkageAction> {
        plugin(for: reference)?.supportedActions(for: reference) ?? [.copyLinkageLink, .copyMarkdownLink]
    }

    @discardableResult
    func refresh(_ reference: inout TargetReference) -> Bool {
        plugin(for: reference)?.refresh(&reference) ?? false
    }

    func makeReference(forURL urlString: String, title: String? = nil) -> TargetReference {
        let lower = urlString.lowercased()
        if lower.hasPrefix("outlook://") || lower.hasPrefix("ms-outlook://") {
            var payload: [String: String] = ["url": urlString]
            if let title, !title.isEmpty { payload["subject"] = title }
            if let last = urlString.split(separator: "/").last, !last.isEmpty {
                payload["messageID"] = String(last)
            }
            return TargetReference(pluginID: "outlook", payload: payload)
        }
        if lower.hasPrefix("obsidian://") {
            var payload: [String: String] = ["url": urlString]
            if let url = URL(string: urlString),
               let components = URLComponents(url: url, resolvingAgainstBaseURL: false) {
                if let vault = components.queryItems?.first(where: { $0.name == "vault" })?.value,
                   !vault.isEmpty {
                    payload["vault"] = vault
                }
                if let file = components.queryItems?
                    .first(where: { ["file", "filepath"].contains($0.name) })?.value,
                   !file.isEmpty {
                    payload["file"] = file
                }
            }
            if let title, !title.isEmpty, payload["file"] == nil {
                payload["file"] = title
            }
            return TargetReference(pluginID: "obsidian", payload: payload)
        }
        var payload: [String: String] = ["url": urlString]
        if let title, !title.isEmpty { payload["title"] = title }
        return TargetReference(pluginID: "url", payload: payload)
    }

    func makeReference(forPath path: String) -> TargetReference {
        guard let plugin = plugin(forID: "finder") as? FinderPlugin else {
            return TargetReference(pluginID: "finder", payload: ["path": path])
        }
        return plugin.makeReference(forPath: path)
    }
}
