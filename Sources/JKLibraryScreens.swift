import SwiftUI

struct JKSavedScreen: View {
    let onOpenSeries: (URL) -> Void
    let onBrowseDirectory: () -> Void

    @ObservedObject private var savedStore = JKSavedStore.shared
    @ObservedObject private var session = JKSessionStore.shared

    @State private var selectedFilter: JKSaveStatus? = nil
    @State private var isRefreshing = false

    private let gridColumns = [
        GridItem(.adaptive(minimum: 220, maximum: 260), spacing: 40)
    ]

    private var filteredItems: [JKSavedAnimeItem] {
        guard let selectedFilter else { return savedStore.items }
        return savedStore.items.filter { $0.status == selectedFilter }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                HStack(spacing: 16) {
                    JKSectionHeader(
                        title: "Guardado",
                        subtitle: "\(filteredItems.count)",
                        systemImage: "bookmark.fill"
                    )

                    if session.isSignedIn {
                        Button {
                            Task { await refreshFromServer() }
                        } label: {
                            if isRefreshing {
                                ProgressView()
                            } else {
                                Label("Sincronizar", systemImage: "arrow.triangle.2.circlepath")
                            }
                        }
                        .buttonStyle(.bordered)
                        .disabled(isRefreshing)
                        .padding(.trailing, 60)
                    } else {
                        Label("Guardado local (inicia sesión en Cuenta para sincronizar)", systemImage: "person.crop.circle.badge.exclamationmark")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .padding(.trailing, 60)
                    }
                }
                .focusSection()

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 14) {
                        Button("Todos") {
                            selectedFilter = nil
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(selectedFilter == nil ? Color.accentColor : Color.white.opacity(0.16))

                        ForEach(JKSaveStatus.allCases) { status in
                            Button {
                                selectedFilter = status
                            } label: {
                                Label(status.title, systemImage: status.systemImage)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(selectedFilter == status ? Color.accentColor : Color.white.opacity(0.16))
                        }
                    }
                    .padding(.horizontal, 60)
                    .padding(.vertical, 8)
                }
                .scrollClipDisabled()
                .focusSection()

                if filteredItems.isEmpty {
                    VStack(spacing: 18) {
                        Image(systemName: "bookmark.slash")
                            .font(.system(size: 62))
                            .foregroundStyle(.secondary)
                        Text(selectedFilter == nil ? "Aún no tienes animes en Guardado" : "No hay animes en «\(selectedFilter!.title)»")
                            .font(.title3.weight(.semibold))
                        Text("Abre cualquier anime y selecciona el botón «Guardar» para añadirlo a tu lista.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                        Button {
                            onBrowseDirectory()
                        } label: {
                            Label("Explorar directorio", systemImage: "square.grid.2x2.fill")
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .padding(50)
                    .frame(maxWidth: .infinity)
                    .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .padding(.horizontal, 60)
                    .padding(.top, 40)
                    .focusSection()
                } else {
                    LazyVGrid(columns: gridColumns, spacing: 46) {
                        ForEach(filteredItems) { item in
                            Button {
                                onOpenSeries(item.seriesURL)
                            } label: {
                                JKPosterTile(
                                    title: item.title,
                                    subtitle: item.status.title,
                                    imageURL: item.posterURL,
                                    topBadge: item.typeLabel
                                )
                            }
                            .buttonStyle(.card)
                        }
                    }
                    .padding(.horizontal, 60)
                }
            }
            .padding(.top, 36)
            .padding(.bottom, 80)
        }
        .scrollClipDisabled()
        .task {
            if session.isSignedIn && savedStore.items.isEmpty {
                await refreshFromServer()
            }
        }
    }

    private func refreshFromServer() async {
        isRefreshing = true
        if let remote = try? await JKNetworkClient.shared.fetchRemoteSavedAnimes(tag: nil) {
            savedStore.mergeRemote(remote)
        }
        isRefreshing = false
    }
}

