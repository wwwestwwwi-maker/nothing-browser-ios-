import SwiftUI

// MARK: - Shared sheet chrome

struct SheetHeader: View {
    let title: String
    let theme: NTheme
    var body: some View {
        HStack(spacing: 8) {
            Circle().fill(theme.red).frame(width: 8, height: 8)
            Text(title.uppercased())
                .font(.system(size: 15, weight: .bold, design: .monospaced))
                .tracking(2.5)
                .foregroundStyle(theme.text)
            Spacer()
        }
    }
}

struct MenuRow: View {
    let icon: String
    let title: String
    var subtitle: String? = nil
    var red: Bool = false
    var disabled: Bool = false
    let theme: NTheme
    let action: () -> Void

    var body: some View {
        Button {
            haptic(.light)
            action()
        } label: {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(disabled ? theme.faint : (red ? theme.red : theme.text))
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(theme.surface2))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(disabled ? theme.faint : theme.text)
                    if let subtitle {
                        Text(subtitle)
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(theme.muted)
                            .lineLimit(1)
                    }
                }
                Spacer()
            }
            .padding(.vertical, 5)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
    }
}

// MARK: - Menu

struct MenuSheet: View {
    @ObservedObject var store: BrowserStore
    @ObservedObject var tab: BrowserTab
    let open: (BrowserSheet) -> Void
    let share: () -> Void
    let toast: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    private var theme: NTheme { store.theme }
    private var bookmarked: Bool { store.isBookmarked(tab.url) }

    var body: some View {
        ZStack {
            theme.bg.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    SheetHeader(title: "Меню", theme: theme)
                        .padding(.bottom, 12)

                    MenuRow(icon: "plus", title: "Новая вкладка", theme: theme) {
                        store.newTab()
                        dismiss()
                    }
                    MenuRow(
                        icon: "eye.slash",
                        title: "Приватная вкладка",
                        subtitle: "Без истории и данных сайтов",
                        red: true,
                        theme: theme
                    ) {
                        store.newTab(isPrivate: true)
                        dismiss()
                    }
                    MenuRow(
                        icon: bookmarked ? "bookmark.fill" : "bookmark",
                        title: bookmarked ? "Убрать закладку" : "Добавить закладку",
                        subtitle: tab.showingHome ? nil : tab.host,
                        disabled: tab.showingHome || tab.url == nil,
                        theme: theme
                    ) {
                        if let url = tab.url {
                            let added = store.toggleBookmark(title: tab.title, url: url)
                            toast(added ? "Закладка добавлена" : "Закладка убрана")
                        }
                        dismiss()
                    }
                    MenuRow(icon: "bookmark.circle", title: "Закладки", theme: theme) {
                        open(.bookmarks)
                    }
                    MenuRow(icon: "clock.arrow.circlepath", title: "История", theme: theme) {
                        open(.history)
                    }
                    MenuRow(
                        icon: "square.and.arrow.up",
                        title: "Поделиться",
                        disabled: tab.showingHome || tab.url == nil,
                        theme: theme
                    ) {
                        share()
                    }
                    MenuRow(
                        icon: "doc.text.magnifyingglass",
                        title: "Найти на странице",
                        disabled: tab.showingHome,
                        theme: theme
                    ) {
                        open(.find)
                    }

                    HStack(spacing: 14) {
                        Image(systemName: "desktopcomputer")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(theme.text)
                            .frame(width: 40, height: 40)
                            .background(Circle().fill(theme.surface2))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Версия для компьютера")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(theme.text)
                            Text("Сайты как на Mac")
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(theme.muted)
                        }
                        Spacer()
                        NToggle(isOn: $store.desktopMode, theme: theme)
                    }
                    .padding(.vertical, 5)

                    MenuRow(icon: "gearshape", title: "Настройки", theme: theme) {
                        open(.settings)
                    }

                    Spacer(minLength: 16)
                }
                .padding(20)
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}

