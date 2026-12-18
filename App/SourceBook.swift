import Foundation

struct Feed: Identifiable, Codable {
    let id: UUID
    let url: String
    var name: String
    var enabled = true
    var legacy = false
    var synced: Date?
    var error: String?
}

struct SourceEntry: Identifiable, Codable {
    var source: VODSource
    var id: String { let key = SourceBook.canonical(source.url); return key.isEmpty ? source.url : key }
    var manual = false
    var legacy = false
    var server = false
    var owners = Set<UUID>()
    var excluded = Set<String>()
    var removed = false
    var independent: Bool { manual || server || legacy }
    var visible: Bool { !removed && (independent || !owners.isEmpty) }
    func available(_ enabled: Set<UUID>) -> Bool {
        visible && (independent || !owners.isDisjoint(with:enabled))
    }
}

struct SourceBook: Codable {
    var feeds = [Feed]()
    var entries = [SourceEntry]()
    static func canonical(_ raw:String) -> String {
        let value = raw.trimmingCharacters(in:.whitespacesAndNewlines)
        guard var c = URLComponents(string:value), let host = c.host, !host.isEmpty,
              let scheme = c.scheme?.lowercased(), ["http","https"].contains(scheme),
              c.user == nil, c.password == nil else { return "" }
        c.host = host.lowercased()
        c.scheme = scheme
        if c.port == (scheme == "https" ? 443 : 80) { c.port = nil }
        c.fragment = nil
        while c.percentEncodedPath.hasSuffix("/") { c.percentEncodedPath.removeLast() }
        return c.url?.absoluteString ?? ""
    }

    init(oldSources:[VODSource] = [], oldURLs:[String] = []) {
        for url in oldURLs { _ = add(url,legacy:true) }
        merge(oldSources,origin:.legacy)
    }

    var enabled: Set<UUID> { Set(feeds.filter(\.enabled).map(\.id)) }
    var sources: [VODSource] {
        let active = enabled
        return entries.filter(\.visible).map { entry in
            var item = entry.source
            if !entry.available(active) { item.enabled = false }
            return item
        }
    }
    @discardableResult mutating func add(_ raw:String,legacy:Bool = false) -> UUID? {
        let value = Self.canonical(raw)
        guard !value.isEmpty || legacy else { return nil }
        let url = raw.trimmingCharacters(in:.whitespacesAndNewlines)
        if let found = feeds.first(where:{ $0.url == url || (!value.isEmpty && Self.canonical($0.url) == value) }) { return found.id }
        let id = UUID()
        feeds.append(Feed(id:id,url:url,name:URL(string:url)?.host ?? "旧版订阅",legacy:legacy))
        return id
    }

    enum Origin { case legacy, manual, server, feed(Feed) }
    mutating func merge(_ items:[VODSource],origin:Origin) {
        var index = Dictionary(uniqueKeysWithValues:entries.enumerated().map { ($0.element.id,$0.offset) })
        var keys = Set(entries.compactMap { $0.source.key })
        for var item in items {
            let url = Self.canonical(item.url)
            if url.isEmpty {
                guard case .legacy = origin else { continue }
            }
            let id = url.isEmpty ? item.url : url
            if index[id] == nil {
                if item.key?.isEmpty != false || keys.contains(item.key ?? "") { item.key = UUID().uuidString }
                keys.insert(item.key!)
                index[id] = entries.count
                entries.append(SourceEntry(source:item))
            }
            guard let i = index[id] else { continue }
            if item.isAdult == true { entries[i].source.isAdult = true }
            switch origin {
            case .manual:
                entries[i].manual = true
                entries[i].removed = false
            case .server: entries[i].server = true
            case .legacy:
                entries[i].legacy = true
                if item.enabled == false { entries[i].source.enabled = false }
            case .feed(let feed):
                guard !entries[i].removed, !entries[i].excluded.contains(Self.canonical(feed.url)) else { continue }
                if !entries[i].independent && entries[i].owners.isEmpty {
                    entries[i].source.name = item.name
                    entries[i].source.detail = item.detail
                }
                entries[i].owners.insert(feed.id)
            }
        }
    }

    mutating func sync(_ id:UUID,_ reply:SubscriptionReply) {
        guard let i = feeds.firstIndex(where:{ $0.id == id }) else { return }
        if let name = reply.name, !name.isEmpty { feeds[i].name = name }
        feeds[i].synced = Date()
        feeds[i].error = nil
        for j in entries.indices { entries[j].owners.remove(id) }
        let feed = feeds[i]
        merge(reply.sources,origin:.feed(feed))
    }

    // A scoped removal only revokes this feed. Global removal is explicit.
    mutating func remove(_ ids:Set<String>,from feed:Feed?) {
        for i in entries.indices where ids.contains(entries[i].id) {
            if let feed {
                entries[i].owners.remove(feed.id)
                entries[i].excluded.insert(Self.canonical(feed.url))
            } else {
                entries[i].owners.removeAll()
                entries[i].removed = true
                entries[i].manual = false
                entries[i].legacy = false
            }
        }
    }

    mutating func delete(_ id:UUID,selecting selected:Set<String>) {
        guard feeds.contains(where:{ $0.id == id }) else { return }
        for i in entries.indices where entries[i].owners.contains(id) {
            entries[i].owners.remove(id)
            if selected.contains(entries[i].id) {
                entries[i].legacy = false
            } else if entries[i].owners.isEmpty && !entries[i].independent {
                entries[i].manual = true
            }
        }
        feeds.removeAll { $0.id == id }
    }
}