struct JKFavoritesScreen: View {
    let onOpenSeries: (URL) -> Void
    let onBrowseDirectory: () -> Void

    @ObservedObject private var favorites = JKFavoritesStore.shared
    @ObservedObject private var session = JKSessionStore.shared

    private let gridColumns = [
        GridItem(.adaptive(minimum: 220, maximum: 260), spacing: 40)
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                HStack(spacing: 16) {
                    JKSectionHeader(
                        title: "Me gusta",
                        subtitle: "\(favorites.items.count)",
                        systemImage: "heart.fill"
                    )

                    if let profile = session.profile {
                        Label("Cuenta: \(profile.username)", systemImage: "checkmark.seal.fill")
                            .font(.callout.weight(.medium))
                            .foregroundStyle(.green)
                            .padding(.trailing, 60)
                    } else {
                        Label("Guardado local (inicia sesión en Cuenta para sincronizar)", systemImage: "person.crop.circle.badge.exclamationmark")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .padding(.trailing, 60)
                    }
                }
                .focusSection()

                if favorites.items.isEmpty {
                    VStack(spacing: 18) {
                        Image(systemName: "heart.slash")
                            .font(.system(size: 62))
                            .foregroundStyle(.secondary)
                        Text("No tienes animes en Me gusta")
                            .font(.title3.weight(.semibold))
                        Text("Abre cualquier anime y selecciona «Dar Me gusta» para guardarlo aquí.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                        Button {
                            onBrowseDirectory()
                        } label: {
                            Label("Explorar directorio", systemImage: "square.grid.2x2.fill")
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .padding(50)
                    .frame(maxWidth: .infinity)
                    .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .padding(.horizontal, 60)
                    .padding(.top, 50)
                    .focusSection()
                } else {
                    LazyVGrid(columns: gridColumns, spacing: 46) {
                        ForEach(favorites.items) { item in
                            Button {
                                onOpenSeries(item.seriesURL)
                            } label: {
                                JKPosterTile(
                                    title: item.title,
                                    subtitle: "Me gusta",
                                    imageURL: item.posterURL,
                                    topBadge: item.typeLabel
                                )
                            }
                            .buttonStyle(.card)
                        }
                    }
                    .padding(.horizontal, 60)
                }
            }
            .padding(.top, 36)
            .padding(.bottom, 80)
        }
        .scrollClipDisabled()
    }
}

struct JKHistoryScreen: View {
    let onOpenSeries: (URL) -> Void
    let onPlayEpisode: (URL) -> Void
    let onBrowseDirectory: () -> Void

    @ObservedObject private var history = JKHistoryStore.shared
    @State private var confirmClear = false

    private let formatter: RelativeDateTimeFormatter = {
        let df = RelativeDateTimeFormatter()
        df.locale = Locale(identifier: "es")
        df.unitsStyle = .short
        return df
    }()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                HStack {
                    JKSectionHeader(
                        title: "Historial",
                        subtitle: "\(history.entries.count)",
                        systemImage: "clock.arrow.circlepath"
                    )

                    if !history.entries.isEmpty {
                        Button(role: .destructive) {
                            confirmClear = true
                        } label: {
                            Label("Limpiar todo", systemImage: "trash")
                        }
                        .buttonStyle(.bordered)
                        .padding(.trailing, 60)
                    }
                }
                .focusSection()

