import SwiftUI

enum JKDirectorySection: String, CaseIterable, Identifiable {
    case recientes = "Recientes"
    case populares = "Populares"
    case emision = "En emisión"
    case latino = "Audio Latino"
    case peliculas = "Películas"
    case horario = "Horario"

    var id: String { rawValue }

    var catalogCategory: JKCatalogCategory? {
        switch self {
        case .recientes: return .recientes
        case .populares: return .populares
        case .emision: return .emision
        case .latino: return .latino
        case .peliculas: return .peliculas
        case .horario: return nil
        }
    }
}

private struct JKAnimeGridSection: View {
    let items: [JKAnimeSummary]
    let hasMore: Bool
    let isLoadingMore: Bool
    let nextPage: Int
    @FocusState.Binding var focusedItemID: String?
    let onOpenSeries: (URL) -> Void
    let onLoadMore: () -> Void

    private let gridColumns = [
        GridItem(.adaptive(minimum: 220, maximum: 260), spacing: 40)
    ]

    var body: some View {
        let rows = stride(from: 0, to: items.count, by: 5).map {
            Array(items[$0..<min($0 + 5, items.count)])
        }
        VStack(spacing: 28) {
            LazyVStack(alignment: .leading, spacing: 46) {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, rowItems in
                    HStack(spacing: 40) {
                        ForEach(rowItems) { anime in
                            let itemKey = String(describing: anime.id)
                            Button {
                                onOpenSeries(anime.seriesURL)
                            } label: {
                                JKPosterTile(
                                    title: anime.title,
                                    subtitle: anime.statusLabel,
                                    imageURL: anime.posterURL,
                                    topBadge: anime.typeLabel,
                                    secondaryBadge: anime.isLatino ? "LAT" : ""
                                )
                            }
                            .buttonStyle(.card)
                            .id(itemKey)
                            .focused($focusedItemID, equals: itemKey)
                        }
                        Spacer(minLength: 0)
                    }
                }
            }
            .padding(.horizontal, 60)

            if hasMore {
                HStack {
                    Spacer()
                    Button {
                        guard !isLoadingMore else { return }
                        onLoadMore()
                    } label: {
                        HStack(spacing: 12) {
                            ZStack {
                                if isLoadingMore {
                                    ProgressView()
                                } else {
                                    Image(systemName: "plus.circle.fill")
                                }
                            }
                            .frame(width: 28, height: 28)
                            Text(isLoadingMore ? "Cargando página \(nextPage)…" : "Cargar página \(nextPage)")
                        }
                        .frame(minWidth: 460)
                    }
                    .buttonStyle(.borderedProminent)
                    .id("jk_load_more")
                    .focused($focusedItemID, equals: "jk_load_more")
                    Spacer()
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 10)
                .focusSection()
            }
        }
    }
}

struct JKDirectoryScreen: View {
    let onOpenSeries: (URL) -> Void

    @State private var section: JKDirectorySection = .recientes
    @State private var items: [JKAnimeSummary] = []
    @State private var scheduleDays: [JKScheduleDay] = []
    @State private var page = 1
    @State private var hasMore = false
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var activeTask: Task<Void, Never>?
    @State private var pendingFocusID: String?
    @FocusState private var focusedItemID: String?

