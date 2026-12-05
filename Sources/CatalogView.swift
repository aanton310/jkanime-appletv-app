import SwiftUI

struct CatalogView: View {
    let fixedFilter: JKDirectoryFilter?
    let onSelectSeries: (URL) -> Void
    let onPlayEpisode: (URL) -> Void

    @State private var selectedFilter: JKDirectoryFilter
    @State private var items: [AnimeCard] = []
    @State private var scheduleDays: [ScheduleDay] = []
    @State private var currentPage = 1
    @State private var isLoading = false
    @State private var errorMessage: String?

    private let columns = [
        GridItem(.adaptive(minimum: 250, maximum: 290), spacing: 36)
    ]

    init(
        fixedFilter: JKDirectoryFilter? = nil,
        onSelectSeries: @escaping (URL) -> Void,
        onPlayEpisode: @escaping (URL) -> Void
    ) {
        self.fixedFilter = fixedFilter
        self.onSelectSeries = onSelectSeries
        self.onPlayEpisode = onPlayEpisode
        _selectedFilter = State(initialValue: fixedFilter ?? .recent)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                if fixedFilter == nil {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 18) {
                            ForEach(JKDirectoryFilter.allCases) { filter in
                                Button(filter.rawValue) {
                                    selectedFilter = filter
                                    Task { await reload(filter: filter) }
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(selectedFilter == filter ? Color.accentColor : Color.white.opacity(0.16))
                            }
                        }
                        .padding(.horizontal, 60)
                        .padding(.vertical, 12)
                    }
                } else {
                    Text(selectedFilter.rawValue)
                        .font(.title2.weight(.bold))
                        .padding(.horizontal, 60)
                }

                if isLoading && items.isEmpty && scheduleDays.isEmpty {
                    HStack {
                        Spacer()
                        ProgressView().scaleEffect(1.4)
                        Spacer()
                    }
                    .padding(.top, 120)
                } else if let errorMessage, items.isEmpty && scheduleDays.isEmpty {
                    VStack(spacing: 16) {
                        Text(errorMessage)
                            .font(.headline)
                        Button("Reintentar") {
                            Task { await reload(filter: selectedFilter) }
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 100)
                } else if selectedFilter == .schedule {
                    LazyVStack(alignment: .leading, spacing: 36) {
                        ForEach(scheduleDays) { day in
                            VStack(alignment: .leading, spacing: 14) {
                                Text(day.dayTitle)
                                    .font(.title3.weight(.bold))
                                    .padding(.horizontal, 60)

                                ScrollView(.horizontal, showsIndicators: false) {
                                    LazyHStack(spacing: 32) {
                                        ForEach(day.items) { item in
                                            let card = AnimeCard(
                                                id: item.id,
                                                title: item.title,
                                                seriesTitle: item.title,
                                                episodeLabel: [item.episodeLabel, item.time].filter { !$0.isEmpty }.joined(separator: " · "),
                                                imageURL: item.imageURL,
                                                url: item.url,
                                                badge: item.state.isEmpty ? "Serie" : item.state,
                                                audioBadge: item.audioBadge,
                                                timeAgo: "",
                                                isEpisode: item.isEpisode
                                            )
                                            Button {
                                                if item.isEpisode {
                                                    onPlayEpisode(item.url)
                                                } else {
                                                    onSelectSeries(item.url)
                                                }
                                            } label: {
                                                AnimePosterCard(card: card)
                                            }
                                            .buttonStyle(.card)
                                        }
                                    }
                                    .padding(.horizontal, 60)
                                    .padding(.vertical, 16)
                                }
                            }
                        }
                    }
                } else {
                    LazyVGrid(columns: columns, spacing: 48) {
                        ForEach(items) { card in
                            Button {
                                if card.isEpisode {
                                    onPlayEpisode(card.url)
                                } else {
                                    onSelectSeries(card.url)
                                }
                            } label: {
                                AnimePosterCard(card: card)
                            }
                            .buttonStyle(.card)
                        }
                    }
                    .padding(.horizontal, 60)

                    HStack {
                        Spacer()
                        Button {
                            Task { await loadMore() }
                        } label: {
                            if isLoading {
                                ProgressView()
                            } else {
                                Label("Cargar más", systemImage: "plus.circle")
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(isLoading)
                        Spacer()
                    }
                    .padding(.vertical, 24)
                }
            }
            .padding(.bottom, 60)
        }
        .task {
            if items.isEmpty && scheduleDays.isEmpty {
                await reload(filter: selectedFilter)
            }
        }
    }

    private func reload(filter: JKDirectoryFilter) async {
        isLoading = true
        errorMessage = nil
        currentPage = 1
        items = []
        scheduleDays = []
        do {
            if filter == .schedule {
                scheduleDays = try await JKAnimeService.shared.fetchSchedule()
            } else {
                items = try await JKAnimeService.shared.fetchDirectory(filter: filter, page: 1)
            }
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    private func loadMore() async {
        guard !isLoading else { return }
        isLoading = true
        let nextPage = currentPage + 1
        do {
            let more = try await JKAnimeService.shared.fetchDirectory(filter: selectedFilter, page: nextPage)
            let existing = Set(items.map(\.id))
            let filtered = more.filter { !existing.contains($0.id) }
            items.append(contentsOf: filtered)
            currentPage = nextPage
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}

struct SearchView: View {
    let onSelectSeries: (URL) -> Void
    let onPlayEpisode: (URL) -> Void

    @State private var query = ""
    @State private var results: [AnimeCard] = []
    @State private var isSearching = false
    @State private var errorMessage: String?

    private let columns = [
        GridItem(.adaptive(minimum: 250, maximum: 290), spacing: 36)
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                if isSearching {
                    HStack {
                        Spacer()
                        ProgressView().scaleEffect(1.4)
                        Spacer()
                    }
                    .padding(.top, 120)
                } else if let errorMessage {
                    Text(errorMessage)
                        .font(.headline)
                        .padding(.horizontal, 60)
                } else if results.isEmpty && !query.isEmpty {
                    Text("No se encontraron resultados para «\(query)».")
                        .font(.headline)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 60)
                        .padding(.top, 60)
                } else if results.isEmpty {
                    Text("Escribe el nombre de un anime usando el control remoto.")
                        .font(.headline)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 60)
                        .padding(.top, 60)
                } else {
                    LazyVGrid(columns: columns, spacing: 48) {
                        ForEach(results) { card in
                            Button {
                                if card.isEpisode {
                                    onPlayEpisode(card.url)
                                } else {
                                    onSelectSeries(card.url)
                                }
                            } label: {
                                AnimePosterCard(card: card)
                            }
                            .buttonStyle(.card)
                        }
                    }
                    .padding(.horizontal, 60)
                }
            }
            .padding(.bottom, 60)
        }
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
        isSearching = true
        errorMessage = nil
        do {
            results = try await JKAnimeService.shared.search(query: query)
        } catch {
            errorMessage = error.localizedDescription
        }
        isSearching = false
    }
}
