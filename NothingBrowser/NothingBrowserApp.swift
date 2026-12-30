import SwiftUI
import UIKit
import WebKit

@main
struct NothingBrowserApp: App {
    @StateObject private var store = BrowserStore()

    var body: some Scene {
        WindowGroup {
            ContentView(store: store)
                .preferredColorScheme(store.darkTheme ? .dark : .light)
        }
    }
}

struct ContentView: View {
    @ObservedObject var store: BrowserStore
    @State private var downloadedFile: URL?

    var body: some View {
        BrowserScreen(store: store, tab: store.activeTab)
            .id(store.activeTab.id)
            .onChange(of: store.downloadedFileURL) { _, newValue in
                if let newValue {
                    downloadedFile = newValue
                    store.downloadedFileURL = nil
                }
            }
            .sheet(isPresented: Binding(
                get: { downloadedFile != nil },
                set: { if !$0 { downloadedFile = nil } }
            )) {
                if let downloadedFile {
                    ShareSheet(items: [downloadedFile])
                        .presentationDetents([.medium, .large])
                }
            }
    }
}

// MARK: - Web view host

struct WebViewHost: UIViewRepresentable {
    let tab: BrowserTab
    let dark: Bool

    func makeUIView(context: Context) -> UIView {
        let container = UIView()
        container.backgroundColor = dark ? .black : .white
        attach(to: container)
        return container
    }

    func updateUIView(_ container: UIView, context: Context) {
        container.backgroundColor = dark ? .black : .white
        if tab.webView.superview !== container {
            attach(to: container)
        }
    }

    private func attach(to container: UIView) {
        tab.webView.removeFromSuperview()
        tab.webView.frame = container.bounds
        tab.webView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        container.addSubview(tab.webView)
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

// MARK: - Main screen

enum BrowserSheet: String, Identifiable {
    case tabs
    case menu
    case bookmarks
    case history
    case settings
    case find
    var id: String { rawValue }
}

struct BrowserScreen: View {
    @ObservedObject var store: BrowserStore
    @ObservedObject var tab: BrowserTab

    @State private var addressText = ""
    @FocusState private var addressFocused: Bool
    @State private var sheet: BrowserSheet?
    @State private var shareURL: URL?
    @State private var toast: String?

    private var theme: NTheme { store.theme }

    var body: some View {
        ZStack {
            theme.bg.ignoresSafeArea()

            VStack(spacing: 0) {
                ZStack {
                    WebViewHost(tab: tab, dark: store.darkTheme)
                        .opacity(tab.showingHome ? 0 : 1)

                    if tab.showingHome {
                        StartPage(store: store, tab: tab) {
                            addressText = ""
                            addressFocused = true
                        }
                    }

                    if let error = tab.errorMessage, !tab.showingHome {
                        errorOverlay(error)
                    }

                    if tab.isLoading, !tab.showingHome {
                        VStack {
                            GeometryReader { geo in
                                Rectangle()
                                    .fill(theme.red)
                                    .frame(width: geo.size.width * max(0.05, min(1, tab.progress)), height: 2)
                            }
                            .frame(height: 2)
                            Spacer()
                        }
                    }
                }

                if addressFocused {
                    suggestions
                }

                bottomBar
            }

            if let toast {
                VStack {
                    Spacer()
                    Text(toast)
                        .font(.system(size: 13, weight: .semibold, design: .monospaced))
                        .foregroundStyle(theme.bg)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                        .background(Capsule().fill(theme.text))
                        .padding(.bottom, 150)
                }
                .transition(.opacity)
                .allowsHitTesting(false)
            }
        }
        .onAppear { syncAddress() }
        .onChange(of: tab.url) { _, _ in
            if !addressFocused { syncAddress() }
        }
        .onChange(of: tab.showingHome) { _, _ in
            if !addressFocused { syncAddress() }
        }
        .onChange(of: addressFocused) { _, focused in
            if focused {
                addressText = tab.showingHome ? "" : (tab.url?.absoluteString ?? "")
            } else {
                syncAddress()
            }
        }
        .sheet(item: $sheet) { which in
            switch which {
            case .tabs:
                TabsSheet(store: store)
            case .menu:
                MenuSheet(
                    store: store,
                    tab: tab,
                    open: { next in
                        sheet = nil
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                            sheet = next
                        }
                    },
                    share: {
                        sheet = nil
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                            shareURL = tab.url
                        }
                    },
                    toast: showToast
                )
            case .bookmarks:
                BookmarksSheet(store: store) { sheet = nil }
            case .history:
                HistorySheet(store: store) { sheet = nil }
            case .settings:
                SettingsSheet(store: store, toast: showToast)
            case .find:
                FindSheet(tab: tab)
            }
        }
        .sheet(isPresented: Binding(
            get: { shareURL != nil },
            set: { if !$0 { shareURL = nil } }
        )) {
            if let shareURL {
                ShareSheet(items: [shareURL])
                    .presentationDetents([.medium, .large])
            }
        }
    }

