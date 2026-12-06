import Foundation

enum JKClientError: LocalizedError {
    case invalidURL
    case httpError(String)
    case humanVerificationRequired(String)
    case streamUnavailable(String)
    case noStreamFound
    case authError(String)

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "URL no válida."
        case .httpError(let msg):
            return msg
        case .humanVerificationRequired(let msg):
            return msg
        case .streamUnavailable(let msg):
            return msg
        case .noStreamFound:
            return "No se encontró un servidor compatible (Desu, Magi, SaveFiles, MediaFire o VOE) para este episodio."
        case .authError(let msg):
            return msg
        }
    }
}

struct JKHomePayload {
    let heroes: [JKHeroHighlight]
    let latestEpisodes: [JKEpisodeCard]
    let topAnimes: [JKAnimeSummary]
}

struct JKRemoteLibraryPayload {
    let profile: JKAccountProfile?
    let favorites: [JKAnimeSummary]
    let savedItems: [JKSavedAnimeItem]
    let history: [JKHistoryEntry]
}

final class JKNetworkClient {
    static let shared = JKNetworkClient()

    private let baseURL = URL(string: "https://jkanime.net")!
    private let cdnBase = "https://cdn.jkdesa.com"
    private let userAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"
    private let session: URLSession

    private init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 25
        config.timeoutIntervalForResource = 45
        config.httpCookieStorage = HTTPCookieStorage.shared
        config.httpCookieAcceptPolicy = .always
        config.httpShouldSetCookies = true
        config.httpAdditionalHeaders = [
            "User-Agent": userAgent,
            "Accept-Language": "es-419,es;q=0.9,en;q=0.8"
        ]
        session = URLSession(configuration: config)
    }

    // MARK: - Auth & Account Sync (login.jkanime.net)

    func login(identifier: String, password: String) async throws -> JKAccountProfile {
        let cleanID = identifier.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanID.isEmpty, !password.isEmpty else {
            throw JKClientError.authError("Ingresa tu usuario/correo y contraseña.")
        }

        // Pre-warm session and CSRF cookies from jkanime.net just like the web client
        let csrf = await fetchHomeCSRF()

        guard let url = URL(string: "https://login.jkanime.net/api/login") else {
            throw JKClientError.invalidURL
        }

        var request = makeAJAXPostRequest(url: url, csrfToken: csrf, pairs: [
            ("usuario", cleanID),
            ("password", password)
        ])
        request.setValue("application/json, text/javascript, */*; q=0.01", forHTTPHeaderField: "Accept")

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw JKClientError.authError("Sin respuesta del servidor de autenticación.")
        }

        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if isTruthy(json["error"]) {
                let msg = (json["messaje"] as? String)
                    ?? (json["message"] as? String)
                    ?? "Usuario o contraseña incorrectos."
                throw JKClientError.authError(cleanText(msg))
            }

            if http.statusCode >= 400 {
                let msg = (json["messaje"] as? String)
                    ?? (json["message"] as? String)
                    ?? "No se pudo iniciar sesión (HTTP \(http.statusCode))."
                throw JKClientError.authError(cleanText(msg))
            }

            let token = extractTokenString(from: json["jkauth"])
                ?? extractTokenString(from: json["token"])
                ?? cookieValue(named: "jkauth")
                ?? "true"

            storeJKAuthCookie(token)

            let displayName = (json["usuario"] as? String)
                ?? (json["username"] as? String)
                ?? (json["name"] as? String)
                ?? cleanID

            return JKAccountProfile(
                id: cleanID.lowercased(),
                username: cleanText(displayName),
                identifier: cleanID,
                token: token
            )
        }

        if http.statusCode >= 400 {
            throw JKClientError.authError("Usuario o contraseña incorrectos (HTTP \(http.statusCode)).")
        }
        throw JKClientError.authError("El servidor devolvió una respuesta no reconocida.")
    }

    func register(username: String, email: String, password: String, confirmation: String) async throws -> JKAccountProfile {
        let cleanUser = username.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanUser.isEmpty, !cleanEmail.isEmpty, !password.isEmpty else {
            throw JKClientError.authError("Completa todos los campos de registro.")
        }
        guard password == confirmation else {
            throw JKClientError.authError("Las contraseñas no coinciden.")
        }

        let csrf = await fetchHomeCSRF()
        guard let url = URL(string: "https://login.jkanime.net/api/register") else {
            throw JKClientError.invalidURL
        }

        let request = makeAJAXPostRequest(url: url, csrfToken: csrf, pairs: [
            ("usuario", cleanUser),
            ("email", cleanEmail),
            ("password", password),
            ("password_confirmation", confirmation)
        ])

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw JKClientError.authError("Sin respuesta al registrar usuario.")
        }

        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if http.statusCode >= 400 || isTruthy(json["error"]) {
                let msg = (json["message"] as? String)
                    ?? (json["messaje"] as? String)
                    ?? "No se pudo completar el registro."
                throw JKClientError.authError(cleanText(msg))
            }

            let token = extractTokenString(from: json["jkauth"]) ?? cookieValue(named: "jkauth") ?? "true"
            storeJKAuthCookie(token)

            return JKAccountProfile(
                id: cleanUser.lowercased(),
                username: cleanUser,
                identifier: cleanUser,
                token: token
            )
        }

        throw JKClientError.authError("Error al registrar cuenta (HTTP \(http.statusCode)).")
    }

    func fetchSessionAndLibrary(fallbackIdentifier: String, cachedToken: String) async throws -> JKRemoteLibraryPayload {
        if !cachedToken.isEmpty {
            storeJKAuthCookie(cachedToken)
        }

        guard let userURL = URL(string: "https://login.jkanime.net/api/usuario") else {
            throw JKClientError.invalidURL
        }

        let userReq = makeAJAXPostRequest(url: userURL, csrfToken: nil, pairs: [])
        let (userData, userResp) = try await session.data(for: userReq)

        if let http = userResp as? HTTPURLResponse, http.statusCode == 401 {
            return JKRemoteLibraryPayload(profile: nil, favorites: [], savedItems: [], history: [])
        }

        var username = fallbackIdentifier
        var userID = fallbackIdentifier.lowercased()

        if let dict = try? JSONSerialization.jsonObject(with: userData) as? [String: Any] {
            if let auth = dict["authenticated"] as? Bool, !auth {
                return JKRemoteLibraryPayload(profile: nil, favorites: [], savedItems: [], history: [])
            }
            if let msg = dict["message"] as? String, msg.lowercased().contains("unauthenticated") {
                return JKRemoteLibraryPayload(profile: nil, favorites: [], savedItems: [], history: [])
            }

            username = (dict["usuario"] as? String)
                ?? (dict["username"] as? String)
                ?? (dict["name"] as? String)
                ?? fallbackIdentifier
            if let num = dict["id"] {
                userID = "\(num)"
            }
        }

        async let favTask = fetchRemoteFavorites()
        async let savedTask = fetchRemoteSavedAnimes(tag: nil)
        async let histTask = fetchRemoteHistory()

        let favs = (try? await favTask) ?? []
        let saved = (try? await savedTask) ?? []
        let hist = (try? await histTask) ?? []

        let profile = JKAccountProfile(
            id: userID,
            username: cleanText(username),
            identifier: fallbackIdentifier,
            token: cachedToken.isEmpty ? (cookieValue(named: "jkauth") ?? "true") : cachedToken
        )
        return JKRemoteLibraryPayload(profile: profile, favorites: favs, savedItems: saved, history: hist)
    }

    func checkSavedStatus(animeID: String) async -> JKSaveStatus? {
        guard let url = URL(string: "https://login.jkanime.net/api/es_guardado") else { return nil }
        let token = cookieValue(named: "jkauth") ?? ""
        let req = makeAJAXPostRequest(url: url, csrfToken: nil, pairs: [
            ("id", animeID),
            ("api_token", token)
        ])
        guard let (data, _) = try? await session.data(for: req) else { return nil }
        let trimmed = (String(data: data, encoding: .utf8) ?? "")
            .trimmingCharacters(in: CharacterSet(charactersIn: "\" \n\r\t"))
        guard let code = Int(trimmed) else { return nil }
        return JKSaveStatus(rawValue: code)
    }

    func saveAnimeStatus(status: JKSaveStatus?, detail: JKAnimeSeriesDetail, animeID: String) async throws {
        let token = cookieValue(named: "jkauth") ?? ""
        if let status {
            guard let url = URL(string: "https://login.jkanime.net/api/guardar_anime") else {
                throw JKClientError.invalidURL
            }
            let relativeThumb = detail.posterURL?.absoluteString.replacingOccurrences(of: cdnBase, with: "") ?? ""
            let relativePath = detail.seriesURL.path.isEmpty ? "/\(detail.slug)/" : detail.seriesURL.path
            let df = DateFormatter()
            df.locale = Locale(identifier: "es_ES")
            df.dateFormat = "d/M/yyyy, H:mm:ss"

            let infoObj: [String: Any] = [
                "status": detail.status.lowercased().contains("emisi") ? "currently" : "finished",
                "title": detail.title,
                "thumb": relativeThumb,
                "synopsis": String(detail.synopsis.prefix(150)),
                "url": relativePath,
                "date": df.string(from: Date()),
                "tipo": detail.type.isEmpty ? "Serie" : detail.type
            ]
            let ainfoData = try JSONSerialization.data(withJSONObject: infoObj)
            let ainfoStr = String(data: ainfoData, encoding: .utf8) ?? "{}"

            let req = makeAJAXPostRequest(url: url, csrfToken: nil, pairs: [
                ("ainfo", ainfoStr),
                ("id", animeID),
                ("tag", "\(status.rawValue)"),
                ("api_token", token)
            ])
            let (data, resp) = try await session.data(for: req)
            if let http = resp as? HTTPURLResponse, http.statusCode >= 400 {
                throw JKClientError.httpError("No se pudo guardar en \(status.title) (HTTP \(http.statusCode)).")
            }
            let raw = String(data: data, encoding: .utf8) ?? ""
            if raw == "token" || raw == "\"token\"" {
                throw JKClientError.authError("Tu sesión expiró. Vuelve a iniciar sesión en Cuenta.")
            }
        } else {
            guard let url = URL(string: "https://login.jkanime.net/api/eliminar_anime") else {
                throw JKClientError.invalidURL
            }
            let req = makeAJAXPostRequest(url: url, csrfToken: nil, pairs: [
                ("id", animeID),
                ("api_token", token)
            ])
            let (_, resp) = try await session.data(for: req)
            if let http = resp as? HTTPURLResponse, http.statusCode >= 400 {
                throw JKClientError.httpError("No se pudo quitar de Guardado (HTTP \(http.statusCode)).")
            }
        }
    }

    func fetchRemoteSavedAnimes(tag: JKSaveStatus?) async throws -> [JKSavedAnimeItem] {
        let tagParam = tag.map { "\($0.rawValue)" } ?? "none"
        guard let url = URL(string: "https://login.jkanime.net/api/animes?orden=none&tag=\(tagParam)&tipo=none&filtro=fecha&estado=none&p=1") else {
            return []
        }
        let token = cookieValue(named: "jkauth") ?? ""
        let req = makeAJAXPostRequest(url: url, csrfToken: nil, pairs: [("api_token", token)])
        let (data, _) = try await session.data(for: req)
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rows = json["data"] as? [[String: Any]] else {
            return []
        }

        var list: [JKSavedAnimeItem] = []
        for row in rows {
            guard let infoStr = row["info"] as? String,
                  let infoData = infoStr.data(using: .utf8),
                  let info = try? JSONSerialization.jsonObject(with: infoData) as? [String: Any],
                  let rawURL = info["url"] as? String,
                  let seriesURL = resolveURL(rawURL),
                  let title = info["title"] as? String else {
                continue
            }
            let thumb = (info["thumb"] as? String).flatMap { resolveCDNURL($0) }
            let tipo = (info["tipo"] as? String) ?? "Serie"
            let rawTag = (row["tag"] as? Int) ?? Int("\(row["tag"] ?? "")") ?? (tag?.rawValue ?? 0)
            let status = JKSaveStatus(rawValue: rawTag) ?? tag ?? .guardado
            let animeID = (row["anime_id"] as? Int).map { "\($0)" } ?? (row["id"] as? Int).map { "\($0)" }
            let key = JKHistoryStore.normalize(seriesURL)

            list.append(JKSavedAnimeItem(
                id: key,
                animeID: animeID,
                title: cleanText(title),
                seriesURL: seriesURL,
                posterURL: thumb,
                typeLabel: cleanText(tipo),
                status: status,
                savedAt: Date()
            ))
        }
        return list
    }

    func syncWatchedEpisode(slug: String, seriesTitle: String, episodeNumber: String, thumbFilename: String) async {
        guard let url = URL(string: "https://login.jkanime.net/api/guardar_visto") else { return }
        let token = cookieValue(named: "jkauth") ?? ""
        let req = makeAJAXPostRequest(url: url, csrfToken: nil, pairs: [
            ("title", seriesTitle),
            ("anime", slug),
            ("cap", episodeNumber),
            ("thumb", thumbFilename),
            ("api_token", token)
        ])
        _ = try? await session.data(for: req)
    }

    func logout() async {
        if let url = URL(string: "https://login.jkanime.net/salir") {
            var req = URLRequest(url: url)
            req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
            _ = try? await session.data(for: req)
        }
        if let cookies = HTTPCookieStorage.shared.cookies {
            for cookie in cookies where cookie.domain.contains("jkanime.net") {
                HTTPCookieStorage.shared.deleteCookie(cookie)
            }
        }
    }

    private func fetchRemoteFavorites() async throws -> [JKAnimeSummary] {
        guard let url = URL(string: "https://login.jkanime.net/api/animes?orden=none&tag=4&tipo=none&filtro=fecha&estado=none&p=1") else {
            return []
        }
        let token = cookieValue(named: "jkauth") ?? ""
        let req = makeAJAXPostRequest(url: url, csrfToken: nil, pairs: [("api_token", token)])
        let (data, _) = try await session.data(for: req)
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rows = json["data"] as? [[String: Any]] else {
            return []
        }

        var list: [JKAnimeSummary] = []
        for row in rows {
            guard let infoStr = row["info"] as? String,
                  let infoData = infoStr.data(using: .utf8),
                  let info = try? JSONSerialization.jsonObject(with: infoData) as? [String: Any],
                  let rawURL = info["url"] as? String,
                  let seriesURL = resolveURL(rawURL),
                  let title = info["title"] as? String else {
                continue
            }
            let slug = seriesURL.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            let thumb = (info["thumb"] as? String).flatMap { resolveCDNURL($0) }
            let tipo = (info["tipo"] as? String) ?? "Serie"
            list.append(JKAnimeSummary(
                id: seriesURL.absoluteString,
                slug: slug,
                title: cleanText(title),
                seriesURL: seriesURL,
                posterURL: thumb,
                typeLabel: cleanText(tipo),
                statusLabel: "Favorito",
                badgeLabel: "Me gusta"
            ))
        }
        return list
    }

    private func fetchRemoteHistory() async throws -> [JKHistoryEntry] {
        guard let url = URL(string: "https://login.jkanime.net/api/historial_visto?p=1") else {
            return []
        }
        let token = cookieValue(named: "jkauth") ?? ""
        let req = makeAJAXPostRequest(url: url, csrfToken: nil, pairs: [("api_token", token)])
        let (data, _) = try await session.data(for: req)
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rows = json["data"] as? [[String: Any]] else {
            return []
        }

        var list: [JKHistoryEntry] = []
        for row in rows {
            guard let slug = row["anime"] as? String, !slug.isEmpty else { continue }
            let numero = "\(row["numero"] ?? "")"
            guard !numero.isEmpty,
                  let epURL = resolveURL("/\(slug)/\(numero)/"),
                  let seriesURL = resolveURL("/\(slug)/") else { continue }

            let rawTitle = (row["titulo"] as? String) ?? slug.replacingOccurrences(of: "-", with: " ").capitalized
            let title = cleanText(rawTitle)
            let thumb = (row["thumb"] as? String).flatMap {
                URL(string: "\(cdnBase)/assets/images/animes/video/image_thumb/\($0)")
            } ?? URL(string: "\(cdnBase)/assets/images/animes/image/\(slug).jpg")

            let key = JKHistoryStore.normalize(epURL)
            list.append(JKHistoryEntry(
                id: key,
                episodeTitle: "Episodio \(numero)",
                seriesTitle: title,
                episodeNumber: numero,
                slug: slug,
                episodeURL: epURL,
                seriesURL: seriesURL,
                thumbnailURL: thumb,
                watchedAt: Date()
            ))
        }
        return list
    }

    // MARK: - Home, Catalog, Schedule, Search

    func fetchHome() async throws -> JKHomePayload {
        let html = try await fetchHTML(url: baseURL)
        return JKHomePayload(
            heroes: parseHeroHighlights(in: html),
            latestEpisodes: Array(parseRecentEpisodes(in: html).prefix(32)),
            topAnimes: parseTopAnimes(in: html)
        )
    }

    func fetchCatalog(category: JKCatalogCategory, page: Int = 1) async throws -> (items: [JKAnimeSummary], hasNextPage: Bool) {
        guard let url = category.pageURL(page: page) else {
            throw JKClientError.invalidURL
        }
        let html = try await fetchHTML(url: url)

        if let jsonString = extractDelimitedJSON(after: "var animes =", open: "{", close: "}", in: html),
           let data = jsonString.data(using: .utf8),
           let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let rows = root["data"] as? [[String: Any]] {
            let current = (root["current_page"] as? Int) ?? page
            let last = (root["last_page"] as? Int) ?? page

            let parsed: [JKAnimeSummary] = rows.compactMap { row in
                guard let title = row["title"] as? String else { return nil }
                let slug = (row["slug"] as? String) ?? ""
                let urlStr = (row["url"] as? String) ?? (slug.isEmpty ? nil : "https://jkanime.net/\(slug)/")
                guard let rawURL = urlStr, let seriesURL = resolveURL(rawURL) else { return nil }

                let imgStr = (row["image"] as? String) ?? (slug.isEmpty ? nil : "\(cdnBase)/assets/images/animes/image/\(slug).jpg")
                let tipo = (row["tipo"] as? String) ?? (row["type"] as? String) ?? "Serie"
                let estado = (row["estado"] as? String) ?? ((row["status"] as? String) == "currently" ? "En emisión" : "Concluido")

                return JKAnimeSummary(
                    id: seriesURL.absoluteString,
                    slug: slug,
                    title: cleanText(title),
                    seriesURL: seriesURL,
                    posterURL: imgStr.flatMap { URL(string: $0) },
                    typeLabel: cleanText(tipo),
                    statusLabel: cleanText(estado),
                    badgeLabel: ""
                )
            }
            return (parsed, current < last)
        }

        let fallback = parseAnimeItemCards(in: html)
        return (fallback, fallback.count >= 12)
    }

    func fetchSchedule() async throws -> [JKScheduleDay] {
        guard let url = URL(string: "https://jkanime.net/horario") else {
            throw JKClientError.invalidURL
        }
        let html = try await fetchHTML(url: url)
        let chunks = html.components(separatedBy: "<div class='box semana'>")
        var days: [JKScheduleDay] = []

        for chunk in chunks.dropFirst() {
            let dayName = cleanText(firstMatch(#"(?s)<h2[^>]*>(.*?)</h2>"#, in: chunk) ?? "")
            guard !dayName.isEmpty else { continue }

            let boxes = chunk.components(separatedBy: "class='box img'")
            var items: [JKAnimeSummary] = []

            for box in boxes.dropFirst() {
                guard let href = firstMatch(#"href="([^"]+)""#, in: box),
                      let seriesURL = resolveURL(href) else { continue }
                let rawTitle = firstMatch(#"title="([^"]+)""#, in: box)
                    ?? firstMatch(#"(?s)<h3[^>]*>(.*?)</h3>"#, in: box)
                    ?? ""
                let title = cleanText(rawTitle)
                guard !title.isEmpty else { continue }

                let slug = seriesURL.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                let poster = firstMatch(#"src="([^"]+)""#, in: box).flatMap { resolveCDNURL($0) }
                items.append(JKAnimeSummary(
                    id: "\(dayName)-\(seriesURL.absoluteString)",
                    slug: slug,
                    title: title,
                    seriesURL: seriesURL,
                    posterURL: poster,
                    typeLabel: "Estreno",
                    statusLabel: "En emisión",
                    badgeLabel: dayName
                ))
            }

            if !items.isEmpty {
                days.append(JKScheduleDay(id: dayName, dayName: dayName, items: items))
            }
        }
        return days
    }

    static func normalizeSearchQuery(_ raw: String) -> String {
        raw.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func search(query: String, page: Int = 1) async throws -> (items: [JKAnimeSummary], hasNextPage: Bool) {
        let normalized = Self.normalizeSearchQuery(query)
        guard !normalized.isEmpty else { return ([], false) }

        let primary = try await fetchSearchPage(term: normalized, page: page)
        if !primary.items.isEmpty || page > 1 {
            return primary
        }

        for candidate in buildSearchFallbackQueries(for: normalized) {
            try Task.checkCancellation()
            let fallback = try await fetchSearchPage(term: candidate, page: 1)
            if !fallback.items.isEmpty {
                return fallback
            }
        }
        return ([], false)
    }

    private func fetchSearchPage(term: String, page: Int) async throws -> (items: [JKAnimeSummary], hasNextPage: Bool) {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~ ")
        let encoded = (term.addingPercentEncoding(withAllowedCharacters: allowed) ?? term)
            .replacingOccurrences(of: " ", with: "%20")
        let suffix = page > 1 ? "/\(page)/" : "/"
        guard let url = URL(string: "https://jkanime.net/buscar/\(encoded)\(suffix)") else {
            throw JKClientError.invalidURL
        }
        let html = try await fetchHTML(url: url)
        var seen = Set<String>()
        let items = parseAnimeItemCards(in: html).filter { seen.insert($0.id).inserted }
        let hasNext = html.contains("/buscar/\(encoded)/\(page + 1)") || html.contains("nav__next")
        return (items, hasNext)
    }

    private func buildSearchFallbackQueries(for normalized: String) -> [String] {
        var candidates: [String] = []
        var seen = Set<String>([normalized.lowercased()])

        func appendCandidate(_ raw: String) {
            let clean = Self.normalizeSearchQuery(raw)
            let key = clean.lowercased()
            guard !clean.isEmpty, clean.count >= 2, !seen.contains(key) else { return }
            seen.insert(key)
            candidates.append(clean)
        }

        let noPunctuation = normalized.replacingOccurrences(
            of: "[:\\-—–/()\\[\\]¡!¿?'\".,·]+",
            with: " ",
            options: .regularExpression
        )
        let folded = noPunctuation.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "es_ES"))
        appendCandidate(noPunctuation)
        appendCandidate(folded)

        let strippedSeason = noPunctuation.replacingOccurrences(
            of: "\\b(temporada|season|parte|part|sub espanol|sub español|audio latino|latino|s)\\s*\\d*\\b",
            with: " ",
            options: [.regularExpression, .caseInsensitive]
        )
        appendCandidate(strippedSeason)

        if let colonPrefix = normalized.components(separatedBy: ":").first {
            appendCandidate(colonPrefix)
        }
        return candidates
    }

    // MARK: - Series Detail & Episodes

    func fetchSeriesDetail(seriesURL: URL) async throws -> JKAnimeSeriesDetail {
        let (html, finalURL) = try await fetchHTMLWithResponse(url: seriesURL)
        let slug = finalURL.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")).components(separatedBy: "/").first ?? ""
        let animeID = firstMatch(#"data-anime="(\d+)""#, in: html)
        let csrfToken = firstMatch(#"<meta[^>]*name="csrf-token"[^>]*content="([^"]+)""#, in: html)

        let picBlock = firstMatch(#"(?s)<div class="anime_pic[^"]*"[^>]*>(.*?)</div>"#, in: html) ?? ""
        let posterURL = firstMatch(#"src="([^"]+)""#, in: picBlock).flatMap { resolveCDNURL($0) }
            ?? (slug.isEmpty ? nil : URL(string: "\(cdnBase)/assets/images/animes/image/\(slug).jpg"))

        let infoSection = firstMatch(#"(?s)class="anime_info[^"]*">(.*?)</section>"#, in: html)
            ?? firstMatch(#"(?s)class="anime__details__text[^"]*">(.*?)</div>\s*</div>"#, in: html)
            ?? ""
        let title = cleanText(
            firstMatch(#"(?s)<h3[^>]*>(.*?)</h3>"#, in: infoSection)
                ?? firstMatch(#"(?s)<h1[^>]*>(.*?)</h1>"#, in: infoSection)
                ?? firstMatch(#"(?is)<title>(.*?)(?:\s*[—-]\s*JkAnime)?</title>"#, in: html)
                ?? slug.replacingOccurrences(of: "-", with: " ").capitalized
        )

        let synopsis = cleanText(
            firstMatch(#"(?s)<p[^>]*class="[^"]*scroll[^"]*"[^>]*>(.*?)</p>"#, in: infoSection)
                ?? firstMatch(#"(?s)<p[^>]*rel="sinopsis"[^>]*>(.*?)</p>"#, in: html)
                ?? firstMatch(#"(?s)<p[^>]*>(.*?)</p>"#, in: infoSection)
                ?? "Sin descripción disponible."
        )

        let type = cleanText(firstMatch(#"<li[^>]*rel="tipo"[^>]*>.*?</span>\s*([^<]+)"#, in: html) ?? "Serie")
        let status = cleanText(firstMatch(#"<div class="enemision[^"]*">([^<]+)</div>"#, in: html) ?? "")
        let episodeCount = cleanText(firstMatch(#"<span>Episodios:</span>\s*([^<]+)"#, in: html) ?? "")
        let duration = cleanText(firstMatch(#"<span>Duracion:</span>\s*([^<]+)"#, in: html) ?? "")
        let studio = cleanText(firstMatch(#"(?s)<span>Studios:</span>.*?<a[^>]*>(.*?)</a>"#, in: html) ?? "")
        let releaseDate = cleanText(firstMatch(#"<span>\s*Emitido:\s*</span>\s*([^<]+)"#, in: html) ?? "")
        let quality = cleanText(firstMatch(#"<span>Calidad:</span>\s*([^<]+)"#, in: html) ?? "")
        let score = cleanText(firstMatch(#"<span>Puntuaci[oó]n:</span>\s*([^<]+)"#, in: html) ?? "")

        let genresBlock = firstMatch(#"(?s)<span>Generos:</span>(.*?)</li>"#, in: html) ?? ""
        let genres = allMatches(#"<a[^>]*>([^<]+)</a>"#, in: genresBlock).map { cleanText($0[1]) }

        let epBatch = await fetchInitialEpisodesForSeries(animeID: animeID, slug: slug, refererURL: finalURL, csrfToken: csrfToken)

        return JKAnimeSeriesDetail(
            id: finalURL.absoluteString,
            animeID: animeID,
            slug: slug,
            title: title,
            seriesURL: finalURL,
            posterURL: posterURL,
            synopsis: synopsis,
            type: type,
            status: status,
            episodeCount: episodeCount.isEmpty || episodeCount == "0" ? "\(epBatch.episodes.count)" : episodeCount,
            duration: duration,
            releaseDate: releaseDate,
            studio: studio,
            quality: quality,
            score: score,
            genres: genres,
            episodes: epBatch.episodes,
            totalEpisodePages: epBatch.totalPages,
            loadedEpisodePages: epBatch.loadedPages,
            isLikedOnServer: false,
            savedStatusOnServer: nil
        )
    }

    private func fetchInitialEpisodesForSeries(
        animeID: String?,
        slug: String,
        refererURL: URL,
        csrfToken: String?
    ) async -> (episodes: [JKEpisodeEntry], totalPages: Int, loadedPages: Set<Int>) {
        guard let animeID, !slug.isEmpty else { return ([], 1, []) }
        guard let first = await fetchEpisodeAjaxPage(animeID: animeID, page: 1, slug: slug, refererURL: refererURL, csrfToken: csrfToken) else {
            return ([], 1, [])
        }

        var collected = first.items
        var loadedPages: Set<Int> = [1]
        if first.lastPage > 1 {
            let pages: [Int] = first.lastPage <= 12
                ? Array(2...first.lastPage)
                : Array((first.lastPage - 9)...first.lastPage)
            await withTaskGroup(of: (Int, [JKEpisodeEntry]).self) { group in
                for p in pages {
                    group.addTask {
                        let items = await self.fetchEpisodeAjaxPage(animeID: animeID, page: p, slug: slug, refererURL: refererURL, csrfToken: csrfToken)?.items ?? []
                        return (p, items)
                    }
                }
                for await (p, batch) in group {
                    if !batch.isEmpty {
                        loadedPages.insert(p)
                        collected.append(contentsOf: batch)
                    }
                }
            }
        }

        return (deduplicatedAndSortedEpisodes(collected), first.lastPage, loadedPages)
    }

    func fetchEpisodeBatch(
        animeID: String,
        slug: String,
        pages: [Int],
        refererURL: URL
    ) async -> (episodes: [JKEpisodeEntry], loadedPages: Set<Int>) {
        let csrfToken = await fetchCSRF(for: refererURL)
        var collected: [JKEpisodeEntry] = []
        var loaded: Set<Int> = []

        await withTaskGroup(of: (Int, [JKEpisodeEntry]).self) { group in
            for p in pages {
                group.addTask {
                    let items = await self.fetchEpisodeAjaxPage(animeID: animeID, page: p, slug: slug, refererURL: refererURL, csrfToken: csrfToken)?.items ?? []
                    return (p, items)
                }
            }
            for await (p, batch) in group {
                if !batch.isEmpty {
                    loaded.insert(p)
                    collected.append(contentsOf: batch)
                }
            }
        }
        return (collected, loaded)
    }

    func mergeEpisodes(_ existing: [JKEpisodeEntry], with incoming: [JKEpisodeEntry]) -> [JKEpisodeEntry] {
        deduplicatedAndSortedEpisodes(existing + incoming)
    }

    private func deduplicatedAndSortedEpisodes(_ list: [JKEpisodeEntry]) -> [JKEpisodeEntry] {
        var seen: Set<String> = []
        return list
            .filter { seen.insert($0.id).inserted }
            .sorted { (Double($0.number) ?? 0) > (Double($1.number) ?? 0) }
    }

    private func fetchEpisodeAjaxPage(
        animeID: String,
        page: Int,
        slug: String,
        refererURL: URL,
        csrfToken: String?
    ) async -> (items: [JKEpisodeEntry], lastPage: Int)? {
        guard let url = URL(string: "https://jkanime.net/ajax/episodes/\(animeID)/\(page)") else { return nil }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue(refererURL.absoluteString, forHTTPHeaderField: "Referer")
        req.setValue("https://jkanime.net", forHTTPHeaderField: "Origin")
        req.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With")
        req.setValue("application/x-www-form-urlencoded; charset=UTF-8", forHTTPHeaderField: "Content-Type")
        if let csrfToken, !csrfToken.isEmpty {
            req.setValue(csrfToken, forHTTPHeaderField: "X-CSRF-TOKEN")
            req.httpBody = formEncodedBody([("_token", csrfToken)])
        }

        guard let (data, _) = try? await session.data(for: req),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rows = json["data"] as? [[String: Any]] else {
            return nil
        }

        let lastPage = (json["last_page"] as? Int) ?? 1
        let items: [JKEpisodeEntry] = rows.compactMap { row in
            let numberStr = "\(row["number"] ?? "")"
            guard !numberStr.isEmpty,
                  let epURL = URL(string: "https://jkanime.net/\(slug)/\(numberStr)/") else {
                return nil
            }
            let title = cleanText((row["title"] as? String) ?? "Episodio \(numberStr)")
            let thumb = (row["image"] as? String).flatMap {
                URL(string: "\(cdnBase)/assets/images/animes/video/image_thumb/\($0)")
            }
            return JKEpisodeEntry(
                id: epURL.absoluteString,
                number: numberStr,
                title: title,
                episodeURL: epURL,
                thumbnailURL: thumb
            )
        }
        return (items, lastPage)
    }

    // MARK: - Episode Sources & Extractors

    func resolveEpisodeSources(episodeURL: URL) async throws -> JKEpisodePlaybackInfo {
        let (html, finalURL) = try await fetchHTMLWithResponse(url: episodeURL)
        let parts = finalURL.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")).components(separatedBy: "/")
        let slug = parts.first ?? ""
        let epNum = parts.count >= 2 ? parts[1] : ""
        let seriesURL = slug.isEmpty ? nil : URL(string: "https://jkanime.net/\(slug)/")

        let rawEpTitle = cleanText(
            firstMatch(#"(?s)<h1[^>]*class="[^"]*mb-2[^"]*"[^>]*>(.*?)</h1>"#, in: html)
                ?? firstMatch(#"(?is)<title>(.*?)</title>"#, in: html)
                ?? "Episodio \(epNum)"
        )
        let epTitle = rawEpTitle
            .replacingOccurrences(of: #"\s*-\s*anime\s+.*\s+online\s+jkanime$"#, with: "", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: #"\s*[—-]\s*JkAnime$"#, with: "", options: [.regularExpression, .caseInsensitive])
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let escapedSlug = NSRegularExpression.escapedPattern(for: slug)
        let seriesAnchorPattern = "(?is)<a[^>]*href=\"(?:https?://jkanime\\.net)?/\(escapedSlug)/?\"[^>]*>([^<]+)</a>"
        let seriesTitle = cleanText(
            firstMatch(seriesAnchorPattern, in: html)
                ?? slug.replacingOccurrences(of: "-", with: " ").capitalized
        )

        let thumbURL = firstMatch(#"<meta[^>]*property="og:image"[^>]*content="([^"]+)""#, in: html).flatMap { resolveCDNURL($0) }
            ?? (slug.isEmpty ? nil : URL(string: "\(cdnBase)/assets/images/animes/image/\(slug).jpg"))

        let prevURL = firstMatch(#"(?s)<a[^>]*href="(https://jkanime\.net/[^"]+)"[^>]*>\s*<div[^>]*videonav[^>]*>.*?Anterior"#, in: html)
            .flatMap { resolveURL($0) }
        let nextURL = firstMatch(#"(?s)<a[^>]*href="(https://jkanime\.net/[^"]+)"[^>]*>\s*<div[^>]*videonav[^>]*>.*?Siguiente"#, in: html)
            .flatMap { resolveURL($0) }

        var serverNamesByIndex: [String: String] = [:]
        for m in allMatches(#"data-id="(\d+)"[^>]*>\s*([^<]+?)\s*</a>"#, in: html) {
            serverNamesByIndex[m[1]] = cleanText(m[2])
        }

        var sources: [JKStreamSource] = []

        for m in allMatches(#"video\[(\d+)\]\s*=\s*'<iframe[^>]*src="([^"]+)""#, in: html) {
            let idx = m[1]
            let rawSrc = decodeEntities(m[2])
            guard let embedURL = resolveURL(rawSrc) else { continue }
            let name = serverNamesByIndex[idx] ?? "JKPlayer \(idx)"
            sources.append(JKStreamSource(
                id: "jk-\(idx)",
                displayName: "\(name) · HD Sin Anuncios",
                kind: classifyServer(name: name, url: embedURL),
                sourceURL: embedURL,
                sizeLabel: "HLS"
            ))
        }

        if let serversJSON = extractDelimitedJSON(after: "var servers =", open: "[", close: "]", in: html)
            ?? extractDelimitedJSON(after: "servers =", open: "[", close: "]", in: html),
           let data = serversJSON.data(using: .utf8),
           let array = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
            for (index, item) in array.enumerated() {
                guard let remoteB64 = item["remote"] as? String,
                      let decodedData = decodeBase64Flexible(remoteB64),
                      let decodedStr = String(data: decodedData, encoding: .utf8)?
                        .trimmingCharacters(in: .whitespacesAndNewlines),
                      let url = URL(string: decodedStr) else {
                    continue
                }
                let name = cleanText((item["server"] as? String) ?? "Servidor")
                let size = cleanText((item["size"] as? String) ?? "")
                sources.append(JKStreamSource(
                    id: "srv-\(index)-\(name)",
                    displayName: size.isEmpty ? name : "\(name) (\(size))",
                    kind: classifyServer(name: name, url: url),
                    sourceURL: url,
                    sizeLabel: size
                ))
            }
        }

        return JKEpisodePlaybackInfo(
            episodeTitle: epTitle,
            seriesTitle: seriesTitle,
            episodeNumber: epNum,
            slug: slug,
            episodeURL: finalURL,
            seriesURL: seriesURL,
            thumbnailURL: thumbURL,
            prevEpisodeURL: prevURL,
            nextEpisodeURL: nextURL,
            sources: sources
        )
    }

    func resolveBestPlayableVideo(info: JKEpisodePlaybackInfo) async throws -> JKPlayableVideo {
        let supported = info.sources.filter { $0.kind.supportsNativeTVPlayback }
        let ordered = supported.sorted { sourcePriority($0.kind) < sourcePriority($1.kind) }
        var errors: [String] = []
        for source in ordered {
            do {
                return try await extractPlayableVideo(source: source, info: info)
            } catch {
                errors.append("\(source.kind.rawValue): \(error.localizedDescription)")
            }
        }
        if errors.isEmpty {
            throw JKClientError.noStreamFound
        }
        throw JKClientError.streamUnavailable(errors.joined(separator: " · "))
    }

    private func sourcePriority(_ kind: JKServerKind) -> Int {
        switch kind {
        case .desu: return 0
        case .magi: return 1
        case .jkplayer: return 2
        case .savefiles: return 3
        case .mediafire: return 4
        case .voe: return 5
        case .unsupported: return 99
        }
    }

    func extractPlayableVideo(source: JKStreamSource, info: JKEpisodePlaybackInfo) async throws -> JKPlayableVideo {
        switch source.kind {
        case .desu, .magi, .jkplayer:
            return try await extractJKPlayerStream(source: source, info: info)
        case .savefiles:
            return try await extractSaveFilesStream(url: source.sourceURL, info: info)
        case .voe:
            return try await extractVOEStream(url: source.sourceURL, info: info)
        case .mediafire:
            return try await extractMediaFireStream(url: source.sourceURL, info: info)
        case .unsupported:
            throw JKClientError.noStreamFound
        }
    }

    private func extractSaveFilesStream(url: URL, info: JKEpisodePlaybackInfo) async throws -> JKPlayableVideo {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieAcceptPolicy = .always
        config.httpShouldSetCookies = true
        config.httpAdditionalHeaders = ["User-Agent": userAgent]
        let ephemeral = URLSession(configuration: config)
        defer { ephemeral.invalidateAndCancel() }

        var getReq = URLRequest(url: url)
        getReq.setValue("https://jkanime.net/", forHTTPHeaderField: "Referer")
        let (getData, getResp) = try await ephemeral.data(for: getReq)
        let resolvedURL = getResp.url ?? url
        let html = String(data: getData, encoding: .utf8) ?? String(decoding: getData, as: UTF8.self)

        let origin = "\(resolvedURL.scheme ?? "https")://\(resolvedURL.host ?? "savefiles.com")"
        let actionPath = firstMatch(#"<form[^>]*action="([^"]+)""#, in: html) ?? "/dl"
        guard let postURL = URL(string: actionPath, relativeTo: resolvedURL)?.absoluteURL else {
            throw JKClientError.streamUnavailable("SaveFiles devolvió una ruta de formulario inválida.")
        }

        let fileCode = firstMatch(#"<input[^>]*name="file_code"[^>]*value="([^"]+)""#, in: html)
            ?? firstMatch(#"value="([^"]+)"[^>]*name="file_code""#, in: html)
            ?? resolvedURL.deletingPathExtension().lastPathComponent
                .replacingOccurrences(of: "embed-", with: "")
        guard !fileCode.isEmpty else {
            throw JKClientError.streamUnavailable("No se encontró el código de archivo en SaveFiles.")
        }

        var postReq = URLRequest(url: postURL)
        postReq.httpMethod = "POST"
        postReq.setValue(resolvedURL.absoluteString, forHTTPHeaderField: "Referer")
        postReq.setValue(origin, forHTTPHeaderField: "Origin")
        postReq.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        postReq.httpBody = formEncodedBody([
            ("op", "embed"),
            ("file_code", fileCode),
            ("auto", "1"),
            ("referer", "https://jkanime.net/")
        ])

        let (postData, _) = try await ephemeral.data(for: postReq)
        let postHTML = String(data: postData, encoding: .utf8) ?? String(decoding: postData, as: UTF8.self)

        guard let direct = firstMatch(#"file\s*:\s*['"](https?://[^'"]+\.(?:m3u8|mp4)[^'"]*)['"]"#, in: postHTML)
            ?? firstMatch(#"(https?://[^\s"'<>\\]+master\.m3u8[^\s"'<>\\]*)"#, in: postHTML)
            ?? firstMatch(#"(https?://[^\s"'<>\\]+\.(?:m3u8|mp4)[^\s"'<>\\]*)"#, in: postHTML),
              let streamURL = URL(string: decodeEntities(direct)) else {
            throw JKClientError.streamUnavailable("SaveFiles no devolvió un flujo MP4 o HLS reproducible.")
        }

        return JKPlayableVideo(
            episodeTitle: info.episodeTitle,
            seriesTitle: info.seriesTitle,
            episodeNumber: info.episodeNumber,
            slug: info.slug,
            episodeURL: info.episodeURL,
            seriesURL: info.seriesURL,
            thumbnailURL: info.thumbnailURL,
            streamURL: streamURL,
            headers: [
                "Referer": resolvedURL.absoluteString,
                "Origin": origin,
                "User-Agent": userAgent
            ],
            serverLabel: "SaveFiles",
            prevEpisodeURL: info.prevEpisodeURL,
            nextEpisodeURL: info.nextEpisodeURL
        )
    }

    private func extractJKPlayerStream(source: JKStreamSource, info: JKEpisodePlaybackInfo) async throws -> JKPlayableVideo {
        let html = try await fetchHTML(url: source.sourceURL, referer: info.episodeURL.absoluteString)
        guard let directStr = firstMatch(#"(https?://[^\s"'<>\\]+\.(?:m3u8|mp4)[^\s"'<>\\]*)"#, in: html),
              let streamURL = URL(string: decodeEntities(directStr)) else {
            throw JKClientError.noStreamFound
        }

        return JKPlayableVideo(
            episodeTitle: info.episodeTitle,
            seriesTitle: info.seriesTitle,
            episodeNumber: info.episodeNumber,
            slug: info.slug,
            episodeURL: info.episodeURL,
            seriesURL: info.seriesURL,
            thumbnailURL: info.thumbnailURL,
            streamURL: streamURL,
            headers: [
                "Referer": "https://jkanime.net/",
                "Origin": "https://jkanime.net",
                "User-Agent": userAgent
            ],
            serverLabel: source.kind.rawValue,
            prevEpisodeURL: info.prevEpisodeURL,
            nextEpisodeURL: info.nextEpisodeURL
        )
    }

    private func extractVOEStream(url: URL, info: JKEpisodePlaybackInfo) async throws -> JKPlayableVideo {
        var currentURL = url
        var html = try await fetchHTML(url: currentURL, referer: "https://jkanime.net/")

        for _ in 0..<3 {
            if html.contains(#"<script type="application/json">"#) { break }
            if let redirectStr = firstMatch(#"window\.location\.href\s*=\s*['"](https?://[^'"]+)['"]"#, in: html),
               let redirectURL = URL(string: redirectStr) {
                currentURL = redirectURL
                html = try await fetchHTML(url: currentURL, referer: url.absoluteString)
            } else {
                break
            }
        }

        if html.contains("altcha-widget") || html.contains("Confirm you&#039;re human") || html.contains("Confirm you're human") {
            throw JKClientError.humanVerificationRequired("VOE requiere verificación humana en navegador y no admite reproducción directa en Apple TV.")
        }

        guard let encodedPayload = firstMatch(#"<script type="application/json">\s*\[\s*"([^"]+)"\s*\]\s*</script>"#, in: html),
              let decoded = decodeVOEPayload(encodedPayload),
              let streamStr = (decoded["source"] as? String) ?? (decoded["direct_access_url"] as? String),
              let streamURL = URL(string: streamStr) else {
            throw JKClientError.streamUnavailable("No se encontró flujo MP4/HLS en VOE.")
        }

        let origin = "\(currentURL.scheme ?? "https")://\(currentURL.host ?? "voe.sx")"
        return JKPlayableVideo(
            episodeTitle: info.episodeTitle,
            seriesTitle: info.seriesTitle,
            episodeNumber: info.episodeNumber,
            slug: info.slug,
            episodeURL: info.episodeURL,
            seriesURL: info.seriesURL,
            thumbnailURL: info.thumbnailURL,
            streamURL: streamURL,
            headers: [
                "Referer": "\(origin)/",
                "Origin": origin,
                "User-Agent": userAgent
            ],
            serverLabel: "VOE",
            prevEpisodeURL: info.prevEpisodeURL,
            nextEpisodeURL: info.nextEpisodeURL
        )
    }

    private func decodeVOEPayload(_ encoded: String) -> [String: Any]? {
        let rot13 = String(encoded.unicodeScalars.map { scalar -> Character in
            let v = scalar.value
            if v >= 65 && v <= 90 {
                return Character(UnicodeScalar(((v - 65 + 13) % 26) + 65)!)
            } else if v >= 97 && v <= 122 {
                return Character(UnicodeScalar(((v - 97 + 13) % 26) + 97)!)
            }
            return Character(scalar)
        })

        var cleaned = rot13
        for marker in ["@$", "^^", "~@", "#&", "%?", "!!", "*~", "_"] {
            cleaned = cleaned.replacingOccurrences(of: marker, with: "")
        }

        guard let d1 = decodeBase64Flexible(cleaned),
              let s1 = String(data: d1, encoding: .utf8) else {
            return nil
        }

        var shifted: [UnicodeScalar] = []
        shifted.reserveCapacity(s1.unicodeScalars.count)
        for scalar in s1.unicodeScalars {
            guard scalar.value >= 3, let next = UnicodeScalar(scalar.value - 3) else {
                return nil
            }
            shifted.append(next)
        }
        let reversed = String(String(String.UnicodeScalarView(shifted)).reversed())
        guard let jsonData = decodeBase64Flexible(reversed),
              let obj = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any] else {
            return nil
        }
        return obj
    }

    private func extractMediaFireStream(url: URL, info: JKEpisodePlaybackInfo) async throws -> JKPlayableVideo {
        let html = try await fetchHTML(url: url, referer: "https://jkanime.net/")
        let directHref = firstMatch(#"id="downloadButton"[^>]*href="([^"]+)""#, in: html)
            ?? firstMatch(#"href="(https?://download[^"]+)"[^>]*id="downloadButton""#, in: html)
            ?? firstMatch(#"aria-label="Download file"[^>]*href="([^"]+)""#, in: html)

        guard let href = directHref, let streamURL = URL(string: decodeEntities(href)) else {
            throw JKClientError.streamUnavailable("MediaFire no devolvió enlace de descarga directo.")
        }
        let ext = streamURL.pathExtension.lowercased()
        if ["zip", "rar", "7z", "tar", "gz"].contains(ext) {
            throw JKClientError.streamUnavailable("MediaFire devolvió un archivo comprimido (.\(ext)) incompatible con Apple TV.")
        }

        return JKPlayableVideo(
            episodeTitle: info.episodeTitle,
            seriesTitle: info.seriesTitle,
            episodeNumber: info.episodeNumber,
            slug: info.slug,
            episodeURL: info.episodeURL,
            seriesURL: info.seriesURL,
            thumbnailURL: info.thumbnailURL,
            streamURL: streamURL,
            headers: ["User-Agent": userAgent],
            serverLabel: "MediaFire",
            prevEpisodeURL: info.prevEpisodeURL,
            nextEpisodeURL: info.nextEpisodeURL
        )
    }

    private func classifyServer(name: String, url: URL) -> JKServerKind {
        let lowerName = name.lowercased()
        let lowerHost = (url.host ?? "").lowercased()
        let lowerPath = url.path.lowercased()

        if lowerName.contains("desu") || (lowerPath.contains("/jkplayer/um") && !lowerPath.contains("umv")) {
            return .desu
        }
        if lowerName.contains("magi") || lowerPath.contains("/jkplayer/umv") {
            return .magi
        }
        if lowerHost.contains("jkanime.net") && lowerPath.contains("/jkplayer/") {
            return .jkplayer
        }
        if lowerName.contains("savefiles") || lowerHost.contains("savefiles") || lowerHost.contains("streamhls") {
            return .savefiles
        }
        if lowerName.contains("voe") || lowerHost.contains("voe.") {
            return .voe
        }
        if lowerName.contains("mediafire") || lowerHost.contains("mediafire.com") {
            return .mediafire
        }
        return .unsupported
    }

    // MARK: - Home & Search Parsers

    private func parseHeroHighlights(in html: String) -> [JKHeroHighlight] {
        let blocks = html.components(separatedBy: #"<div class="hero__items set-bg""#)
        var list: [JKHeroHighlight] = []

        for block in blocks.dropFirst() {
            let img = firstMatch(#"data-setbg="([^"]+)""#, in: block).flatMap { resolveCDNURL($0) }
            let title = cleanText(firstMatch(#"(?s)<h2[^>]*>(.*?)</h2>"#, in: block) ?? "")
            let synopsis = cleanText(firstMatch(#"(?s)<p[^>]*>(.*?)</p>"#, in: block) ?? "")
            let badge = cleanText(firstMatch(#"(?s)<div class="ainfo">\s*<span>.*?</i>\s*([^<]+)</span>"#, in: block) ?? "Destacado")
            guard let href = firstMatch(#"href="(https://jkanime\.net/[^/"]+/)"#, in: block),
                  let url = URL(string: href),
                  !title.isEmpty else { continue }

            list.append(JKHeroHighlight(
                id: url.absoluteString,
                title: title,
                synopsis: synopsis,
                badge: badge,
                seriesURL: url,
                backdropURL: img
            ))
        }
        return list
    }

    private func parseRecentEpisodes(in html: String) -> [JKEpisodeCard] {
        let blocks = html.components(separatedBy: #"<div class="mb-4 d-flex align-items-stretch mb-3 dir1">"#)
        var list: [JKEpisodeCard] = []
        var seen: Set<String> = []

        for block in blocks.dropFirst() {
            guard let href = firstMatch(#"href="(https://jkanime\.net/[^/"]+/\d+/?)"#, in: block),
                  let epURL = URL(string: href),
                  seen.insert(epURL.absoluteString).inserted else { continue }

            let parts = epURL.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")).components(separatedBy: "/")
            let slug = parts.first ?? ""
            let epNum = parts.count >= 2 ? parts[1] : ""
            let seriesURL = slug.isEmpty ? nil : URL(string: "https://jkanime.net/\(slug)/")

            let title = cleanText(firstMatch(#"<h5[^>]*>(.*?)</h5>"#, in: block) ?? "")
            guard !title.isEmpty else { continue }

            let img = firstMatch(#"src="([^"]+)""#, in: block).flatMap { resolveCDNURL($0) }
                ?? firstMatch(#"data-animepic="([^"]+)""#, in: block).flatMap { resolveCDNURL($0) }
            let time = cleanText(firstMatch(#"ti-clock-hour[^>]*></i>\s*([^<]+)"#, in: block) ?? "")

            list.append(JKEpisodeCard(
                id: epURL.absoluteString,
                title: title,
                episodeNumber: epNum,
                episodeURL: epURL,
                seriesURL: seriesURL,
                thumbnailURL: img,
                timeLabel: time
            ))
        }
        return list
    }

    private func parseTopAnimes(in html: String) -> [JKAnimeSummary] {
        let blocks = html.components(separatedBy: #"<div class="col toplist"#)
        var list: [JKAnimeSummary] = []

        for block in blocks.dropFirst() {
            guard let href = firstMatch(#"href="(https://jkanime\.net/[^/"]+/)"#, in: block),
                  let seriesURL = URL(string: href) else { continue }
            let title = cleanText(firstMatch(#"<h5 class="card-title">(.*?)</h5>"#, in: block) ?? "")
            guard !title.isEmpty else { continue }

            let slug = seriesURL.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            let poster = firstMatch(#"src="([^"]+)""#, in: block).flatMap { resolveCDNURL($0) }
            let rank = cleanText(firstMatch(#"<div[^>]*class="ranking"[^>]*><span>([^<]+)</span>"#, in: block) ?? "")
            let likes = cleanText(firstMatch(#"<div class="card-badge">.*?</i>\s*([^<]+)</div>"#, in: block) ?? "")

            list.append(JKAnimeSummary(
                id: seriesURL.absoluteString,
                slug: slug,
                title: title,
                seriesURL: seriesURL,
                posterURL: poster,
                typeLabel: rank.isEmpty ? "Top" : rank,
                statusLabel: likes.isEmpty ? "" : "★ \(likes)",
                badgeLabel: rank
            ))
        }
        return list
    }

    private func parseAnimeItemCards(in html: String) -> [JKAnimeSummary] {
        let blocks = html.components(separatedBy: #"<div class="anime__item">"#)
        var list: [JKAnimeSummary] = []

        for block in blocks.dropFirst() {
            guard let href = firstMatch(#"href="(https://jkanime\.net/[^/"]+/)"#, in: block),
                  let seriesURL = URL(string: href) else { continue }
            let title = cleanText(firstMatch(#"(?s)<h5>\s*<a[^>]*>(.*?)</a>\s*</h5>"#, in: block) ?? "")
            guard !title.isEmpty else { continue }

            let slug = seriesURL.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            let poster = (firstMatch(#"data-setbg="([^"]+)""#, in: block) ?? firstMatch(#"src="([^"]+)""#, in: block))
                .flatMap { resolveCDNURL($0) }
            let tipo = cleanText(firstMatch(#"<li class="anime">([^<]+)</li>"#, in: block) ?? "Serie")
            let estado = cleanText(firstMatch(#"<ul>\s*<li>([^<]+)</li>"#, in: block) ?? "")

            list.append(JKAnimeSummary(
                id: seriesURL.absoluteString,
                slug: slug,
                title: title,
                seriesURL: seriesURL,
                posterURL: poster,
                typeLabel: tipo,
                statusLabel: estado,
                badgeLabel: ""
            ))
        }
        return list
    }

    // MARK: - Networking & Helpers

    private func fetchHomeCSRF() async -> String? {
        await fetchCSRF(for: baseURL)
    }

    private func fetchCSRF(for url: URL) async -> String? {
        guard let html = try? await fetchHTML(url: url) else { return nil }
        return firstMatch(#"<meta[^>]*name="csrf-token"[^>]*content="([^"]+)""#, in: html)
    }

    private func makeAJAXPostRequest(url: URL, csrfToken: String?, pairs: [(String, String)]) -> URLRequest {
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("application/x-www-form-urlencoded; charset=UTF-8", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json, text/javascript, */*; q=0.01", forHTTPHeaderField: "Accept")
        req.setValue("https://jkanime.net", forHTTPHeaderField: "Origin")
        req.setValue("https://jkanime.net/", forHTTPHeaderField: "Referer")
        req.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With")
        if let csrfToken, !csrfToken.isEmpty {
            req.setValue(csrfToken, forHTTPHeaderField: "X-CSRF-TOKEN")
        }
        if !pairs.isEmpty {
            req.httpBody = formEncodedBody(pairs)
        }
        return req
    }

    private func storeJKAuthCookie(_ token: String) {
        let props: [HTTPCookiePropertyKey: Any] = [
            .domain: ".jkanime.net",
            .path: "/",
            .name: "jkauth",
            .value: token,
            .secure: "TRUE"
        ]
        if let cookie = HTTPCookie(properties: props) {
            HTTPCookieStorage.shared.setCookie(cookie)
        }
    }

    private func cookieValue(named name: String) -> String? {
        HTTPCookieStorage.shared.cookies?.first(where: {
            $0.name == name && $0.domain.contains("jkanime.net")
        })?.value
    }

    private func isTruthy(_ value: Any?) -> Bool {
        if let b = value as? Bool { return b }
        if let i = value as? Int { return i != 0 }
        if let s = value as? String { return s.lowercased() == "true" || s == "1" }
        return false
    }

    private func extractTokenString(from value: Any?) -> String? {
        if let s = value as? String, !s.isEmpty, s != "null" { return s }
        if let b = value as? Bool, b { return "true" }
        if let i = value as? Int, i != 0 { return "\(i)" }
        return nil
    }

    private func fetchHTML(url: URL, referer: String? = nil) async throws -> String {
        let (html, _) = try await fetchHTMLWithResponse(url: url, referer: referer)
        return html
    }

    private func fetchHTMLWithResponse(url: URL, referer: String? = nil) async throws -> (String, URL) {
        var req = URLRequest(url: url)
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        if let referer {
            req.setValue(referer, forHTTPHeaderField: "Referer")
        }
        let (data, resp) = try await session.data(for: req)
        if let http = resp as? HTTPURLResponse, !(200...399).contains(http.statusCode) {
            throw JKClientError.httpError("Error HTTP \(http.statusCode) al conectar con \(url.host ?? "jkanime.net").")
        }
        let html = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
        return (html, resp.url ?? url)
    }

    private func formEncodedBody(_ pairs: [(String, String)]) -> Data? {
        var unreserved = CharacterSet.alphanumerics
        unreserved.insert(charactersIn: "-._~")
        let encoded = pairs.map { key, value in
            let k = key.addingPercentEncoding(withAllowedCharacters: unreserved) ?? key
            let v = value.addingPercentEncoding(withAllowedCharacters: unreserved) ?? value
            return "\(k)=\(v)"
        }.joined(separator: "&")
        return encoded.data(using: .utf8)
    }

    private func extractDelimitedJSON(after marker: String, open: Character, close: Character, in text: String) -> String? {
        guard let markerRange = text.range(of: marker),
              let startIdx = text[markerRange.upperBound...].firstIndex(of: open) else { return nil }

        var depth = 0
        var inString = false
        var escaped = false
        var idx = startIdx

        while idx < text.endIndex {
            let ch = text[idx]
            if escaped {
                escaped = false
            } else if ch == "\\" && inString {
                escaped = true
            } else if ch == "\"" {
                inString.toggle()
            } else if !inString {
                if ch == open {
                    depth += 1
                } else if ch == close {
                    depth -= 1
                    if depth == 0 {
                        return String(text[startIdx...idx])
                    }
                }
            }
            idx = text.index(after: idx)
        }
        return nil
    }

    private func decodeBase64Flexible(_ raw: String) -> Data? {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let rem = cleaned.count % 4
        let padded = rem == 0 ? cleaned : cleaned + String(repeating: "=", count: 4 - rem)
        return Data(base64Encoded: padded)
    }

    private func resolveURL(_ raw: String) -> URL? {
        let cleaned = decodeEntities(raw).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return nil }
        if cleaned.hasPrefix("//") { return URL(string: "https:\(cleaned)") }
        if cleaned.hasPrefix("http://") || cleaned.hasPrefix("https://") { return URL(string: cleaned) }
        return URL(string: cleaned, relativeTo: baseURL)?.absoluteURL
    }

    private func resolveCDNURL(_ raw: String) -> URL? {
        let cleaned = decodeEntities(raw).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return nil }
        if cleaned.hasPrefix("http://") || cleaned.hasPrefix("https://") { return URL(string: cleaned) }
        if cleaned.hasPrefix("/") { return URL(string: "\(cdnBase)\(cleaned)") }
        return URL(string: cleaned, relativeTo: baseURL)?.absoluteURL
    }

    private func firstMatch(_ pattern: String, in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        guard let m = regex.firstMatch(in: text, options: [], range: range),
              m.numberOfRanges > 1,
              let r = Range(m.range(at: 1), in: text) else {
            return nil
        }
        return String(text[r])
    }

    private func allMatches(_ pattern: String, in text: String) -> [[String]] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { return [] }
        let range = NSRange(text.startIndex..., in: text)
        return regex.matches(in: text, options: [], range: range).map { m in
            (0..<m.numberOfRanges).compactMap { idx in
                Range(m.range(at: idx), in: text).map { String(text[$0]) }
            }
        }
    }

    private func cleanText(_ html: String) -> String {
        html.replacingOccurrences(of: #"<[^>]+>"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#039;", with: "'")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&nbsp;", with: " ")
    }

    private func decodeEntities(_ text: String) -> String {
        text.replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#039;", with: "'")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "\\/", with: "/")
    }
}