// MARK: - Tabs

struct TabsSheet: View {
    @ObservedObject var store: BrowserStore
    @Environment(\.dismiss) private var dismiss

    private var theme: NTheme { store.theme }

    var body: some View {
        ZStack {
            theme.bg.ignoresSafeArea()
            VStack(spacing: 16) {
                SheetHeader(title: "Вкладки · \(store.tabs.count)", theme: theme)

                ScrollView {
                    LazyVGrid(
                        columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)],
                        spacing: 14
                    ) {
                        ForEach(store.tabs) { tab in
                            TabCard(
                                store: store,
                                tab: tab,
                                isActive: tab.id == store.activeTabID,
                                select: {
                                    store.select(tab)
                                    dismiss()
                                },
                                close: {
                                    haptic(.light)
                                    store.close(tab)
                                }
                            )
                        }
                    }
                }

                HStack(spacing: 12) {
                    Button {
                        haptic()
                        store.newTab()
                        dismiss()
                    } label: {
                        Label("Вкладка", systemImage: "plus")
                            .font(.system(size: 14, weight: .bold, design: .monospaced))
                            .foregroundStyle(theme.bg)
                            .frame(maxWidth: .infinity)
                            .frame(height: 52)
                            .background(Capsule().fill(theme.text))
                    }
                    .buttonStyle(.plain)

                    Button {
                        haptic()
                        store.newTab(isPrivate: true)
                        dismiss()
                    } label: {
                        Label("Приватная", systemImage: "eye.slash")
                            .font(.system(size: 14, weight: .bold, design: .monospaced))
                            .foregroundStyle(theme.onRed)
                            .frame(maxWidth: .infinity)
                            .frame(height: 52)
                            .background(Capsule().fill(theme.red))
                    }
                    .buttonStyle(.plain)
                }

                if store.tabs.count > 1 {
                    Button {
                        haptic()
                        store.closeAllTabs()
                        dismiss()
                    } label: {
                        Text("ЗАКРЫТЬ ВСЕ")
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                            .tracking(2)
                            .foregroundStyle(theme.muted)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(20)
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }
}

struct TabCard: View {
    @ObservedObject var store: BrowserStore
    @ObservedObject var tab: BrowserTab
    let isActive: Bool
    let select: () -> Void
    let close: () -> Void

    private var theme: NTheme { store.theme }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                if tab.isPrivate {
                    Image(systemName: "eye.slash.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(theme.red)
                }
                Text(tab.displayTitle)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(theme.text)
                    .lineLimit(1)
                Spacer(minLength: 0)
                Button(action: close) {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(theme.muted)
                        .frame(width: 26, height: 26)
                        .background(Circle().fill(theme.surface2))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            ZStack {
                theme.surface2
                if let snapshot = tab.snapshot, !tab.showingHome {
                    Image(uiImage: snapshot)
                        .resizable()
                        .scaledToFill()
                } else {
                    VStack(spacing: 8) {
                        DotText(
                            text: tab.isPrivate ? "PRIVATE" : "NOTHING",
                            dot: 3,
                            color: tab.isPrivate ? theme.red : theme.muted,
                            dimColor: theme.faint.opacity(0.4)
                        )
                        if !tab.host.isEmpty, !tab.showingHome {
                            Text(tab.host)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(theme.muted)
                                .lineLimit(1)
                        }
                    }
                    .padding(10)
                }
            }
            .frame(height: 150)
            .clipped()
        }
        .background(theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 20))
        .overlay(
            RoundedRectangle(cornerRadius: 20)
                .stroke(isActive ? theme.red : theme.line, lineWidth: isActive ? 2 : 1)
        )
        .contentShape(RoundedRectangle(cornerRadius: 20))
        .onTapGesture {
            haptic(.light)
            select()
        }
    }
}

// MARK: - Bookmarks

struct BookmarksSheet: View {
    @ObservedObject var store: BrowserStore
    let close: () -> Void

