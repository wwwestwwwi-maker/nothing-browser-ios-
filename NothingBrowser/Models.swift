import Foundation
import SwiftUI
import WebKit

// MARK: - Search engines

enum SearchEngine: String, CaseIterable, Identifiable {
    case google
    case duckduckgo
    case bing
    case yandex

    var id: String { rawValue }

    var name: String {
        switch self {
        case .google: return "Google"
        case .duckduckgo: return "DuckDuckGo"
        case .bing: return "Bing"
        case .yandex: return "Яндекс"
        }
    }

    func searchURL(for query: String) -> URL {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&+=?#")
        let q = query.addingPercentEncoding(withAllowedCharacters: allowed) ?? query
        let base: String
        switch self {
        case .google: base = "https://www.google.com/search?q="
        case .duckduckgo: base = "https://duckduckgo.com/?q="
        case .bing: base = "https://www.bing.com/search?q="
        case .yandex: base = "https://yandex.ru/search/?text="
        }
        return URL(string: base + q) ?? URL(string: "https://www.google.com")!
    }
}

// MARK: - Bookmarks & history

struct Bookmark: Codable, Identifiable, Equatable {
    var id = UUID()
    var title: String
    var urlString: String
    var date = Date()

    var url: URL? { URL(string: urlString) }
    var host: String { url?.host ?? urlString }
}

struct HistoryItem: Codable, Identifiable, Equatable {
    var id = UUID()
    var title: String
    var urlString: String
    var date = Date()

    var url: URL? { URL(string: urlString) }
    var host: String { url?.host ?? urlString }
}

struct Shortcut: Identifiable {
    let name: String
    let urlString: String
    var id: String { urlString }
    var url: URL { URL(string: urlString)! }
    var letter: String { String(name.prefix(1)) }
}

let defaultShortcuts: [Shortcut] = [
    Shortcut(name: "Google", urlString: "https://www.google.com"),
    Shortcut(name: "YouTube", urlString: "https://www.youtube.com"),
    Shortcut(name: "Wikipedia", urlString: "https://ru.wikipedia.org"),
    Shortcut(name: "GitHub", urlString: "https://github.com"),
    Shortcut(name: "Reddit", urlString: "https://www.reddit.com"),
    Shortcut(name: "Habr", urlString: "https://habr.com"),
    Shortcut(name: "Telegram", urlString: "https://web.telegram.org"),
    Shortcut(name: "VK", urlString: "https://vk.com"),
]

// MARK: - Store

final class BrowserStore: ObservableObject {
    @Published var tabs: [BrowserTab] = []
    @Published var activeTabID: UUID?
    @Published var bookmarks: [Bookmark] = []
    @Published var history: [HistoryItem] = []

    @Published var engine: SearchEngine = .google {
        didSet { UserDefaults.standard.set(engine.rawValue, forKey: "nb.engine") }
    }
    @Published var darkTheme: Bool = true {
        didSet { UserDefaults.standard.set(darkTheme, forKey: "nb.dark") }
    }
    @Published var desktopMode: Bool = false {
        didSet {
            UserDefaults.standard.set(desktopMode, forKey: "nb.desktop")
            applyUserAgent()
        }
    }

    var theme: NTheme { NTheme(dark: darkTheme) }

    var activeTab: BrowserTab {
        if let id = activeTabID, let tab = tabs.first(where: { $0.id == id }) {
            return tab
        }
        return tabs[0]
    }

    static let desktopUA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.4 Safari/605.1.15"

    init() {
        let defaults = UserDefaults.standard
        if let raw = defaults.string(forKey: "nb.engine"),
           let saved = SearchEngine(rawValue: raw) {
            engine = saved
        }
        if defaults.object(forKey: "nb.dark") != nil {
            darkTheme = defaults.bool(forKey: "nb.dark")
        }
        desktopMode = defaults.bool(forKey: "nb.desktop")

        bookmarks = Self.load([Bookmark].self, key: "nb.bookmarks") ?? []
        history = Self.load([HistoryItem].self, key: "nb.history") ?? []

        let first = makeTab(isPrivate: false)
        tabs = [first]
        activeTabID = first.id
    }

    // MARK: Tabs

    private func makeTab(isPrivate: Bool) -> BrowserTab {
        let tab = BrowserTab(isPrivate: isPrivate)
        tab.onNewTab = { [weak self] url in
            self?.openInNewTab(url: url, isPrivate: isPrivate)
        }
        tab.onPageFinished = { [weak self] finishedTab in
            self?.recordHistory(for: finishedTab)
        }
        tab.onDownload = { [weak self] fileURL in
            self?.downloadedFileURL = fileURL
        }
        if desktopMode {
            tab.webView.customUserAgent = Self.desktopUA
        }
        return tab
    }

