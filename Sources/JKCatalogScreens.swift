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
    let onOpenSeries: (URL) -> Void
    let onLoadMore: () -> Void

    private let gridColumns = [
        GridItem(.adaptive(minimum: 220, maximum: 256), spacing: 36)
    ]

    var body: some View {
        VStack(spacing: 26) {
            LazyVGrid(columns: gridColumns, spacing: 44) {
                ForEach(items) { anime in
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
                }
            }
            .padding(.horizontal, 40)

            if hasMore {
                HStack {
                    Spacer()
                    Button {
                        onLoadMore()
                    } label: {
                        if isLoadingMore {
                            ProgressView()
                        } else {
                            Label("Cargar página \(nextPage)", systemImage: "plus.circle.fill")
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(isLoadingMore)
                    Spacer()
                }
                .padding(.top, 10)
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

    var body: some View {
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
                                Task { await reload() }
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(section == item ? Color.accentColor : Color.white.opacity(0.16))
                        }
                    }
                    .padding(.horizontal, 40)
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
                            Task { await reload() }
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
                                    .padding(.horizontal, 40)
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
                        onOpenSeries: onOpenSeries,
                        onLoadMore: { Task { await loadMore() } }
                    )
                }
            }
            .padding(.top, 46)
            .padding(.bottom, 80)
        }
        .scrollClipDisabled()
        .task {
            if items.isEmpty && scheduleDays.isEmpty {
                await reload()
            }
        }
    }

    private func reload() async {
        isLoading = true
        errorMessage = nil
        page = 1
        items = []
        scheduleDays = []
        do {
            if let category = section.catalogCategory {
                let result = try await JKNetworkClient.shared.fetchCatalog(category: category, page: 1)
                items = result.items
                hasMore = result.hasNextPage
            } else {
                scheduleDays = try await JKNetworkClient.shared.fetchSchedule()
                hasMore = false
            }
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    private func loadMore() async {
        guard !isLoading, hasMore, let category = section.catalogCategory else { return }
        isLoading = true
        let nextPage = page + 1
        do {
            let result = try await JKNetworkClient.shared.fetchCatalog(category: category, page: nextPage)
            let existing = Set(items.map(\.id))
            let newItems = result.items.filter { !existing.contains($0.id) }
            items.append(contentsOf: newItems)
            page = nextPage
            hasMore = result.hasNextPage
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
    @State private var page = 1
    @State private var hasMore = false
    @State private var isSearching = false
    @State private var didSearch = false
    @State private var errorMessage: String?

    private let quickSuggestions = ["One Piece", "Naruto", "Solo Leveling", "Dragon Ball", "Bleach", "Attack on Titan"]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                JKSectionHeader(
                    title: "Buscar en JKAnime",
                    subtitle: results.isEmpty ? nil : "\(results.count) resultados",
                    systemImage: "magnifyingglass"
                )

                HStack(spacing: 18) {
                    TextField("Buscar anime en JKAnime…", text: $query)
                        .autocorrectionDisabled(true)
                        .onSubmit {
                            Task { await performSearch() }
                        }

                    Button {
                        Task { await performSearch() }
                    } label: {
                        Label("Buscar", systemImage: "magnifyingglass")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(isSearching || query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                .padding(.horizontal, 40)
                .focusSection()

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 14) {
                        ForEach(quickSuggestions, id: \.self) { term in
                            Button(term) {
                                query = term
                                Task { await performSearch() }
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                    .padding(.horizontal, 40)
                    .padding(.vertical, 6)
                }
                .scrollClipDisabled()
                .focusSection()

                if isSearching && results.isEmpty {
                    VStack(spacing: 16) {
                        ProgressView().scaleEffect(1.4)
                        Text("Buscando en JKAnime…")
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
                            Task { await performSearch() }
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .padding(.horizontal, 40)
                } else if didSearch && results.isEmpty {
                    Text("No se encontraron resultados para «\(activeQuery)».")
                        .font(.headline)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 40)
                        .padding(.top, 50)
                } else if results.isEmpty {
                    Text("Escribe el nombre de un anime o selecciona una sugerencia rápida.")
                        .font(.headline)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 40)
                        .padding(.top, 50)
                } else {
                    if let errorMessage {
                        Text(errorMessage)
                            .font(.callout)
                            .foregroundStyle(.red)
                            .padding(.horizontal, 40)
                    }

                    JKAnimeGridSection(
                        items: results,
                        hasMore: hasMore,
                        isLoadingMore: isSearching,
                        nextPage: page + 1,
                        onOpenSeries: onOpenSeries,
                        onLoadMore: { Task { await loadMoreResults() } }
                    )
                }
            }
            .padding(.top, 46)
            .padding(.bottom, 80)
        }
        .scrollClipDisabled()
    }

    private func performSearch() async {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        activeQuery = trimmed
        page = 1
        hasMore = false
        results = []
        isSearching = true
        didSearch = true
        errorMessage = nil
        do {
            let res = try await JKNetworkClient.shared.search(query: trimmed, page: 1)
            results = res.items
            hasMore = res.hasNextPage
        } catch {
            errorMessage = error.localizedDescription
        }
        isSearching = false
    }

    private func loadMoreResults() async {
        guard !isSearching, hasMore, !activeQuery.isEmpty else { return }
        isSearching = true
        errorMessage = nil
        let nextPage = page + 1
        do {
            let res = try await JKNetworkClient.shared.search(query: activeQuery, page: nextPage)
            let existing = Set(results.map(\.id))
            results.append(contentsOf: res.items.filter { !existing.contains($0.id) })
            page = nextPage
            hasMore = res.hasNextPage
        } catch {
            errorMessage = error.localizedDescription
        }
        isSearching = false
    }
}