    private var theme: NTheme { store.theme }

    var body: some View {
        ZStack {
            theme.bg.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 16) {
                SheetHeader(title: "Закладки", theme: theme)
                    .padding(.horizontal, 20)
                    .padding(.top, 20)

                if store.bookmarks.isEmpty {
                    emptyState(
                        icon: "bookmark",
                        text: "Пока пусто. Открой сайт и добавь его через меню «…»."
                    )
                } else {
                    List {
                        ForEach(store.bookmarks) { bookmark in
                            Button {
                                if let url = bookmark.url {
                                    store.activeTab.load(url)
                                }
                                close()
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "bookmark.fill")
                                        .foregroundStyle(theme.red)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(bookmark.title)
                                            .font(.system(size: 15, weight: .medium))
                                            .foregroundStyle(theme.text)
                                            .lineLimit(1)
                                        Text(bookmark.host)
                                            .font(.system(size: 12, design: .monospaced))
                                            .foregroundStyle(theme.muted)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                }
                            }
                            .buttonStyle(.plain)
                            .listRowBackground(theme.bg)
                        }
                        .onDelete { store.deleteBookmarks(at: $0) }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func emptyState(icon: String, text: String) -> some View {
        VStack(spacing: 14) {
            Spacer()
            Image(systemName: icon)
                .font(.system(size: 34))
                .foregroundStyle(theme.faint)
            Text(text)
                .font(.system(size: 14, design: .monospaced))
                .foregroundStyle(theme.muted)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 36)
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - History

struct HistorySheet: View {
    @ObservedObject var store: BrowserStore
    let close: () -> Void

    private var theme: NTheme { store.theme }

    var body: some View {
        ZStack {
            theme.bg.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    SheetHeader(title: "История", theme: theme)
                    if !store.history.isEmpty {
                        Button {
                            haptic()
                            store.clearHistory()
                        } label: {
                            Text("ОЧИСТИТЬ")
                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                                .tracking(1.5)
                                .foregroundStyle(theme.red)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 20)

                if store.history.isEmpty {
                    VStack(spacing: 14) {
                        Spacer()
                        Image(systemName: "clock.arrow.circlepath")
                            .font(.system(size: 34))
                            .foregroundStyle(theme.faint)
                        Text("История пуста. Приватные вкладки сюда не пишутся.")
                            .font(.system(size: 14, design: .monospaced))
                            .foregroundStyle(theme.muted)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 36)
                        Spacer()
                    }
                    .frame(maxWidth: .infinity)
                } else {
                    List {
                        ForEach(store.history) { item in
                            Button {
                                if let url = item.url {
                                    store.activeTab.load(url)
                                }
                                close()
                            } label: {
                                HStack(spacing: 12) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.title)
                                            .font(.system(size: 15, weight: .medium))
                                            .foregroundStyle(theme.text)
                                            .lineLimit(1)
                                        Text(item.host)
                                            .font(.system(size: 12, design: .monospaced))
                                            .foregroundStyle(theme.muted)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                    Text(item.date, format: .dateTime.day().month().hour().minute())
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundStyle(theme.faint)
                                }
                            }
                            .buttonStyle(.plain)
                            .listRowBackground(theme.bg)
                        }
                        .onDelete { store.deleteHistory(at: $0) }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}

// MARK: - Settings

struct SettingsSheet: View {
    @ObservedObject var store: BrowserStore
    let toast: (String) -> Void

    private var theme: NTheme { store.theme }

    var body: some View {
        ZStack {
            theme.bg.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    SheetHeader(title: "Настройки", theme: theme)

                    VStack(alignment: .leading, spacing: 12) {
                        SectionLabel(text: "Поисковая система", theme: theme)
                        ForEach(SearchEngine.allCases) { engine in
                            Button {
                                haptic(.light)
                                store.engine = engine
                            } label: {
                                HStack(spacing: 12) {
                                    Circle()
                                        .fill(store.engine == engine ? theme.red : theme.surface2)
                                        .frame(width: 22, height: 22)
                                        .overlay {
                                            if store.engine == engine {
                                                Circle().fill(Color.white).frame(width: 8, height: 8)
                                            }
                                        }
                                    Text(engine.name)
                                        .font(.system(size: 15, weight: .medium))
                                        .foregroundStyle(theme.text)
                                    Spacer()
                                    if engine == .google {
                                        Text("ПО УМОЛЧАНИЮ")
                                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                                            .tracking(1.5)
                                            .foregroundStyle(theme.muted)
                                    }
                                }
                                .padding(.horizontal, 16)
                                .frame(height: 52)
                                .background(
                                    RoundedRectangle(cornerRadius: 16)
                                        .fill(theme.surface)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 16)
                                                .stroke(
                                                    store.engine == engine ? theme.red : theme.line,
                                                    lineWidth: store.engine == engine ? 1.5 : 1
                                                )
                                        )
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        SectionLabel(text: "Внешний вид", theme: theme)
                        toggleRow(
                            icon: "moon.fill",
                            title: "Тёмная тема",
                            subtitle: "Чёрный Nothing UI",
                            isOn: $store.darkTheme
                        )
                        toggleRow(
                            icon: "desktopcomputer",
                            title: "Версия для компьютера",
                            subtitle: "Сайты как на Mac",
                            isOn: $store.desktopMode
                        )
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        SectionLabel(text: "Данные", theme: theme)
                        MenuRow(
                            icon: "clock.arrow.circlepath",
                            title: "Очистить историю",
                            subtitle: "Записей: \(store.history.count)",
                            red: true,
                            theme: theme
                        ) {
                            store.clearHistory()
                            toast("История очищена")
                        }
                        MenuRow(
                            icon: "trash",
                            title: "Очистить данные сайтов",
                            subtitle: "Cookies, кэш и хранилища",
                            red: true,
                            theme: theme
                        ) {
                            store.clearWebsiteData {
                                toast("Данные сайтов очищены")
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        SectionLabel(text: "О приложении", theme: theme)
                        Text("Nothing Browser 1.0.0")
                            .font(.system(size: 14, weight: .semibold, design: .monospaced))
                            .foregroundStyle(theme.text)
                        Text("Поиск Google, интерфейс Nothing UI. Движок — системный WebKit: на iOS Apple не разрешает сторонние движки, Chrome для iOS устроен так же.")
                            .font(.system(size: 13))
                            .foregroundStyle(theme.muted)
                    }

                    Spacer(minLength: 16)
                }
                .padding(20)
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private func toggleRow(
        icon: String,
        title: String,
        subtitle: String,
        isOn: Binding<Bool>
    ) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(theme.text)
                .frame(width: 40, height: 40)
                .background(Circle().fill(theme.surface2))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(theme.text)
                Text(subtitle)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(theme.muted)
            }
            Spacer()
            NToggle(isOn: isOn, theme: theme)
        }
        .padding(.horizontal, 16)
        .frame(height: 64)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(theme.surface)
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(theme.line, lineWidth: 1))
        )
    }
}

// MARK: - Find in page

struct FindSheet: View {
    @ObservedObject var tab: BrowserTab
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 16) {
            HStack(spacing: 10) {
                Image(systemName: "doc.text.magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Найти на странице", text: $text)
                    .focused($focused)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .onSubmit { tab.findInPage(text) }
                Button("Далее") {
                    tab.findInPage(text)
                }
                .disabled(text.isEmpty)
                Button("Готово") {
                    dismiss()
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            Spacer()
        }
        .presentationDetents([.height(140)])
        .presentationDragIndicator(.visible)
        .onAppear { focused = true }
    }
}
