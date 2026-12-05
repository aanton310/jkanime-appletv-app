import SwiftUI

struct JKDirectoryScreen: View {
    let onOpenSeries: (URL) -> Void

    @State private var category: JKCatalogCategory = .recientes
    @State private var items: [JKAnimeSummary] = []
    @State private var page = 1
    @State private var hasMore = false
    @State private var isLoading = false
    @State private var errorMessage: String?

    private let gridColumns = [
        GridItem(.adaptive(minimum: 210, maximum: 250), spacing: 36)
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 16) {
                        ForEach(JKCatalogCategory.allCases) { item in
                            Button(item.rawValue) {
                                category = item
                                Task { await reload() }
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(category == item ? Color.accentColor : Color.white.opacity(0.16))
                        }
                    }
                    .padding(.horizontal, 40)
                    .padding(.vertical, 12)
                }
                .scrollClipDisabled()

                if isLoading && items.isEmpty {
                    VStack(spacing: 16) {
                        ProgressView().scaleEffect(1.4)
                        Text("Cargando directorio…")
                            .font(.headline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 100)
                } else if let errorMessage, items.isEmpty {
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
                } else {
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
                                Task { await loadMore() }
                            } label: {
                                if isLoading {
                                    ProgressView()
                                } else {
                                    Label("Cargar página \(page + 1)", systemImage: "plus.circle")
                                }
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(isLoading)
                            Spacer()
                        }
                        .padding(.top, 20)
                    }
                }
            }
            .padding(.top, 24)
            .padding(.bottom, 80)
        }
        .scrollClipDisabled()
        .task {
            if items.isEmpty {
                await reload()
            }
        }
    }

    private func reload() async {
        isLoading = true
        errorMessage = nil
        page = 1
        items = []
        do {
            let result = try await JKNetworkClient.shared.fetchCatalog(category: category, page: 1)
            items = result.items
            hasMore = result.hasNextPage
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    private func loadMore() async {
        guard !isLoading, hasMore else { return }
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

struct JKScheduleScreen: View {
    let onOpenSeries: (URL) -> Void

    @State private var days: [JKScheduleDay] = []
    @State private var isLoading = true
    @State private var errorMessage: String?

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 36) {
                if isLoading && days.isEmpty {
                    VStack(spacing: 16) {
                        ProgressView().scaleEffect(1.4)
                        Text("Cargando horario semanal…")
                            .font(.headline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 140)
                } else if let errorMessage, days.isEmpty {
                    VStack(spacing: 18) {
                        Text(errorMessage)
                            .font(.headline)
                        Button("Reintentar") {
                            Task { await load() }
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 120)
                } else {
                    ForEach(days) { day in
                        VStack(alignment: .leading, spacing: 14) {
                            Text(day.dayName)
                                .font(.title3.weight(.bold))
                                .padding(.horizontal, 40)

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
                    }
                }
            }
            .padding(.top, 24)
            .padding(.bottom, 80)
        }
        .scrollClipDisabled()
        .task {
            if days.isEmpty {
                await load()
            }
        }
    }

    private func load() async {
        isLoading = true
        errorMessage = nil
        do {
            days = try await JKNetworkClient.shared.fetchSchedule()
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}

struct JKSearchScreen: View {
    let onOpenSeries: (URL) -> Void

    @State private var query = ""
    @State private var results: [JKAnimeSummary] = []
    @State private var isSearching = false
    @State private var errorMessage: String?

    private let gridColumns = [
        GridItem(.adaptive(minimum: 210, maximum: 250), spacing: 36)
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                if isSearching {
                    VStack(spacing: 16) {
                        ProgressView().scaleEffect(1.4)
                        Text("Buscando en JKAnime…")
                            .font(.headline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 100)
                } else if let errorMessage {
                    Text(errorMessage)
                        .font(.headline)
                        .foregroundStyle(.red)
                        .padding(.horizontal, 40)
                } else if results.isEmpty && !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text("No se encontraron resultados para «\(query)».")
                        .font(.headline)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 40)
                        .padding(.top, 60)
                } else if results.isEmpty {
                    Text("Usa el campo superior con el Siri Remote o iPhone para buscar cualquier anime en jkanime.net.")
                        .font(.headline)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 40)
                        .padding(.top, 60)
                } else {
                    LazyVGrid(columns: gridColumns, spacing: 44) {
                        ForEach(results) { anime in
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
                }
            }
            .padding(.top, 24)
            .padding(.bottom, 80)
        }
        .scrollClipDisabled()
        .searchable(text: $query, prompt: "Buscar anime en JKAnime")
        .onSubmit(of: .search) {
            Task { await performSearch() }
        }
        .onChange(of: query) { _, newValue in
            if newValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                results = []
            }
        }
    }

    private func performSearch() async {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        isSearching = true
        errorMessage = nil
        do {
            results = try await JKNetworkClient.shared.search(query: trimmed)
        } catch {
            errorMessage = error.localizedDescription
        }
        isSearching = false
    }
}
