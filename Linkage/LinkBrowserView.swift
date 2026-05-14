import SwiftUI
import AppKit

enum FuzzyMatcher {
    static func score(query: String, in target: String) -> Int? {
        let q = Array(query.lowercased())
        if q.isEmpty { return 0 }
        let t = Array(target.lowercased())

        var qi = 0
        var consecutive = 0
        var totalScore = 0

        for ti in 0..<t.count {
            guard qi < q.count else { break }
            if q[qi] == t[ti] {
                consecutive += 1
                var bonus = 10 + consecutive * 4
                let isWordBoundary = ti == 0
                    || t[ti - 1] == " "
                    || t[ti - 1] == "/"
                    || t[ti - 1] == "_"
                    || t[ti - 1] == "-"
                    || t[ti - 1] == "."
                if isWordBoundary { bonus += 20 }
                totalScore += bonus
                qi += 1
            } else {
                consecutive = 0
                totalScore -= 1
            }
        }

        return qi == q.count ? totalScore : nil
    }
}

final class BrowserKeyState: ObservableObject {
    @Published var commandHeld: Bool = false
}

struct LinkBrowserView: View {
    @ObservedObject private var history = LinkHistoryStore.shared
    @ObservedObject var keyState: BrowserKeyState
    @State private var query: String = ""
    @State private var selectedID: UUID?

    var onAction: (LinkageAction, LinkHistoryEntry) -> Void
    var onChooseActionMenu: (LinkHistoryEntry) -> Void
    var onClose: () -> Void

    private var filtered: [LinkHistoryEntry] {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty {
            return history.entries
        }
        return history.entries
            .compactMap { entry -> (LinkHistoryEntry, Int)? in
                let metadata = PluginRegistry.shared.metadata(for: entry.reference)
                let target = "\(metadata.title) \(metadata.subtitle ?? "")"
                guard let score = FuzzyMatcher.score(query: trimmed, in: target) else { return nil }
                return (entry, score)
            }
            .sorted { $0.1 > $1.1 }
            .map { $0.0 }
    }

    var body: some View {
        VStack(spacing: 0) {
            BrowserSearchFieldView(
                text: $query,
                placeholder: "Search linkage history",
                onMoveUp: moveUp,
                onMoveDown: moveDown,
                onSubmit: submit,
                onCopy: { trigger(.copyLinkageLink) },
                onCmdNumber: handleCmdNumber,
                onCancel: onClose
            )
            .frame(height: 36)
            .padding(.horizontal, 14)
            .padding(.top, 14)
            .padding(.bottom, 10)

            Divider().opacity(0.4)

            if filtered.isEmpty {
                emptyState
            } else {
                resultsList
            }

            Divider().opacity(0.4)

            footer
        }
        .frame(width: 660, height: 480)
        .background(VisualEffectBackground().ignoresSafeArea())
        .environmentObject(keyState)
        .onAppear {
            if selectedID == nil { selectedID = filtered.first?.id }
        }
        .onChange(of: query) { _ in
            selectedID = filtered.first?.id
        }
    }

