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

struct JKDirectoryScreen: View {
    let onOpenSeries: (URL) -> Void

    @State private var section: JKDirectorySection = .recientes
    @State private var items: [JKAnimeSummary] = []
    @State private var scheduleDays: [JKScheduleDay] = []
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
            .padding(.top, 56)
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
    @State private var results: [JKAnimeSummary] = []
    @State private var isSearching = false
    @State private var didSearch = false
    @State private var errorMessage: String?

    private let gridColumns = [
        GridItem(.adaptive(minimum: 210, maximum: 250), spacing: 36)
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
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

                if isSearching {
                    VStack(spacing: 16) {
                        ProgressView().scaleEffect(1.4)
                        Text("Buscando en JKAnime…")
                            .font(.headline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 90)
                } else if let errorMessage {
                    Text(errorMessage)
                        .font(.headline)
                        .foregroundStyle(.red)
                        .padding(.horizontal, 40)
                } else if didSearch && results.isEmpty {
                    Text("No se encontraron resultados para «\(query)».")
                        .font(.headline)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 40)
                        .padding(.top, 50)
                } else if results.isEmpty {
                    Text("Escribe o dicta el nombre de un anime y presiona «Buscar».")
                        .font(.headline)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 40)
                        .padding(.top, 50)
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
            .padding(.top, 56)
            .padding(.bottom, 80)
        }
        .scrollClipDisabled()
    }

    private func performSearch() async {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        isSearching = true
        didSearch = true
        errorMessage = nil
        do {
            results = try await JKNetworkClient.shared.search(query: trimmed)
        } catch {
            errorMessage = error.localizedDescription
        }
        isSearching = false
    }
}
