import SwiftUI

struct LikedAnimesView: View {
    let onSelectSeries: (URL) -> Void

    @ObservedObject private var likedStore = LikedAnimesStore.shared
    @ObservedObject private var authStore = AuthSessionStore.shared

    private let columns = [
        GridItem(.adaptive(minimum: 250, maximum: 290), spacing: 36)
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                HStack(spacing: 20) {
                    Text("Mis Me gusta (\(likedStore.items.count))")
                        .font(.title2.weight(.bold))

                    Spacer()

                    if let user = authStore.currentUser {
                        Label("Conectado como \(user.displayName)", systemImage: "checkmark.seal.fill")
                            .font(.callout.weight(.medium))
                            .foregroundStyle(.green)
                    } else {
                        Label("Guardado local (inicia sesión en Cuenta para sincronizar)", systemImage: "person.crop.circle.badge.exclamationmark")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 60)
                .padding(.top, 12)

                if likedStore.items.isEmpty {
                    VStack(spacing: 18) {
                        Image(systemName: "heart.slash")
                            .font(.system(size: 64))
                            .foregroundStyle(.secondary)
                        Text("Aún no tienes animes en Me gusta")
                            .font(.title3.weight(.semibold))
                        Text("Abre cualquier anime y presiona el botón «Dar Me gusta» para guardarlo aquí.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 120)
                } else {
                    LazyVGrid(columns: columns, spacing: 48) {
                        ForEach(likedStore.items) { item in
                            let card = AnimeCard(
                                id: item.id,
                                title: item.title,
                                seriesTitle: item.title,
                                episodeLabel: "Me gusta",
                                imageURL: item.imageURL,
                                url: item.seriesURL,
                                badge: item.type,
                                audioBadge: "",
                                timeAgo: "",
                                isEpisode: false
                            )
                            Button {
                                onSelectSeries(item.seriesURL)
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
    }
}

struct HistoryView: View {
    let onSelectSeries: (URL) -> Void
    let onPlayEpisode: (URL) -> Void

    @ObservedObject private var history = WatchHistoryStore.shared
    @State private var showClearConfirm = false

    private let relativeFormatter: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: "es")
        formatter.unitsStyle = .short
        return formatter
    }()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                HStack {
                    Text("Historial (\(history.entries.count))")
                        .font(.title2.weight(.bold))

                    Spacer()

                    if !history.entries.isEmpty {
                        Button(role: .destructive) {
                            showClearConfirm = true
                        } label: {
                            Label("Limpiar historial", systemImage: "trash")
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .padding(.horizontal, 60)
                .padding(.top, 12)

                if history.entries.isEmpty {
                    VStack(spacing: 18) {
                        Image(systemName: "clock.arrow.circlepath")
                            .font(.system(size: 64))
                            .foregroundStyle(.secondary)
                        Text("Tu historial está vacío")
                            .font(.title3.weight(.semibold))
                        Text("Los episodios que reproduzcas aparecerán aquí para continuar viéndolos.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 120)
                } else {
                    LazyVStack(spacing: 18) {
                        ForEach(history.entries) { entry in
                            historyRow(entry)
                        }
                    }
                    .padding(.horizontal, 60)
                }
            }
            .padding(.bottom, 60)
        }
        .alert("¿Limpiar historial?", isPresented: $showClearConfirm) {
            Button("Cancelar", role: .cancel) {}
            Button("Limpiar", role: .destructive) {
                history.clearHistory()
            }
        } message: {
            Text("Se borrará la lista de episodios vistos en este Apple TV.")
        }
    }

    private func historyRow(_ entry: WatchHistoryEntry) -> some View {
        HStack(spacing: 24) {
            Button {
                onPlayEpisode(entry.episodeURL)
            } label: {
                HStack(spacing: 24) {
                    AsyncImage(url: entry.imageURL) { phase in
                        switch phase {
                        case .success(let image):
                            image.resizable().scaledToFill()
                        default:
                            ZStack {
                                Color.white.opacity(0.08)
                                Image(systemName: "play.tv")
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .frame(width: 190, height: 108)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                    VStack(alignment: .leading, spacing: 6) {
                        if let seriesTitle = entry.seriesTitle, !seriesTitle.isEmpty {
                            Text(seriesTitle)
                                .font(.callout)
                                .foregroundStyle(Color.accentColor)
                                .lineLimit(1)
                        }
                        Text(entry.episodeTitle)
                            .font(.headline)
                            .lineLimit(1)
                        Text("Visto \(relativeFormatter.localizedString(for: entry.watchedAt, relativeTo: Date()))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Image(systemName: "play.circle.fill")
                        .font(.title)
                        .foregroundStyle(.white)
                }
                .padding(18)
                .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .buttonStyle(.plain)

            if let seriesURL = entry.seriesURL {
                Button {
                    onSelectSeries(seriesURL)
                } label: {
                    Label("Serie", systemImage: "list.bullet")
                        .padding(.horizontal, 14)
                        .padding(.vertical, 30)
                }
                .buttonStyle(.bordered)
            }

            Button(role: .destructive) {
                history.removeEntry(entry)
            } label: {
                Image(systemName: "trash")
                    .padding(.vertical, 30)
                    .padding(.horizontal, 8)
            }
            .buttonStyle(.bordered)
        }
    }
}

struct AccountView: View {
    @ObservedObject private var authStore = AuthSessionStore.shared
    @ObservedObject private var likedStore = LikedAnimesStore.shared
    @ObservedObject private var history = WatchHistoryStore.shared

    @State private var identifier = ""
    @State private var password = ""
    @State private var isSubmitting = false
    @State private var statusMessage: String?
    @State private var errorMessage: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                if let user = authStore.currentUser {
                    signedInCard(user)
                } else {
                    loginCard
                }
            }
            .padding(.horizontal, 120)
            .padding(.vertical, 48)
        }
    }

    private func signedInCard(_ user: AuthUser) -> some View {
        VStack(alignment: .leading, spacing: 26) {
            HStack(spacing: 24) {
                Image(systemName: "person.crop.circle.fill")
                    .font(.system(size: 72))
                    .foregroundStyle(Color.accentColor)

                VStack(alignment: .leading, spacing: 6) {
                    Text(user.displayName)
                        .font(.title2.weight(.bold))
                    Text("Sesión activa en jkanime.net")
                        .font(.callout)
                        .foregroundStyle(.green)
                }
            }

            HStack(spacing: 32) {
                statBox(title: "Me gusta", value: "\(likedStore.items.count)", icon: "heart.fill")
                statBox(title: "Episodios vistos", value: "\(history.entries.count)", icon: "clock.fill")
            }

            if let statusMessage {
                Text(statusMessage)
                    .font(.callout)
                    .foregroundStyle(.green)
            }

            HStack(spacing: 22) {
                Button {
                    Task {
                        statusMessage = nil
                        await authStore.refreshSession()
                        statusMessage = "Sesión, favoritos e historial sincronizados con jkanime.net."
                    }
                } label: {
                    if authStore.isCheckingSession {
                        ProgressView()
                    } else {
                        Label("Sincronizar cuenta", systemImage: "arrow.triangle.2.circlepath")
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(authStore.isCheckingSession)

                Button(role: .destructive) {
                    Task {
                        isSubmitting = true
                        await authStore.logout()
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
        .padding(44)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    private var loginCard: some View {
        VStack(alignment: .leading, spacing: 24) {
            Text("Iniciar sesión en jkanime.net")
                .font(.title2.weight(.bold))

            Text("Conecta tu cuenta de JKAnime para sincronizar tus favoritos (Me gusta) y tu historial de capítulos sin navegador ni anuncios.")
                .font(.callout)
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 18) {
                TextField("Usuario o correo", text: $identifier)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled(true)

                SecureField("Contraseña", text: $password)
            }

            if let errorMessage {
                Text(errorMessage)
                    .font(.callout)
                    .foregroundStyle(.red)
            }

            if let statusMessage {
                Text(statusMessage)
                    .font(.callout)
                    .foregroundStyle(.green)
            }

            Button {
                Task { await performLogin() }
            } label: {
                if isSubmitting {
                    ProgressView()
                } else {
                    Label("Entrar a mi cuenta", systemImage: "person.badge.key.fill")
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(isSubmitting || identifier.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || password.isEmpty)
        }
        .padding(44)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    private func statBox(title: String, value: String, icon: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(Color.accentColor)
            VStack(alignment: .leading, spacing: 2) {
                Text(value)
                    .font(.title3.weight(.bold))
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func performLogin() async {
        isSubmitting = true
        errorMessage = nil
        statusMessage = nil
        do {
            try await authStore.login(identifier: identifier, password: password)
            password = ""
            statusMessage = "¡Sesión iniciada correctamente!"
        } catch {
            errorMessage = error.localizedDescription
        }
        isSubmitting = false
    }
}
