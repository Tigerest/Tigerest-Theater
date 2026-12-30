import AppleCore
import Foundation

/// The works of the whole server by name: what the server finds and what the list of titles on the device finds, in a
/// row for each kind, so that one press down reaches the next kind however many works the first one has. As
/// SearchScreen.kt of the Android television edition.
@MainActor final class TVSearch: ObservableObject {
    enum Kind: String, CaseIterable {
        case series = "剧集", movie = "电影", set = "合集", video = "视频", episode = "单集"
        var types: [String] { switch self { case .series: ["Series"]; case .movie: ["Movie"]; case .set: ["BoxSet"]; case .video: ["Video", "MusicVideo"]; case .episode: ["Episode"] } }
        var wide: Bool { self == .episode || self == .video }
        static func of(_ item: JSONValue) -> Kind? { allCases.first { $0.types.contains(item["Type"].string ?? "") } }
    }
    struct Row: Identifiable { let kind: Kind; var items: [JSONValue]; var id: String { kind.rawValue } }
    typealias Read = @Sendable (_ term: String, _ types: String, _ start: Int, _ limit: Int) async throws -> EmbyItemPage
    /// One request of a search, read page by page: the works, or the episodes.
    private struct Source { let types: String, limit: Int; var received = 0, more = false, reading = false }
    static let most = 8

    /// What is in the field; it is searched for once nothing was typed for a moment.
    @Published var text = "" { didSet { if text != oldValue { typed() } } }
    /// What the rows are about.
    @Published private(set) var term = ""
    @Published private(set) var rows: [Row] = []
    @Published private(set) var asking = false
    @Published private(set) var problem: String?
    @Published private(set) var recent: [String]
    /// The focus goes to the first result once there is one: the viewer has finished typing.
    @Published private(set) var wantsResults = false
    /// The list of titles on the device is still being read: pinyin and the middle of a title find nothing yet.
    @Published private(set) var preparing: Bool
    /// The work the focus was on last, to return to.
    var pointed: String?

    private let read: Read
    private let keep: ([String]) -> Void
    private var works = Source(types: "Series,Movie,BoxSet,Video,MusicVideo", limit: 100), episodes = Source(types: "Episode", limit: 40)
    private typealias Place = ReferenceWritableKeyPath<TVSearch, Source>
    private var searching: Task<Void, Never>?
    private var generation = UUID()
    /// The text a search is waiting or under way for, and whether what was found for `term` is all there, the episodes too.
    private var sought: String?, whole = true

    init(recent: [String], preparing: Bool = false, keep: @escaping ([String]) -> Void, read: @escaping Read) { self.recent = recent; self.preparing = preparing; self.keep = keep; self.read = read }
    /// The list is there: what was looked for without it is looked for once more, and what that adds joins the rows.
    func titlesCame() {
        guard preparing else { return }
        preparing = false
        if !term.isEmpty, sought == nil, problem == nil { let id = generation; Task { await self.complete(id) } }
    }
    private func complete(_ id: UUID) async {
        guard let page = try? await read(term, works.types, 0, works.limit), generation == id else { return }
        add(page.items)
    }

    private static func clean(_ text: String) -> String { String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(100)) }
    private func typed() {
        let next = Self.clean(text)
        guard next != term || problem != nil else { return stay() }
        wantsResults = false
        start(next, after: .milliseconds(350))
    }
    /// The field says again what the rows are about: a search under way for another text is not to replace them.
    private func stay() {
        guard let sought, sought != term else { return }
        guard whole else { return start(term, after: .zero) }
        searching?.cancel(); self.sought = nil; generation = UUID(); asking = false
    }
    /// 完成 on the keyboard.
    func submit() {
        let next = Self.clean(text)
        guard !next.isEmpty else { return }
        remember(next); wantsResults = true
        if next != term || problem != nil { start(next, after: .zero) } else { stay() }
    }
    func again() { start(Self.clean(text), after: .zero) }
    /// One of the searches before.
    func pick(_ earlier: String) { text = earlier; submit() }
    func arrived() { wantsResults = false }

    private func start(_ next: String, after delay: Duration) {
        searching?.cancel(); generation = UUID()
        let id = generation
        sought = next.isEmpty ? nil : next
        guard !next.isEmpty else { whole = true; term = ""; rows = []; asking = false; problem = nil; pointed = nil; return }
        searching = Task { [weak self] in
            if delay > .zero { try? await Task.sleep(for: delay) }
            guard !Task.isCancelled else { return }
            await self?.search(next, id)
        }
    }
    private func search(_ next: String, _ id: UUID) async {
        asking = true; problem = nil
        let early = preparing
        let read = read, works = works, episodes = episodes
        // The episodes are the smaller help: without them the works show all the same, and slow ones come after.
        let late = Task { try? await read(next, episodes.types, 0, episodes.limit) }
        do {
            let found = try await read(next, works.types, 0, works.limit)
            guard generation == id else { late.cancel(); return }
            term = next; rows = []; pointed = nil; whole = false
            self.works.received = 0; self.works.more = false; self.episodes.received = 0; self.episodes.more = false
            took(found, \.works); add(found.items)
            let more = await late.value
            guard generation == id else { return }
            if let more { took(more, \.episodes); add(more.items) }
            if early, !preparing { await complete(id); guard generation == id else { return } }
        } catch {
            late.cancel()
            guard generation == id else { return }
            term = next; rows = []; problem = error.localizedDescription
        }
        asking = false; whole = true; sought = nil
    }
    private func took(_ page: EmbyItemPage, _ place: Place) {
        self[keyPath: place].received += page.items.count
        let source = self[keyPath: place]
        self[keyPath: place].more = !page.items.isEmpty && (page.totalRecordCount.map { source.received < $0 } ?? (page.items.count >= source.limit))
    }
    /// More of the same search; a kind that was not there gets its row.
    private func add(_ items: [JSONValue]) {
        var held = Dictionary(uniqueKeysWithValues: rows.map { ($0.kind, $0.items) })
        for item in items {
            guard let kind = Kind.of(item), let id = item["Id"].string, held[kind]?.contains(where: { $0["Id"].string == id }) != true else { continue }
            held[kind, default: []].append(item)
        }
        rows = Kind.allCases.compactMap { kind in held[kind].map { Row(kind: kind, items: $0) } }
    }
    /// The end of a row is near.
    func readMore(_ kind: Kind) {
        let place: Place = kind == .episode ? \.episodes : \.works, source = self[keyPath: place]
        guard source.more, !source.reading, !asking else { return }
        self[keyPath: place].reading = true
        let id = generation, term = term, read = read
        Task { [weak self] in
            let page = try? await read(term, source.types, source.received, source.limit)
            guard let self else { return }
            self[keyPath: place].reading = false
            if generation == id, let page { took(page, place); add(page.items) }
        }
    }

    /// nil forgets all of them.
    func remember(_ term: String?) {
        if let term { recent = Array(([term] + recent.filter { $0 != term }).prefix(Self.most)) } else { recent = [] }
        keep(recent)
    }
    /// Something was watched or marked.
    func change(_ updated: (JSONValue) -> JSONValue) { for index in rows.indices { rows[index].items = rows[index].items.map(updated) } }
}
