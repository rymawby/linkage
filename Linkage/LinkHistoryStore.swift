import Foundation
import Combine

struct LinkHistoryEntry: Codable, Equatable, Identifiable, Hashable {
    let id: UUID
    var reference: TargetReference
    var lastCopiedAt: Date
    var linkedIDs: Set<UUID>

    init(id: UUID, reference: TargetReference, lastCopiedAt: Date, linkedIDs: Set<UUID> = []) {
        self.id = id
        self.reference = reference
        self.lastCopiedAt = lastCopiedAt
        self.linkedIDs = linkedIDs
    }

    enum CodingKeys: String, CodingKey {
        case id, reference, lastCopiedAt, linkedIDs
        case path, bookmark
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(UUID.self, forKey: .id)
        self.lastCopiedAt = try container.decode(Date.self, forKey: .lastCopiedAt)
        self.linkedIDs = (try container.decodeIfPresent(Set<UUID>.self, forKey: .linkedIDs)) ?? []
        if let ref = try container.decodeIfPresent(TargetReference.self, forKey: .reference) {
            self.reference = ref
        } else {
            let path = try container.decode(String.self, forKey: .path)
            let bookmark = try container.decodeIfPresent(Data.self, forKey: .bookmark)
            var payload: [String: String] = ["path": path]
            if let bookmark {
                payload["bookmark"] = bookmark.base64EncodedString()
            }
            self.reference = TargetReference(pluginID: "finder", payload: payload)
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(reference, forKey: .reference)
        try container.encode(lastCopiedAt, forKey: .lastCopiedAt)
        try container.encode(linkedIDs, forKey: .linkedIDs)
    }
}

final class LinkHistoryStore: ObservableObject {
    static let shared = LinkHistoryStore()

    @Published private(set) var entries: [LinkHistoryEntry] = []

    private let defaults = UserDefaults.standard
    private let storageKey = "linkHistory.entries.v3"
    private let legacyStorageKey = "linkHistory.entries.v2"
    private let limit = 500

    private init() {
        loadFromDefaults()
        refreshLocked()
        save()
    }

    @discardableResult
    func record(reference incoming: TargetReference) -> LinkHistoryEntry {
        var reference = incoming
        PluginRegistry.shared.refresh(&reference)

        refreshLocked()

        let key = PluginRegistry.shared.dedupeKey(for: reference)
        if let idx = entries.firstIndex(where: {
            PluginRegistry.shared.dedupeKey(for: $0.reference) == key
        }) {
            var existing = entries[idx]
            existing.reference = reference
            existing.lastCopiedAt = Date()
            entries.remove(at: idx)
            entries.insert(existing, at: 0)
            save()
            return existing
        }

        let entry = LinkHistoryEntry(
            id: UUID(),
            reference: reference,
            lastCopiedAt: Date()
        )
        entries.insert(entry, at: 0)
        truncate()
        save()
        return entry
    }

    @discardableResult
    func resolveEntry(id: UUID) -> LinkHistoryEntry? {
        guard let idx = entries.firstIndex(where: { $0.id == id }) else { return nil }
        var ref = entries[idx].reference
        if PluginRegistry.shared.refresh(&ref) {
            entries[idx].reference = ref
            dedupeByKey()
            save()
            return entries.first(where: { $0.id == id })
        }
        return entries[idx]
    }

    @discardableResult
    func bump(id: UUID) -> LinkHistoryEntry? {
        guard var entry = resolveEntry(id: id) else { return nil }
        entry.lastCopiedAt = Date()
        entries.removeAll { $0.id == id }
        entries.insert(entry, at: 0)
        save()
        return entry
    }

    func link(_ aID: UUID, _ bID: UUID) {
        guard aID != bID else { return }
        if let aIdx = entries.firstIndex(where: { $0.id == aID }) {
            entries[aIdx].linkedIDs.insert(bID)
        }
        if let bIdx = entries.firstIndex(where: { $0.id == bID }) {
            entries[bIdx].linkedIDs.insert(aID)
        }
        save()
    }

    func unlink(_ aID: UUID, _ bID: UUID) {
        if let aIdx = entries.firstIndex(where: { $0.id == aID }) {
            entries[aIdx].linkedIDs.remove(bID)
        }
        if let bIdx = entries.firstIndex(where: { $0.id == bID }) {
            entries[bIdx].linkedIDs.remove(aID)
        }
        save()
    }

    func findEntry(matching reference: TargetReference) -> LinkHistoryEntry? {
        let key = PluginRegistry.shared.dedupeKey(for: reference)
        return entries.first { PluginRegistry.shared.dedupeKey(for: $0.reference) == key }
    }

    func linkedEntries(for id: UUID) -> [LinkHistoryEntry] {
        guard let entry = entries.first(where: { $0.id == id }) else { return [] }
        let lookup = Dictionary(uniqueKeysWithValues: entries.map { ($0.id, $0) })
        return entry.linkedIDs
            .compactMap { lookup[$0] }
            .sorted(by: { $0.lastCopiedAt > $1.lastCopiedAt })
    }

    func refresh() {
        refreshLocked()
        save()
    }

    func remove(_ entry: LinkHistoryEntry) {
        let removed = entry.id
        entries.removeAll { $0.id == removed }
        for i in entries.indices {
            entries[i].linkedIDs.remove(removed)
        }
        save()
    }

    func clear() {
        entries.removeAll()
        save()
    }

    private func refreshLocked() {
        for i in entries.indices {
            var ref = entries[i].reference
            if PluginRegistry.shared.refresh(&ref) {
                entries[i].reference = ref
            }
        }
        dedupeByKey()
    }

    private func dedupeByKey() {
        var seen: [String: Int] = [:]
        var result: [LinkHistoryEntry] = []
        var idMapping: [UUID: UUID] = [:]

        for entry in entries.sorted(by: { $0.lastCopiedAt > $1.lastCopiedAt }) {
            let key = PluginRegistry.shared.dedupeKey(for: entry.reference)
            if let existingIdx = seen[key] {
                result[existingIdx].linkedIDs.formUnion(entry.linkedIDs)
                idMapping[entry.id] = result[existingIdx].id
            } else {
                seen[key] = result.count
                result.append(entry)
            }
        }

        if !idMapping.isEmpty {
            for i in result.indices {
                var rewritten = Set<UUID>()
                for linkedID in result[i].linkedIDs {
                    let mapped = idMapping[linkedID] ?? linkedID
                    if mapped != result[i].id {
                        rewritten.insert(mapped)
                    }
                }
                result[i].linkedIDs = rewritten
            }
        }

        let validIDs = Set(result.map { $0.id })
        for i in result.indices {
            result[i].linkedIDs.formIntersection(validIDs)
        }

        entries = result
    }

    private func truncate() {
        if entries.count > limit {
            let removed = entries.suffix(from: limit)
            let removedIDs = Set(removed.map { $0.id })
            entries = Array(entries.prefix(limit))
            for i in entries.indices {
                entries[i].linkedIDs.subtract(removedIDs)
            }
        }
    }

    private func loadFromDefaults() {
        if let data = defaults.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode([LinkHistoryEntry].self, from: data) {
            entries = decoded
            return
        }
        if let data = defaults.data(forKey: legacyStorageKey),
           let decoded = try? JSONDecoder().decode([LinkHistoryEntry].self, from: data) {
            entries = decoded
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(entries) {
            defaults.set(data, forKey: storageKey)
        }
    }
}