                if history.entries.isEmpty {
                    VStack(spacing: 18) {
                        Image(systemName: "clock.arrow.circlepath")
                            .font(.system(size: 62))
                            .foregroundStyle(.secondary)
                        Text("Tu historial está vacío")
                            .font(.title3.weight(.semibold))
                        Text("Cada capítulo que reproduzcas se guardará aquí automáticamente.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                        Button {
                            onBrowseDirectory()
                        } label: {
                            Label("Explorar directorio", systemImage: "square.grid.2x2.fill")
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .padding(50)
                    .frame(maxWidth: .infinity)
                    .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .padding(.horizontal, 60)
                    .padding(.top, 50)
                    .focusSection()
                } else {
                    LazyVStack(spacing: 18) {
                        ForEach(history.entries) { entry in
                            historyRow(entry)
                        }
                    }
                    .padding(.horizontal, 60)
                }
            }
            .padding(.top, 36)
            .padding(.bottom, 80)
        }
        .scrollClipDisabled()
        .alert("¿Limpiar historial?", isPresented: $confirmClear) {
            Button("Cancelar", role: .cancel) {}
            Button("Limpiar", role: .destructive) {
                history.clearAll()
            }
        } message: {
            Text("Se borrarán los episodios guardados en este Apple TV.")
        }
    }

    private func historyRow(_ entry: JKHistoryEntry) -> some View {
        HStack(spacing: 18) {
            Button {
                onPlayEpisode(entry.episodeURL)
            } label: {
                HStack(spacing: 22) {
                    AsyncImage(url: entry.thumbnailURL) { phase in
                        switch phase {
                        case .success(let img):
                            img.resizable().scaledToFill()
                        default:
                            ZStack {
                                Color.white.opacity(0.08)
                                Image(systemName: "play.tv")
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .frame(width: 176, height: 100)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                    VStack(alignment: .leading, spacing: 6) {
                        Text(entry.seriesTitle)
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(Color.accentColor)
                            .lineLimit(1)
                        Text(entry.episodeTitle)
                            .font(.headline)
                            .lineLimit(1)
                        Text("Visto \(formatter.localizedString(for: entry.watchedAt, relativeTo: Date()))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Image(systemName: "play.circle.fill")
                        .font(.title)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.card)

            if let seriesURL = entry.seriesURL {
                Button {
                    onOpenSeries(seriesURL)
                } label: {
                    Label("Serie", systemImage: "list.bullet")
                        .frame(height: 60)
                }
                .buttonStyle(.bordered)
            }

            Button(role: .destructive) {
                history.delete(entry)
            } label: {
                Image(systemName: "trash")
                    .frame(width: 44, height: 60)
            }
            .buttonStyle(.bordered)
        }
    }
}

struct JKAccountScreen: View {
    @ObservedObject private var session = JKSessionStore.shared
    @ObservedObject private var savedStore = JKSavedStore.shared
    @ObservedObject private var favorites = JKFavoritesStore.shared
    @ObservedObject private var history = JKHistoryStore.shared

    @State private var isRegisterMode = false
    @State private var identifier = ""
    @State private var email = ""
    @State private var password = ""
    @State private var confirmPassword = ""
    @State private var isSubmitting = false
    @State private var statusMessage: String?
    @State private var errorMessage: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 28) {
                if let profile = session.profile {
                    signedInPanel(profile)
                        .frame(maxWidth: 860)
                } else {
                    authPanel
                        .frame(maxWidth: 860)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 60)
            .padding(.top, 46)
            .padding(.bottom, 80)
        }
        .scrollClipDisabled()
    }

    private func signedInPanel(_ profile: JKAccountProfile) -> some View {
        VStack(alignment: .leading, spacing: 26) {
            HStack(spacing: 22) {
                Image(systemName: "person.crop.circle.fill")
                    .font(.system(size: 64))
                    .foregroundStyle(Color.accentColor)

                VStack(alignment: .leading, spacing: 4) {
                    Text(profile.username)
                        .font(.title2.weight(.bold))
                    Text("Sesión activa en jkanime.net")
                        .font(.callout)
                        .foregroundStyle(.green)
                }
            }

            HStack(spacing: 24) {
                statTile(title: "Guardados", value: "\(savedStore.items.count)", icon: "bookmark.fill")
                statTile(title: "Me gusta", value: "\(favorites.items.count)", icon: "heart.fill")
                statTile(title: "Vistos", value: "\(history.entries.count)", icon: "clock.fill")
            }

            if let statusMessage {
                Text(statusMessage)
                    .font(.callout)
                    .foregroundStyle(.green)
            }

            HStack(spacing: 20) {
                Button {
                    Task {
                        statusMessage = nil
                        await session.syncAccount()
                        statusMessage = session.isSignedIn
                            ? "Favoritos e historial sincronizados con jkanime.net."
                            : "La sesión expiró en el servidor. Inicia sesión de nuevo."
                    }
                } label: {
                    if session.isSyncing {
                        ProgressView()
                    } else {
                        Label("Sincronizar ahora", systemImage: "arrow.triangle.2.circlepath")
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(session.isSyncing)

                Button(role: .destructive) {
                    Task {
                        isSubmitting = true
                        await session.signOut()
                        statusMessage = nil
                        isSubmitting = false
                    }
                } label: {
                    Label("Cerrar sesión", systemImage: "rectangle.portrait.and.arrow.right")
                }
                .buttonStyle(.bordered)
                .disabled(isSubmitting)
            }
        }
        .padding(40)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .focusSection()
    }

    private var authPanel: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(spacing: 16) {
                Button("Iniciar sesión") {
                    isRegisterMode = false
                    errorMessage = nil
                    statusMessage = nil
                }
                .buttonStyle(.borderedProminent)
                .tint(!isRegisterMode ? Color.accentColor : Color.white.opacity(0.16))

                Button("Crear cuenta") {
                    isRegisterMode = true
                    errorMessage = nil
                    statusMessage = nil
                }
                .buttonStyle(.borderedProminent)
                .tint(isRegisterMode ? Color.accentColor : Color.white.opacity(0.16))
            }
            .focusSection()

            Text(isRegisterMode ? "Registrar cuenta en jkanime.net" : "Iniciar sesión en jkanime.net")
                .font(.title2.weight(.bold))

            Text("Sincroniza tus animes con Me gusta e historial directamente sin abrir navegador.")
                .font(.callout)
                .foregroundStyle(.secondary)

            VStack(spacing: 16) {
                TextField(isRegisterMode ? "Usuario" : "Usuario o correo", text: $identifier)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled(true)

                if isRegisterMode {
                    TextField("Correo electrónico", text: $email)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled(true)
                }

                SecureField("Contraseña", text: $password)
                    .onSubmit {
                        if !isRegisterMode {
                            Task { await submitAuth() }
                        }
                    }

                if isRegisterMode {
                    SecureField("Confirmar contraseña", text: $confirmPassword)
                        .onSubmit {
                            Task { await submitAuth() }
                        }
                }
            }

            if let errorMessage {
                Text(errorMessage)
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.red)
            }

            if let statusMessage {
                Text(statusMessage)
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.green)
            }

            Button {
                Task { await submitAuth() }
            } label: {
                if isSubmitting {
                    ProgressView()
                } else {
                    Label(
                        isRegisterMode ? "Registrar cuenta" : "Entrar a mi cuenta",
                        systemImage: isRegisterMode ? "person.badge.plus" : "person.badge.key.fill"
                    )
                    .frame(maxWidth: .infinity)
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(isSubmitting || identifier.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || password.isEmpty)
        }
        .padding(40)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func statTile(title: String, value: String, icon: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(Color.accentColor)
            VStack(alignment: .leading, spacing: 2) {
                Text(value).font(.title3.weight(.bold))
                Text(title).font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 14)
        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func submitAuth() async {
        isSubmitting = true
        errorMessage = nil
        statusMessage = nil
        do {
            if isRegisterMode {
                try await session.register(
                    username: identifier,
                    email: email,
                    password: password,
                    confirmation: confirmPassword
                )
                statusMessage = "¡Cuenta registrada e iniciada!"
            } else {
                try await session.signIn(identifier: identifier, password: password)
                statusMessage = "¡Sesión iniciada correctamente!"
            }
            password = ""
            confirmPassword = ""
        } catch {
            errorMessage = error.localizedDescription
        }
        isSubmitting = false
    }
}