    // MARK: Bottom bar

    private var bottomBar: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: tab.isPrivate ? "eye.slash.fill" : (tab.isSecure && !tab.showingHome ? "lock.fill" : "magnifyingglass"))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(tab.isPrivate ? theme.red : theme.muted)

                TextField(
                    tab.isPrivate ? "Приватный поиск или адрес" : "Поиск \(store.engine.name) или адрес",
                    text: $addressText
                )
                .focused($addressFocused)
                .font(.system(size: 15, design: .monospaced))
                .foregroundStyle(theme.text)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .keyboardType(.webSearch)
                .submitLabel(.go)
                .onSubmit {
                    store.loadInput(addressText)
                    addressFocused = false
                }

                if !tab.showingHome {
                    Button {
                        haptic(.light)
                        tab.reloadOrStop()
                    } label: {
                        Image(systemName: tab.isLoading ? "xmark" : "arrow.clockwise")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(theme.muted)
                            .frame(width: 30, height: 30)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            .frame(height: 50)
            .background(
                Capsule()
                    .fill(theme.surface)
                    .overlay(
                        Capsule().stroke(
                            addressFocused ? theme.red : theme.line,
                            lineWidth: addressFocused ? 1.5 : 1
                        )
                    )
            )

            HStack(spacing: 0) {
                toolbarButton("chevron.left", disabled: !tab.showingHome && !tab.canGoBack && tab.url == nil) {
                    tab.goBack()
                }
                toolbarButton("chevron.right", disabled: tab.showingHome || !tab.canGoForward) {
                    tab.goForward()
                }
                toolbarButton("house") {
                    tab.goHome()
                }
                Spacer()
                Button {
                    haptic(.light)
                    sheet = .tabs
                } label: {
                    ZStack {
                        RoundedRectangle(cornerRadius: 7)
                            .stroke(theme.text, lineWidth: 1.8)
                            .frame(width: 24, height: 24)
                        Text("\(store.tabs.count)")
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                            .foregroundStyle(theme.text)
                        if store.tabs.contains(where: { $0.isPrivate }) {
                            Circle()
                                .fill(theme.red)
                                .frame(width: 7, height: 7)
                                .offset(x: 12, y: -12)
                        }
                    }
                    .frame(width: 48, height: 44)
                }
                .buttonStyle(.plain)

                toolbarButton("ellipsis") {
                    sheet = .menu
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 10)
        .padding(.bottom, 6)
        .background(theme.bg)
    }

    private func toolbarButton(
        _ icon: String,
        disabled: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            haptic(.light)
            action()
        } label: {
            Image(systemName: icon)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(disabled ? theme.faint : theme.text)
                .frame(width: 48, height: 44)
        }
        .buttonStyle(.plain)
        .disabled(disabled)
    }

    // MARK: Suggestions

    private struct Suggestion: Identifiable {
        let title: String
        let urlString: String
        var id: String { urlString }
    }

    private var suggestionItems: [Suggestion] {
        let query = addressText.trimmingCharacters(in: .whitespaces).lowercased()
        guard query.count >= 1, query != tab.url?.absoluteString.lowercased() else {
            return []
        }
        var seen = Set<String>()
        var result: [Suggestion] = []
        for bookmark in store.bookmarks
        where bookmark.title.lowercased().contains(query)
            || bookmark.urlString.lowercased().contains(query) {
            if seen.insert(bookmark.urlString).inserted {
                result.append(Suggestion(title: bookmark.title, urlString: bookmark.urlString))
            }
        }
        for item in store.history
        where item.title.lowercased().contains(query)
            || item.urlString.lowercased().contains(query) {
            if seen.insert(item.urlString).inserted {
                result.append(Suggestion(title: item.title, urlString: item.urlString))
            }
            if result.count >= 5 { break }
        }
        return Array(result.prefix(5))
    }

    private var suggestions: some View {
        VStack(spacing: 0) {
            if !addressText.trimmingCharacters(in: .whitespaces).isEmpty {
                Button {
                    store.loadInput(addressText)
                    addressFocused = false
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(theme.red)
                        Text("Найти в \(store.engine.name): \(addressText)")
                            .font(.system(size: 14))
                            .foregroundStyle(theme.text)
                            .lineLimit(1)
                        Spacer()
                    }
                    .padding(.horizontal, 16)
                    .frame(height: 46)
                }
                .buttonStyle(.plain)
            }
            ForEach(suggestionItems) { item in
                Divider().overlay(theme.line)
                Button {
                    if let url = URL(string: item.urlString) {
                        tab.load(url)
                    }
                    addressFocused = false
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "clock.arrow.circlepath")
                            .foregroundStyle(theme.muted)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(item.title)
                                .font(.system(size: 14))
                                .foregroundStyle(theme.text)
                                .lineLimit(1)
                            Text(item.urlString)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(theme.muted)
                                .lineLimit(1)
                        }
                        Spacer()
                    }
                    .padding(.horizontal, 16)
                    .frame(height: 50)
                }
                .buttonStyle(.plain)
            }
        }
        .background(theme.surface)
    }

    // MARK: Error overlay

    private func errorOverlay(_ message: String) -> some View {
        ZStack {
            theme.bg
            DotTexture(theme: theme)
            VStack(spacing: 16) {
                FitDotText(text: "ERROR", maxWidth: 200, color: theme.red, dimColor: theme.faint.opacity(0.4))
                Text(message)
                    .font(.system(size: 14, design: .monospaced))
                    .foregroundStyle(theme.muted)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
                Button {
                    haptic()
                    tab.reloadOrStop()
                } label: {
                    Text("ПОВТОРИТЬ")
                        .font(.system(size: 13, weight: .bold, design: .monospaced))
                        .tracking(1.5)
                        .foregroundStyle(theme.onRed)
                        .padding(.horizontal, 26)
                        .frame(height: 48)
                        .background(Capsule().fill(theme.red))
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: Helpers

    private func syncAddress() {
        if tab.showingHome {
            addressText = ""
        } else {
            addressText = tab.host
        }
    }

    private func showToast(_ text: String) {
        withAnimation { toast = text }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
            withAnimation { toast = nil }
        }
    }
}

// MARK: - Start page

struct StartPage: View {
    @ObservedObject var store: BrowserStore
    @ObservedObject var tab: BrowserTab
    let focusSearch: () -> Void

    private var theme: NTheme { store.theme }

    var body: some View {
        ZStack {
            theme.bg
            DotTexture(theme: theme)

            ScrollView {
                VStack(spacing: 26) {
                    HStack {
                        TimelineView(.periodic(from: .now, by: 30)) { context in
                            DotText(
                                text: Self.timeString(context.date),
                                dot: 4,
                                color: theme.text,
                                dimColor: theme.faint.opacity(0.35)
                            )
                        }
                        Spacer()
                        if tab.isPrivate {
                            HStack(spacing: 6) {
                                Circle().fill(theme.red).frame(width: 7, height: 7)
                                Text("ПРИВАТНО")
                                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                                    .tracking(2)
                                    .foregroundStyle(theme.red)
                            }
                        }
                    }
                    .padding(.top, 18)

                    VStack(spacing: 10) {
                        GeometryReader { geo in
                            VStack(spacing: 8) {
                                FitDotText(
                                    text: "NOTHING",
                                    maxWidth: geo.size.width,
                                    color: theme.text,
                                    dimColor: theme.faint.opacity(0.35)
                                )
                                FitDotText(
                                    text: "BROWSER",
                                    maxWidth: geo.size.width,
                                    color: theme.red,
                                    dimColor: theme.faint.opacity(0.35)
                                )
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .frame(height: 128)

                        Text(tab.isPrivate
                             ? "Эта вкладка не пишет историю и не сохраняет данные сайтов."
                             : "Поиск \(store.engine.name). Ничего лишнего.")
                            .font(.system(size: 13, design: .monospaced))
                            .foregroundStyle(theme.muted)
                            .multilineTextAlignment(.center)
                    }

                    Button {
                        haptic(.light)
                        focusSearch()
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "magnifyingglass")
                                .foregroundStyle(theme.red)
                            Text("Поиск \(store.engine.name) или адрес")
                                .font(.system(size: 15, design: .monospaced))
                                .foregroundStyle(theme.muted)
                            Spacer()
                            Circle().fill(theme.red).frame(width: 8, height: 8)
                        }
                        .padding(.horizontal, 18)
                        .frame(height: 56)
                        .background(
                            Capsule()
                                .fill(theme.surface)
                                .overlay(Capsule().stroke(theme.line, lineWidth: 1))
                        )
                    }
                    .buttonStyle(.plain)

                    VStack(alignment: .leading, spacing: 14) {
                        SectionLabel(text: "Быстрый доступ", theme: theme)
                        LazyVGrid(
                            columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: 4),
                            spacing: 18
                        ) {
                            ForEach(defaultShortcuts) { shortcut in
                                Button {
                                    haptic(.light)
                                    tab.load(shortcut.url)
                                } label: {
                                    VStack(spacing: 8) {
                                        ZStack {
                                            Circle()
                                                .fill(theme.surface)
                                                .overlay(Circle().stroke(theme.line, lineWidth: 1))
                                                .frame(width: 60, height: 60)
                                            Text(shortcut.letter)
                                                .font(.system(size: 24, weight: .bold, design: .monospaced))
                                                .foregroundStyle(theme.text)
                                            if shortcut.name == "Google" {
                                                Circle()
                                                    .fill(theme.red)
                                                    .frame(width: 9, height: 9)
                                                    .offset(x: 21, y: -21)
                                            }
                                        }
                                        Text(shortcut.name)
                                            .font(.system(size: 11, design: .monospaced))
                                            .foregroundStyle(theme.muted)
                                            .lineLimit(1)
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    if !store.bookmarks.isEmpty {
                        VStack(alignment: .leading, spacing: 14) {
                            SectionLabel(text: "Закладки", theme: theme)
                            LazyVGrid(
                                columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 2),
                                spacing: 12
                            ) {
                                ForEach(Array(store.bookmarks.prefix(6))) { bookmark in
                                    Button {
                                        haptic(.light)
                                        if let url = bookmark.url {
                                            tab.load(url)
                                        }
                                    } label: {
                                        HStack(spacing: 10) {
                                            Image(systemName: "bookmark.fill")
                                                .font(.system(size: 13))
                                                .foregroundStyle(theme.red)
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(bookmark.title)
                                                    .font(.system(size: 13, weight: .semibold))
                                                    .foregroundStyle(theme.text)
                                                    .lineLimit(1)
                                                Text(bookmark.host)
                                                    .font(.system(size: 11, design: .monospaced))
                                                    .foregroundStyle(theme.muted)
                                                    .lineLimit(1)
                                            }
                                            Spacer(minLength: 0)
                                        }
                                        .padding(.horizontal, 14)
                                        .frame(height: 56)
                                        .background(
                                            RoundedRectangle(cornerRadius: 18)
                                                .fill(theme.surface)
                                                .overlay(
                                                    RoundedRectangle(cornerRadius: 18)
                                                        .stroke(theme.line, lineWidth: 1)
                                                )
                                        )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }

                    Spacer(minLength: 20)
                }
                .padding(.horizontal, 20)
            }
        }
    }

    private static func timeString(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }
}