    /// Set when a download finishes; the UI presents a share sheet for it.
    @Published var downloadedFileURL: URL?

    @discardableResult
    func newTab(isPrivate: Bool = false) -> BrowserTab {
        activeTab.captureSnapshot()
        let tab = makeTab(isPrivate: isPrivate)
        tabs.append(tab)
        activeTabID = tab.id
        return tab
    }

    func openInNewTab(url: URL, isPrivate: Bool = false) {
        let tab = newTab(isPrivate: isPrivate)
        tab.load(url)
    }

    func select(_ tab: BrowserTab) {
        if tab.id != activeTabID {
            activeTab.captureSnapshot()
        }
        activeTabID = tab.id
    }

    func close(_ tab: BrowserTab) {
        guard let index = tabs.firstIndex(where: { $0.id == tab.id }) else { return }
        tab.webView.stopLoading()
        tabs.remove(at: index)
        if tabs.isEmpty {
            let fresh = makeTab(isPrivate: false)
            tabs = [fresh]
            activeTabID = fresh.id
        } else if activeTabID == tab.id {
            let next = tabs[min(index, tabs.count - 1)]
            activeTabID = next.id
        }
    }

    func closeAllTabs() {
        for tab in tabs { tab.webView.stopLoading() }
        let fresh = makeTab(isPrivate: false)
        tabs = [fresh]
        activeTabID = fresh.id
    }

    // MARK: Navigation input

    /// Turns typed text into a URL: a real address stays an address,
    /// anything else becomes a search in the chosen engine (Google default).
    func resolve(_ input: String) -> URL? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }

        if text.contains("://"), let url = URL(string: text) {
            return url
        }
        let looksLikeHost = !text.contains(" ")
            && (text.contains(".") || text.hasPrefix("localhost"))
            && !text.hasPrefix(".")
        if looksLikeHost, let url = URL(string: "https://" + text) {
            return url
        }
        return engine.searchURL(for: text)
    }

    func loadInput(_ input: String) {
        guard let url = resolve(input) else { return }
        activeTab.load(url)
    }

    // MARK: Bookmarks

    func isBookmarked(_ url: URL?) -> Bool {
        guard let url else { return false }
        return bookmarks.contains { $0.urlString == url.absoluteString }
    }

    /// Returns true if the bookmark was added, false if removed.
    @discardableResult
    func toggleBookmark(title: String, url: URL) -> Bool {
        if let index = bookmarks.firstIndex(where: { $0.urlString == url.absoluteString }) {
            bookmarks.remove(at: index)
            saveBookmarks()
            return false
        }
        let name = title.isEmpty ? (url.host ?? url.absoluteString) : title
        bookmarks.insert(Bookmark(title: name, urlString: url.absoluteString), at: 0)
        saveBookmarks()
        return true
    }

    func deleteBookmarks(at offsets: IndexSet) {
        bookmarks.remove(atOffsets: offsets)
        saveBookmarks()
    }

    private func saveBookmarks() {
        Self.save(bookmarks, key: "nb.bookmarks")
    }

    // MARK: History

    private func recordHistory(for tab: BrowserTab) {
        guard !tab.isPrivate,
              let url = tab.url,
              let scheme = url.scheme,
              scheme == "http" || scheme == "https" else { return }
        let title = tab.title.isEmpty ? (url.host ?? url.absoluteString) : tab.title
        if let last = history.first, last.urlString == url.absoluteString {
            history[0].title = title
            history[0].date = Date()
        } else {
            history.insert(HistoryItem(title: title, urlString: url.absoluteString), at: 0)
        }
        if history.count > 500 {
            history = Array(history.prefix(500))
        }
        Self.save(history, key: "nb.history")
    }

    func deleteHistory(at offsets: IndexSet) {
        history.remove(atOffsets: offsets)
        Self.save(history, key: "nb.history")
    }

    func clearHistory() {
        history = []
        Self.save(history, key: "nb.history")
    }

    func clearWebsiteData(completion: @escaping () -> Void) {
        let types = WKWebsiteDataStore.allWebsiteDataTypes()
        WKWebsiteDataStore.default().removeData(
            ofTypes: types,
            modifiedSince: .distantPast
        ) {
            DispatchQueue.main.async { completion() }
        }
    }

    // MARK: Settings helpers

    private func applyUserAgent() {
        for tab in tabs {
            tab.webView.customUserAgent = desktopMode ? Self.desktopUA : nil
            if !tab.showingHome, tab.url != nil {
                tab.webView.reload()
            }
        }
    }

    // MARK: Persistence

    private static func load<T: Decodable>(_ type: T.Type, key: String) -> T? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    private static func save<T: Encodable>(_ value: T, key: String) {
        if let data = try? JSONEncoder().encode(value) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}