    var body: some View {
        ScrollViewReader { proxy in
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                JKSectionHeader(
                    title: "Directorio · \(section.rawValue)",
                    subtitle: items.isEmpty ? nil : "\(items.count) títulos",
                    systemImage: "square.grid.2x2.fill"
                )

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 14) {
                        ForEach(JKDirectorySection.allCases) { item in
                            Button(item.rawValue) {
                                section = item
                                startReload()
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(section == item ? Color.accentColor : Color.white.opacity(0.16))
                        }
                    }
                    .padding(.horizontal, 60)
                    .padding(.vertical, 12)
                }
                .scrollClipDisabled()
                .frame(maxWidth: .infinity, alignment: .leading)
                .focusSection()

                if isLoading && items.isEmpty && scheduleDays.isEmpty {
                    VStack(spacing: 16) {
                        ProgressView().scaleEffect(1.4)
                        Text("Cargando directorio…")
                            .font(.headline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 100)
                } else if let errorMessage, items.isEmpty && scheduleDays.isEmpty {
                    VStack(spacing: 18) {
                        Text(errorMessage)
                            .font(.headline)
                        Button("Reintentar") {
                            startReload()
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 100)
                } else if section == .horario {
                    LazyVStack(alignment: .leading, spacing: 36) {
                        ForEach(scheduleDays) { day in
                            VStack(alignment: .leading, spacing: 14) {
                                JKSectionHeader(title: day.dayName, subtitle: "\(day.items.count)", systemImage: "calendar")

                                ScrollView(.horizontal, showsIndicators: false) {
                                    LazyHStack(spacing: 28) {
                                        ForEach(day.items) { anime in
                                            Button {
                                                onOpenSeries(anime.seriesURL)
                                            } label: {
                                                JKPosterTile(
                                                    title: anime.title,
                                                    subtitle: anime.statusLabel,
                                                    imageURL: anime.posterURL,
                                                    topBadge: day.dayName
                                                )
                                            }
                                            .buttonStyle(.card)
                                        }
                                    }
                                    .padding(.horizontal, 60)
                                    .padding(.vertical, 22)
                                }
                                .scrollClipDisabled()
                            }
                            .focusSection()
                        }
                    }
                } else {
                    JKAnimeGridSection(
                        items: items,
                        hasMore: hasMore,
                        isLoadingMore: isLoading,
                        nextPage: page + 1,
                        focusedItemID: $focusedItemID,
                        onOpenSeries: onOpenSeries,
                        onLoadMore: { Task { await loadMore() } }
                    )
                }
            }
            .padding(.top, 36)
            .padding(.bottom, 80)
        }
        .scrollClipDisabled()
        .onChange(of: pendingFocusID) { _, targetID in
            guard let targetID else { return }
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(60))
                proxy.scrollTo(targetID, anchor: .center)
                try? await Task.sleep(for: .milliseconds(150))
                focusedItemID = targetID
                try? await Task.sleep(for: .milliseconds(80))
                if focusedItemID != targetID {
                    proxy.scrollTo(targetID, anchor: .center)
                    focusedItemID = targetID
                }
                pendingFocusID = nil
            }
        }
        }
        .task {
            if items.isEmpty && scheduleDays.isEmpty {
                startReload()
            }
        }
    }

    private func startReload() {
        activeTask?.cancel()
        let targetSection = section
        activeTask = Task {
            await reload(targetSection)
        }
    }

    private func reload(_ targetSection: JKDirectorySection) async {
        isLoading = true
        errorMessage = nil
        page = 1
        items = []
        scheduleDays = []
        do {
            if let category = targetSection.catalogCategory {
                let result = try await JKNetworkClient.shared.fetchCatalog(category: category, page: 1)
                guard !Task.isCancelled, targetSection == section else { return }
                items = result.items
                hasMore = result.hasNextPage
            } else {
                let days = try await JKNetworkClient.shared.fetchSchedule()
                guard !Task.isCancelled, targetSection == section else { return }
                scheduleDays = days
                hasMore = false
            }
        } catch {
            if !Task.isCancelled {
                errorMessage = error.localizedDescription
            }
        }
        if !Task.isCancelled {
            isLoading = false
        }
    }

    private func loadMore() async {
        guard !isLoading, hasMore, let category = section.catalogCategory else { return }
        let targetSection = section
        isLoading = true
        let nextPage = page + 1
        do {
            let result = try await JKNetworkClient.shared.fetchCatalog(category: category, page: nextPage)
            guard targetSection == section else { return }
            let existing = Set(items.map(\.id))
            let newItems = result.items.filter { !existing.contains($0.id) }
            items.append(contentsOf: newItems)
            page = nextPage
            hasMore = result.hasNextPage && !newItems.isEmpty
            pendingFocusID = newItems.first.map { String(describing: $0.id) } ?? items.last.map { String(describing: $0.id) }
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}

struct JKSearchScreen: View {
    let onOpenSeries: (URL) -> Void

    @State private var query = ""
    @State private var activeQuery = ""
    @State private var results: [JKAnimeSummary] = []
    @State private var recentQueries: [String] = []
    @State private var page = 1
    @State private var hasMore = false
    @State private var isSearching = false
    @State private var isLoadingMore = false
    @State private var hasExecutedSearch = false
    @State private var errorMessage: String?
    @State private var activeSearchTask: Task<Void, Never>?
    @State private var pendingFocusID: String?
    @FocusState private var focusedItemID: String?

    private let quickSuggestions = ["One Piece", "Naruto", "Solo Leveling", "Dragon Ball", "Bleach", "Attack on Titan"]

    private var normalizedQuery: String {
        JKNetworkClient.normalizeSearchQuery(query)
    }

    var body: some View {
        ScrollViewReader { proxy in
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                if !results.isEmpty {
                    JKSectionHeader(
                        title: "Resultados para «\(activeQuery)»",
                        subtitle: "\(results.count) títulos",
                        systemImage: "magnifyingglass"
                    )
                }

                if isSearching || (!normalizedQuery.isEmpty && activeQuery != normalizedQuery && errorMessage == nil) {
                    VStack(spacing: 16) {
                        ProgressView().scaleEffect(1.4)
                        Text("Buscando «\(normalizedQuery)» en JKAnime…")
                            .font(.headline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 90)
                } else if let errorMessage, results.isEmpty {
                    VStack(spacing: 16) {
                        Text(errorMessage)
                            .font(.headline)
                            .foregroundStyle(.red)
                        Button("Reintentar") {
                            triggerSearch(immediate: true)
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 70)
                } else if normalizedQuery.isEmpty {
                    suggestionsContent
                } else if hasExecutedSearch && results.isEmpty {
                    VStack(spacing: 18) {
                        Image(systemName: "magnifyingglass.circle")
                            .font(.system(size: 56))
                            .foregroundStyle(.secondary)
                        Text("No se encontraron resultados para «\(activeQuery)».")
                            .font(.title3.weight(.semibold))
                        Text("Prueba con otra palabra clave del título o una sugerencia.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                        Button {
                            clearSearch()
                        } label: {
                            Label("Limpiar búsqueda", systemImage: "xmark.circle")
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 60)
                } else if !results.isEmpty {
                    if let errorMessage {
                        Text(errorMessage)
                            .font(.callout)
                            .foregroundStyle(.red)
                            .padding(.horizontal, 60)
                    }

                    JKAnimeGridSection(
                        items: results,
                        hasMore: hasMore,
                        isLoadingMore: isLoadingMore,
                        nextPage: page + 1,
                        focusedItemID: $focusedItemID,
                        onOpenSeries: onOpenSeries,
                        onLoadMore: { Task { await loadMoreResults() } }
                    )
                }
            }
            .padding(.top, 24)
            .padding(.bottom, 80)
        }
        .onChange(of: pendingFocusID) { _, targetID in
            guard let targetID else { return }
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(60))
                proxy.scrollTo(targetID, anchor: .center)
                try? await Task.sleep(for: .milliseconds(150))
                focusedItemID = targetID
                try? await Task.sleep(for: .milliseconds(80))
                if focusedItemID != targetID {
                    proxy.scrollTo(targetID, anchor: .center)
                    focusedItemID = targetID
                }
                pendingFocusID = nil
            }
        }
        }
        .searchable(text: $query, prompt: "Buscar anime en JKAnime")
        .onSubmit(of: .search) {
            triggerSearch(immediate: true)
        }
        .onChange(of: query) { _, newValue in
            handleQueryChanged(newValue)
        }
    }

    private var suggestionsContent: some View {
        VStack(alignment: .leading, spacing: 26) {
            if !recentQueries.isEmpty {
                VStack(alignment: .leading, spacing: 14) {
                    JKSectionHeader(title: "Búsquedas recientes", systemImage: "clock.arrow.circlepath")

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 14) {
                            ForEach(recentQueries, id: \.self) { term in
                                Button {
                                    query = term
                                    triggerSearch(immediate: true)
                                } label: {
                                    Label(term, systemImage: "clock.arrow.circlepath")
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(Color.white.opacity(0.18))
                            }
                        }
                        .padding(.horizontal, 60)
                        .padding(.vertical, 8)
                    }
                    .scrollClipDisabled()
                }
                .focusSection()
            }

            VStack(alignment: .leading, spacing: 14) {
                JKSectionHeader(title: "Sugerencias rápidas (toca para buscar)", systemImage: "sparkles")

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 14) {
                        ForEach(quickSuggestions, id: \.self) { term in
                            Button(term) {
                                query = term
                                triggerSearch(immediate: true)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(Color.white.opacity(0.16))
                        }
                    }
                    .padding(.horizontal, 60)
                    .padding(.vertical, 8)
                }
                .scrollClipDisabled()
            }
            .focusSection()

            Text("Usa el teclado superior de Apple TV o elige una sugerencia para buscar.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 60)
        }
    }

    private func handleQueryChanged(_ newValue: String) {
        let normalized = JKNetworkClient.normalizeSearchQuery(newValue)
        activeSearchTask?.cancel()
        errorMessage = nil

        if normalized.isEmpty {
            activeQuery = ""
            results = []
            page = 1
            hasMore = false
            hasExecutedSearch = false
            isSearching = false
            isLoadingMore = false
            return
        }

        guard normalized.count >= 2 else { return }
        activeSearchTask = Task {
            try? await Task.sleep(nanoseconds: 450_000_000)
            guard !Task.isCancelled else { return }
            await performSearch(normalized)
        }
    }

    private func triggerSearch(immediate: Bool) {
        let normalized = normalizedQuery
        guard !normalized.isEmpty else { return }
        activeSearchTask?.cancel()
        activeSearchTask = Task {
            if !immediate {
                try? await Task.sleep(nanoseconds: 250_000_000)
                guard !Task.isCancelled else { return }
            }
            await performSearch(normalized)
        }
    }

    private func clearSearch() {
        activeSearchTask?.cancel()
        query = ""
        activeQuery = ""
        results = []
        page = 1
        hasMore = false
        hasExecutedSearch = false
        isSearching = false
        isLoadingMore = false
        errorMessage = nil
    }

    private func performSearch(_ normalized: String) async {
        page = 1
        hasMore = false
        results = []
        isSearching = true
        isLoadingMore = false
        errorMessage = nil
        do {
            let res = try await JKNetworkClient.shared.search(query: normalized, page: 1)
            guard !Task.isCancelled else { return }
            results = res.items
            activeQuery = normalized
            hasExecutedSearch = true
            hasMore = res.hasNextPage
            if !res.items.isEmpty {
                recentQueries.removeAll { $0.caseInsensitiveCompare(normalized) == .orderedSame }
                recentQueries.insert(normalized, at: 0)
                if recentQueries.count > 8 {
                    recentQueries = Array(recentQueries.prefix(8))
                }
            }
        } catch is CancellationError {
            return
        } catch {
            if !Task.isCancelled {
                errorMessage = error.localizedDescription
                activeQuery = normalized
                hasExecutedSearch = true
            }
        }
        if !Task.isCancelled {
            isSearching = false
        }
    }

    private func loadMoreResults() async {
        guard !isSearching, !isLoadingMore, hasMore, !activeQuery.isEmpty else { return }
        isLoadingMore = true
        errorMessage = nil
        let nextPage = page + 1
        do {
            let res = try await JKNetworkClient.shared.search(query: activeQuery, page: nextPage)
            let existing = Set(results.map(\.id))
            let newItems = res.items.filter { !existing.contains($0.id) }
            results.append(contentsOf: newItems)
            page = nextPage
            hasMore = res.hasNextPage && !newItems.isEmpty
            pendingFocusID = newItems.first.map { String(describing: $0.id) } ?? results.last.map { String(describing: $0.id) }
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoadingMore = false
    }
}