    private var resultsList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(filtered) { entry in
                        EntryRow(entry: entry, isSelected: entry.id == selectedID)
                            .id(entry.id)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                selectedID = entry.id
                                onChooseActionMenu(entry)
                            }
                            .onHover { hovering in
                                if hovering { selectedID = entry.id }
                            }
                    }
                }
                .padding(.vertical, 6)
                .padding(.horizontal, 8)
            }
            .onChange(of: selectedID) { id in
                if let id { proxy.scrollTo(id, anchor: .center) }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "link")
                .font(.system(size: 36))
                .foregroundStyle(.secondary)
            Text(query.isEmpty ? "No linkage links yet" : "No matches")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.secondary)
            if query.isEmpty {
                Text("Copy a link with the hotkey or menu bar to get started.")
                    .font(.system(size: 12))
                    .foregroundStyle(.tertiary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private var footer: some View {
        if keyState.commandHeld {
            HStack(spacing: 12) {
                ForEach(LinkageAction.allCases, id: \.rawValue) { action in
                    FooterHint(key: "⌘\(action.rawValue)", label: action.shortLabel, highlighted: true)
                }
                Spacer()
                FooterHint(key: "esc", label: "Close")
            }
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
        } else {
            HStack(spacing: 14) {
                FooterHint(key: "↩", label: "Open actions")
                FooterHint(key: "⌘C", label: "Copy linkage link")
                FooterHint(key: "⌘", label: "Hold for shortcuts")
                FooterHint(key: "↑↓", label: "Navigate")
                Spacer()
                FooterHint(key: "esc", label: "Close")
            }
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
        }
    }

    private func moveUp() {
        let list = filtered
        guard !list.isEmpty else { return }
        guard let id = selectedID, let idx = list.firstIndex(where: { $0.id == id }) else {
            selectedID = list.last?.id
            return
        }
        if idx > 0 { selectedID = list[idx - 1].id }
    }

    private func moveDown() {
        let list = filtered
        guard !list.isEmpty else { return }
        guard let id = selectedID, let idx = list.firstIndex(where: { $0.id == id }) else {
            selectedID = list.first?.id
            return
        }
        if idx < list.count - 1 { selectedID = list[idx + 1].id }
    }

    private func submit() {
        guard let id = selectedID, let entry = filtered.first(where: { $0.id == id }) else { return }
        onChooseActionMenu(entry)
    }

    private func trigger(_ action: LinkageAction) {
        guard let id = selectedID, let entry = filtered.first(where: { $0.id == id }) else { return }
        onAction(action, entry)
    }

    private func handleCmdNumber(_ number: Int) {
        guard let action = LinkageAction(rawValue: number),
              let id = selectedID,
              let entry = filtered.first(where: { $0.id == id }),
              PluginRegistry.shared.supportedActions(for: entry.reference).contains(action) else { return }
        onAction(action, entry)
    }
}

private struct FooterHint: View {
    let key: String
    let label: String
    var highlighted: Bool = false

    var body: some View {
        HStack(spacing: 4) {
            Text(key)
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .padding(.horizontal, 5)
                .padding(.vertical, 1)
                .background(
                    RoundedRectangle(cornerRadius: 4)
                        .fill(highlighted ? Color.accentColor.opacity(0.25) : Color.primary.opacity(0.08))
                )
            Text(label)
        }
    }
}

private struct EntryRow: View {
    let entry: LinkHistoryEntry
    let isSelected: Bool

    @EnvironmentObject private var keyState: BrowserKeyState

    private var metadata: TargetMetadata {
        PluginRegistry.shared.metadata(for: entry.reference)
    }

    private var supportedActions: [LinkageAction] {
        let supported = PluginRegistry.shared.supportedActions(for: entry.reference)
        return LinkageAction.allCases.filter { supported.contains($0) }
    }

    var body: some View {
        let m = metadata
        HStack(spacing: 12) {
            EntryIcon(image: m.icon)
                .frame(width: 32, height: 32)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(m.title)
                        .font(.system(size: 14, weight: .medium))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if !entry.linkedIDs.isEmpty {
                        HStack(spacing: 2) {
                            Image(systemName: "link")
                                .font(.system(size: 9, weight: .semibold))
                            Text("\(entry.linkedIDs.count)")
                                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        }
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(
                            RoundedRectangle(cornerRadius: 4)
                                .fill(Color.primary.opacity(0.08))
                        )
                    }
                }
                if let subtitle = m.subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }

            Spacer(minLength: 8)

            if isSelected && keyState.commandHeld {
                actionBadges
                    .transition(.opacity.combined(with: .move(edge: .trailing)))
            } else {
                Text(relativeTime(from: entry.lastCopiedAt))
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(isSelected ? Color.accentColor.opacity(0.22) : Color.clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(isSelected ? Color.accentColor.opacity(0.45) : Color.clear, lineWidth: 1)
        )
        .opacity(m.exists ? 1.0 : 0.55)
        .animation(.easeInOut(duration: 0.12), value: keyState.commandHeld)
    }

    private var actionBadges: some View {
        HStack(spacing: 4) {
            ForEach(supportedActions, id: \.rawValue) { action in
                ActionBadge(action: action)
            }
        }
    }

    private func relativeTime(from date: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return formatter.localizedString(for: date, relativeTo: Date())
    }
}

private struct ActionBadge: View {
    let action: LinkageAction

    var body: some View {
        HStack(spacing: 3) {
            Text("⌘\(action.rawValue)")
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .foregroundStyle(.primary)
            Text(action.shortLabel)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(
            RoundedRectangle(cornerRadius: 5)
                .fill(Color.accentColor.opacity(0.18))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 5)
                .strokeBorder(Color.accentColor.opacity(0.35), lineWidth: 0.5)
        )
    }
}

private struct EntryIcon: View {
    let image: NSImage?

    var body: some View {
        if let image {
            Image(nsImage: image)
                .resizable()
                .aspectRatio(contentMode: .fit)
        } else {
            Image(systemName: "questionmark.circle")
                .resizable()
                .aspectRatio(contentMode: .fit)
                .foregroundStyle(.secondary)
        }
    }
}

private struct VisualEffectBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .menu
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

struct BrowserSearchFieldView: NSViewRepresentable {
    @Binding var text: String
    var placeholder: String
    var onMoveUp: () -> Void
    var onMoveDown: () -> Void
    var onSubmit: () -> Void
    var onCopy: () -> Void
    var onCmdNumber: (Int) -> Void
    var onCancel: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    func makeNSView(context: Context) -> NSSearchField {
        let field = BrowserSearchField()
        field.placeholderString = placeholder
        field.delegate = context.coordinator
        field.target = context.coordinator
        field.action = #selector(Coordinator.textChanged(_:))
        field.font = NSFont.systemFont(ofSize: 16)
        field.bezelStyle = .roundedBezel
        field.focusRingType = .none
        field.wantsLayer = true
        field.onCopyOverride = onCopy
        field.onCmdNumber = onCmdNumber
        DispatchQueue.main.async {
            field.window?.makeFirstResponder(field)
        }
        return field
    }

    func updateNSView(_ nsView: NSSearchField, context: Context) {
        if nsView.stringValue != text {
            nsView.stringValue = text
        }
        if let field = nsView as? BrowserSearchField {
            field.onCopyOverride = onCopy
            field.onCmdNumber = onCmdNumber
        }
        context.coordinator.parent = self
    }

    final class Coordinator: NSObject, NSSearchFieldDelegate {
        var parent: BrowserSearchFieldView

        init(parent: BrowserSearchFieldView) { self.parent = parent }

        @objc func textChanged(_ sender: NSSearchField) {
            parent.text = sender.stringValue
        }

        func controlTextDidChange(_ obj: Notification) {
            if let field = obj.object as? NSSearchField {
                parent.text = field.stringValue
            }
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            switch commandSelector {
            case #selector(NSResponder.moveUp(_:)):
                parent.onMoveUp(); return true
            case #selector(NSResponder.moveDown(_:)):
                parent.onMoveDown(); return true
            case #selector(NSResponder.insertNewline(_:)):
                parent.onSubmit(); return true
            case #selector(NSResponder.cancelOperation(_:)):
                parent.onCancel(); return true
            default:
                return false
            }
        }
    }
}

final class BrowserSearchField: NSSearchField {
    var onCopyOverride: (() -> Void)?
    var onCmdNumber: ((Int) -> Void)?

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let mods = event.modifierFlags.intersection([.command, .shift, .option, .control])

        if mods == .command {
            if event.charactersIgnoringModifiers?.lowercased() == "c" {
                if let editor = currentEditor() as? NSTextView, editor.selectedRange.length > 0 {
                    return super.performKeyEquivalent(with: event)
                }
                onCopyOverride?()
                return true
            }
            if let chars = event.charactersIgnoringModifiers,
               let number = Int(chars),
               (1...9).contains(number) {
                onCmdNumber?(number)
                return true
            }
        }
        return super.performKeyEquivalent(with: event)
    }
}
