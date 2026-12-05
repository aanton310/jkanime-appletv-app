import Foundation

enum JKAnimeError: LocalizedError {
    case invalidURL
    case networkError(String)
    case noPlayableStreamFound
    case authFailed(String)

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "La dirección de JKAnime no es válida."
        case .networkError(let message):
            return message
        case .noPlayableStreamFound:
            return "No se encontró un enlace de video compatible (Desu, Magi, VOE o MediaFire) para este episodio."
        case .authFailed(let message):
            return message
        }
    }
}

struct JKHomeFeed {
    let heroes: [HeroBanner]
    let latestEpisodes: [AnimeCard]
    let ranking: [AnimeCard]
}

struct JKProfileSessionResult {
    let user: AuthUser?
    let likedAnimes: [AnimeCard]
    let historyEntries: [WatchHistoryEntry]
}

final class JKAnimeService {
    static let shared = JKAnimeService()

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
        config.httpAdditionalHeaders = [
            "User-Agent": userAgent,
            "Accept-Language": "es-419,es;q=0.9,en;q=0.8"
        ]
        session = URLSession(configuration: config)
    }

    // MARK: - Authentication & Account Sync (login.jkanime.net)

    func login(identifier: String, password: String) async throws -> AuthUser {
        let cleanIdentifier = identifier.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanIdentifier.isEmpty, !password.isEmpty else {
            throw JKAnimeError.authFailed("Ingresa tu usuario/correo y contraseña.")
        }

        guard let loginURL = URL(string: "https://login.jkanime.net/api/login") else {
            throw JKAnimeError.invalidURL
        }

        var request = URLRequest(url: loginURL)
        request.httpMethod = "POST"
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/x-www-form-urlencoded; charset=UTF-8", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("https://jkanime.net", forHTTPHeaderField: "Origin")
        request.setValue("https://jkanime.net/", forHTTPHeaderField: "Referer")
        request.httpBody = formEncodedBody([
            ("usuario", cleanIdentifier),
            ("password", password)
        ])

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw JKAnimeError.authFailed("No se recibió respuesta del servidor de acceso.")
        }

        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let hasError = json["error"] as? Bool, hasError {
                let msg = (json["messaje"] as? String) ?? (json["message"] as? String) ?? "Credenciales incorrectas."
                throw JKAnimeError.authFailed(cleanText(msg))
            }
            if let errorInt = json["error"] as? Int, errorInt != 0 {
                let msg = (json["messaje"] as? String) ?? (json["message"] as? String) ?? "Credenciales incorrectas."
                throw JKAnimeError.authFailed(cleanText(msg))
            }

            let token = (json["jkauth"] as? String) ?? ""
            if token.isEmpty {
                let msg = (json["messaje"] as? String) ?? (json["message"] as? String) ?? "No se pudo iniciar sesión."
                throw JKAnimeError.authFailed(cleanText(msg))
            }

            storeAuthCookie(token: token)
            let displayName = (json["usuario"] as? String)
                ?? (json["username"] as? String)
                ?? (json["name"] as? String)
                ?? cleanIdentifier

            return AuthUser(
                id: cleanIdentifier.lowercased(),
                displayName: displayName,
                loginIdentifier: cleanIdentifier,
                apiToken: token
            )
        }

        if http.statusCode >= 400 {
            throw JKAnimeError.authFailed("Usuario o contraseña incorrectos (HTTP \(http.statusCode)).")
        }
        throw JKAnimeError.authFailed("Respuesta inesperada del servidor al iniciar sesión.")
    }

    func fetchProfileSession(token: String, fallbackIdentifier: String) async throws -> JKProfileSessionResult {
        guard !token.isEmpty else {
            return JKProfileSessionResult(user: nil, likedAnimes: [], historyEntries: [])
        }
        storeAuthCookie(token: token)

        guard let userURL = URL(string: "https://login.jkanime.net/api/usuario") else {
            throw JKAnimeError.invalidURL
        }

        var userReq = makeLoginAPIRequest(url: userURL, token: token, pairs: [("api_token", token)])
        userReq.httpMethod = "POST"
        let (userData, userResp) = try await session.data(for: userReq)
        if let http = userResp as? HTTPURLResponse, http.statusCode == 401 {
            return JKProfileSessionResult(user: nil, likedAnimes: [], historyEntries: [])
        }

        var displayName = fallbackIdentifier
        var userID = fallbackIdentifier.lowercased()

        if let dict = try? JSONSerialization.jsonObject(with: userData) as? [String: Any] {
            if let authenticated = dict["authenticated"] as? Bool, !authenticated {
                return JKProfileSessionResult(user: nil, likedAnimes: [], historyEntries: [])
            }
            if let msg = dict["message"] as? String, msg.lowercased().contains("unauthenticated") {
                return JKProfileSessionResult(user: nil, likedAnimes: [], historyEntries: [])
            }
            displayName = (dict["usuario"] as? String)
                ?? (dict["username"] as? String)
                ?? (dict["name"] as? String)
                ?? (dict["nombre"] as? String)
                ?? fallbackIdentifier
            if let numID = dict["id"] {
                userID = "\(numID)"
            }
        }

        async let likedTask = fetchServerFavorites(token: token)
        async let historyTask = fetchServerHistory(token: token)

        let liked = (try? await likedTask) ?? []
        let history = (try? await historyTask) ?? []

        let user = AuthUser(
            id: userID,
            displayName: cleanText(displayName),
            loginIdentifier: fallbackIdentifier,
            apiToken: token
        )
        return JKProfileSessionResult(user: user, likedAnimes: liked, historyEntries: history)
    }

    func checkIsFavorite(animeID: String, token: String) async -> Bool {
        guard !token.isEmpty, let url = URL(string: "https://login.jkanime.net/api/es_guardado") else {
            return false
        }
        let req = makeLoginAPIRequest(url: url, token: token, pairs: [
            ("id", animeID),
            ("api_token", token)
        ])
        guard let (data, _) = try? await session.data(for: req) else { return false }
        let raw = (String(data: data, encoding: .utf8) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return raw == "4" || raw == "\"4\""
    }

    func setFavorite(liked: Bool, detail: AnimeDetail, animeID: String, token: String) async throws {
        guard !token.isEmpty else {
            throw JKAnimeError.authFailed("Debes iniciar sesión en la pestaña Cuenta para sincronizar.")
        }
        storeAuthCookie(token: token)

        if liked {
            guard let url = URL(string: "https://login.jkanime.net/api/guardar_anime") else {
                throw JKAnimeError.invalidURL
            }
            let relativeThumb = detail.imageURL?.absoluteString.replacingOccurrences(of: cdnBase, with: "") ?? ""
            let relativePath = detail.seriesURL.path.isEmpty ? "/\(detail.slug)/" : detail.seriesURL.path
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "es_ES")
            formatter.dateFormat = "d/M/yyyy, H:mm:ss"

            let payloadObj: [String: Any] = [
                "status": detail.status.lowercased().contains("emisi") ? "currently" : "finished",
                "title": detail.title,
                "thumb": relativeThumb,
                "synopsis": String(detail.synopsis.prefix(150)),
                "url": relativePath,
                "date": formatter.string(from: Date()),
                "tipo": detail.type.isEmpty ? "Serie" : detail.type
            ]
            let ainfoData = try JSONSerialization.data(withJSONObject: payloadObj)
            let ainfoStr = String(data: ainfoData, encoding: .utf8) ?? "{}"

            let req = makeLoginAPIRequest(url: url, token: token, pairs: [
                ("ainfo", ainfoStr),
                ("id", animeID),
                ("tag", "4"),
                ("api_token", token)
            ])
            let (data, resp) = try await session.data(for: req)
            if let http = resp as? HTTPURLResponse, http.statusCode >= 400 {
                throw JKAnimeError.networkError("No se pudo guardar en Favoritos (HTTP \(http.statusCode)).")
            }
            let text = String(data: data, encoding: .utf8) ?? ""
            if text.contains("\"token\"") || text == "token" {
                throw JKAnimeError.authFailed("Tu sesión expiró. Inicia sesión nuevamente en Cuenta.")
            }
        } else {
            guard let url = URL(string: "https://login.jkanime.net/api/eliminar_anime") else {
                throw JKAnimeError.invalidURL
            }
            let req = makeLoginAPIRequest(url: url, token: token, pairs: [
                ("id", animeID),
                ("api_token", token)
            ])
            let (_, resp) = try await session.data(for: req)
            if let http = resp as? HTTPURLResponse, http.statusCode >= 400 {
                throw JKAnimeError.networkError("No se pudo quitar de Favoritos (HTTP \(http.statusCode)).")
            }
        }
    }

    func syncWatchedToServer(slug: String, seriesTitle: String, episodeNumber: String, thumbName: String, token: String) async {
        guard !token.isEmpty, let url = URL(string: "https://login.jkanime.net/api/guardar_visto") else {
            return
        }
        let req = makeLoginAPIRequest(url: url, token: token, pairs: [
            ("title", seriesTitle),
            ("anime", slug),
            ("cap", episodeNumber),
            ("thumb", thumbName),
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

    private func fetchServerFavorites(token: String) async throws -> [AnimeCard] {
        guard let url = URL(string: "https://login.jkanime.net/api/animes?orden=none&tag=4&tipo=none&filtro=fecha&estado=none&p=1") else {
            return []
        }
        let req = makeLoginAPIRequest(url: url, token: token, pairs: [("api_token", token)])
        let (data, _) = try await session.data(for: req)
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rows = json["data"] as? [[String: Any]] else {
            return []
        }

        var results: [AnimeCard] = []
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
            results.append(AnimeCard(
                id: seriesURL.absoluteString,
                title: cleanText(title),
                seriesTitle: cleanText(title),
                episodeLabel: "Favorito",
                imageURL: thumb,
                url: seriesURL,
                badge: cleanText(tipo),
                audioBadge: "",
                timeAgo: "",
                isEpisode: false
            ))
        }
        return results
    }

    private func fetchServerHistory(token: String) async throws -> [WatchHistoryEntry] {
        guard let url = URL(string: "https://login.jkanime.net/api/historial_visto?p=1") else {
            return []
        }
        let req = makeLoginAPIRequest(url: url, token: token, pairs: [("api_token", token)])
        let (data, _) = try await session.data(for: req)
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rows = json["data"] as? [[String: Any]] else {
            return []
        }

        var entries: [WatchHistoryEntry] = []
        for row in rows {
            guard let slug = row["anime"] as? String, !slug.isEmpty else { continue }
            let numero = "\(row["numero"] ?? "")"
            guard !numero.isEmpty,
                  let epURL = resolveURL("/\(slug)/\(numero)/"),
                  let seriesURL = resolveURL("/\(slug)/") else { continue }

            let title = (row["titulo"] as? String) ?? slug.replacingOccurrences(of: "-", with: " ").capitalized
            let thumb = (row["thumb"] as? String).flatMap {
                URL(string: "\(cdnBase)/assets/images/animes/video/image_thumb/\($0)")
            } ?? URL(string: "\(cdnBase)/assets/images/animes/image/\(slug).jpg")

            let key = epURL.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            entries.append(WatchHistoryEntry(
                id: key,
                episodeTitle: "\(cleanText(title)) · Episodio \(numero)",
                seriesTitle: cleanText(title),
                episodeURL: epURL,
                seriesURL: seriesURL,
                imageURL: thumb,
                watchedAt: Date()
            ))
        }
        return entries
    }

    // MARK: - Home, Directory, Schedule, Search

    func fetchHome() async throws -> JKHomeFeed {
        let html = try await fetchHTML(url: baseURL)

        let heroes = parseHomeHeroes(in: html)
        let latestEpisodes = Array(parseHomeEpisodes(in: html).prefix(36))
        let ranking = parseTopCards(in: html)

        return JKHomeFeed(heroes: heroes, latestEpisodes: latestEpisodes, ranking: ranking)
    }

    func fetchDirectory(filter: JKDirectoryFilter, page: Int = 1) async throws -> [AnimeCard] {
        guard let url = URL(string: filter.urlString(page: page)) else {
            throw JKAnimeError.invalidURL
        }
        let html = try await fetchHTML(url: url)

        if let jsonString = extractJSObject(named: "var animes =", in: html),
           let data = jsonString.data(using: .utf8),
           let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let items = root["data"] as? [[String: Any]] {
            return items.compactMap { dict in
                guard let title = dict["title"] as? String else { return nil }
                let slug = (dict["slug"] as? String) ?? ""
                let urlStr = (dict["url"] as? String) ?? (slug.isEmpty ? nil : "https://jkanime.net/\(slug)/")
                guard let rawURL = urlStr, let seriesURL = resolveURL(rawURL) else { return nil }

                let imageStr = (dict["image"] as? String) ?? (slug.isEmpty ? nil : "\(cdnBase)/assets/images/animes/image/\(slug).jpg")
                let imageURL = imageStr.flatMap { URL(string: $0) }
                let type = (dict["type"] as? String) ?? "Serie"
                let statusRaw = (dict["status"] as? String) ?? ""
                let statusBadge = statusRaw == "currently" ? "Emisión" : (statusRaw == "finished" ? "Finalizado" : statusRaw)

                return AnimeCard(
                    id: seriesURL.absoluteString,
                    title: cleanText(title),
                    seriesTitle: cleanText(title),
                    episodeLabel: statusBadge,
                    imageURL: imageURL,
                    url: seriesURL,
                    badge: cleanText(type),
                    audioBadge: title.lowercased().contains("latino") ? "LAT" : "",
                    timeAgo: "",
                    isEpisode: false
                )
            }
        }

        return parseAnimeItemGrid(in: html)
    }

    func fetchSchedule() async throws -> [ScheduleDay] {
        guard let url = URL(string: "https://jkanime.net/horario") else {
            throw JKAnimeError.invalidURL
        }
        let html = try await fetchHTML(url: url)
        let chunks = html.components(separatedBy: "<div class='box semana'>")
        var days: [ScheduleDay] = []

        for chunk in chunks.dropFirst() {
            let dayTitle = cleanText(firstMatch(#"<h2[^>]*>(.*?)</h2>"#, in: chunk) ?? "")
            guard !dayTitle.isEmpty else { continue }

            let boxes = chunk.components(separatedBy: "class='box img'")
            var items: [ScheduleItem] = []

            for box in boxes.dropFirst() {
                guard let href = firstMatch(#"href="([^"]+)""#, in: box),
                      let itemURL = resolveURL(href) else { continue }
                let rawTitle = firstMatch(#"title="([^"]+)""#, in: box)
                    ?? firstMatch(#"<h3[^>]*>(.*?)</h3>"#, in: box)
                    ?? ""
                let title = cleanText(rawTitle)
                guard !title.isEmpty else { continue }

                let img = firstMatch(#"src="([^"]+)""#, in: box).flatMap { resolveCDNURL($0) }
                items.append(ScheduleItem(
                    id: "\(dayTitle)-\(itemURL.absoluteString)",
                    title: title,
                    episodeLabel: "Estreno",
                    time: "",
                    state: "Emisión",
                    audioBadge: "",
                    imageURL: img,
                    url: itemURL,
                    isEpisode: false
                ))
            }

            if !items.isEmpty {
                days.append(ScheduleDay(id: dayTitle, dayTitle: dayTitle, items: items))
            }
        }
        return days
    }

    func search(query: String) async throws -> [AnimeCard] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? trimmed
        guard let url = URL(string: "https://jkanime.net/buscar/\(encoded)") else {
            throw JKAnimeError.invalidURL
        }
        let html = try await fetchHTML(url: url)
        return parseAnimeItemGrid(in: html)
    }

    // MARK: - Detail & Episodes

    func fetchAnimeDetail(url: URL) async throws -> AnimeDetail {
        let (html, finalURL) = try await fetchHTMLWithResponse(url: url)
        let slug = finalURL.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")).components(separatedBy: "/").first ?? ""
        let animeID = firstMatch(#"data-anime="(\d+)""#, in: html)
        let csrfToken = firstMatch(#"<meta[^>]*name="csrf-token"[^>]*content="([^"]+)""#, in: html)

        let picBlock = firstMatch(#"(?s)<div class="anime_pic[^"]*"[^>]*>(.*?)</div>"#, in: html) ?? ""
        let imageURL = (firstMatch(#"src="([^"]+)""#, in: picBlock).flatMap { resolveCDNURL($0) })
            ?? (slug.isEmpty ? nil : URL(string: "\(cdnBase)/assets/images/animes/image/\(slug).jpg"))

        let title = cleanText(
            firstMatch(#"(?s)<div class="anime__details__title">\s*<h3>(.*?)</h3>"#, in: html)
                ?? firstMatch(#"(?s)<h3[^>]*>(.*?)</h3>"#, in: html)
                ?? slug.replacingOccurrences(of: "-", with: " ").capitalized
        )

        let synopsis = cleanText(
            firstMatch(#"(?s)<p[^>]*rel="sinopsis"[^>]*>(.*?)</p>"#, in: html) ?? "Sin descripción disponible."
        )

        let type = cleanText(firstMatch(#"<li[^>]*rel="tipo"[^>]*>.*?</span>\s*([^<]+)"#, in: html) ?? "")
        let status = cleanText(firstMatch(#"<div class="enemision[^"]*">([^<]+)</div>"#, in: html) ?? "")
        let episodeCount = cleanText(firstMatch(#"<span>Episodios:</span>\s*([^<]+)"#, in: html) ?? "")
        let duration = cleanText(firstMatch(#"<span>Duracion:</span>\s*([^<]+)"#, in: html) ?? "")
        let studio = cleanText(firstMatch(#"(?s)<span>Studios:</span>.*?<a[^>]*>(.*?)</a>"#, in: html) ?? "")
        let releaseDate = cleanText(firstMatch(#"<span>\s*Emitido:\s*</span>\s*([^<]+)"#, in: html) ?? "")

        let genresBlock = firstMatch(#"(?s)<span>Generos:</span>(.*?)</li>"#, in: html) ?? ""
        let genres = allMatches(#"<a[^>]*>([^<]+)</a>"#, in: genresBlock).map { cleanText($0[1]) }

        let voteStr = firstMatch(#"class="vot"[^>]*>(\d+)<"#, in: html) ?? "0"
        let voteCount = Int(voteStr) ?? 0

        let episodes = await fetchAllEpisodes(animeID: animeID, slug: slug, seriesURL: finalURL, csrfToken: csrfToken)

        return AnimeDetail(
            id: finalURL.absoluteString,
            animeNumericID: animeID,
            slug: slug,
            title: title,
            seriesURL: finalURL,
            imageURL: imageURL,
            synopsis: synopsis,
            status: status,
            type: type,
            releaseDate: releaseDate,
            duration: duration,
            episodeCount: episodeCount.isEmpty || episodeCount == "0" ? "\(episodes.count)" : episodeCount,
            studio: studio,
            season: "",
            genres: genres,
            episodes: episodes,
            reaction: ReactionState(animeNumericID: animeID, isLiked: false, likeCount: voteCount)
        )
    }

    private func fetchAllEpisodes(animeID: String?, slug: String, seriesURL: URL, csrfToken: String?) async -> [EpisodeItem] {
        guard let animeID, !slug.isEmpty else { return [] }
        guard let firstPage = await fetchEpisodePage(animeID: animeID, page: 1, slug: slug, seriesURL: seriesURL, csrfToken: csrfToken) else {
            return []
        }

        var allItems = firstPage.items
        let lastPage = firstPage.lastPage

        if lastPage > 1 {
            let targetPages: [Int] = lastPage <= 12 ? Array(2...lastPage) : Array((lastPage - 9)...lastPage)
            await withTaskGroup(of: [EpisodeItem].self) { group in
                for p in targetPages {
                    group.addTask {
                        await self.fetchEpisodePage(animeID: animeID, page: p, slug: slug, seriesURL: seriesURL, csrfToken: csrfToken)?.items ?? []
                    }
                }
                for await batch in group {
                    allItems.append(contentsOf: batch)
                }
            }
        }

        var seen: Set<String> = []
        let deduped = allItems.filter { seen.insert($0.id).inserted }
        return deduped.sorted { (Double($0.number) ?? 0) > (Double($1.number) ?? 0) }
    }

    private func fetchEpisodePage(
        animeID: String,
        page: Int,
        slug: String,
        seriesURL: URL,
        csrfToken: String?
    ) async -> (items: [EpisodeItem], lastPage: Int)? {
        guard let url = URL(string: "https://jkanime.net/ajax/episodes/\(animeID)/\(page)") else { return nil }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue(seriesURL.absoluteString, forHTTPHeaderField: "Referer")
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
        let items: [EpisodeItem] = rows.compactMap { row in
            let numberStr = "\(row["number"] ?? "")"
            guard !numberStr.isEmpty,
                  let epURL = URL(string: "https://jkanime.net/\(slug)/\(numberStr)/") else {
                return nil
            }
            let title = cleanText((row["title"] as? String) ?? "Episodio \(numberStr)")
            let thumb = (row["image"] as? String).flatMap {
                URL(string: "\(cdnBase)/assets/images/animes/video/image_thumb/\($0)")
            }
            return EpisodeItem(
                id: epURL.absoluteString,
                number: numberStr,
                title: title,
                url: epURL,
                date: "",
                audioBadge: "",
                imageURL: thumb
            )
        }
        return (items, lastPage)
    }

    // MARK: - Episode & Video Mirrors

    func fetchEpisodeInfo(url: URL) async throws -> EpisodeInfo {
        let (html, finalURL) = try await fetchHTMLWithResponse(url: url)

        let pathParts = finalURL.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")).components(separatedBy: "/")
        let slug = pathParts.first
        let epNum = pathParts.count >= 2 ? pathParts[1] : ""
        let seriesURL = slug.flatMap { URL(string: "https://jkanime.net/\($0)/") }

        let episodeTitle = cleanText(
            firstMatch(#"(?s)<h1[^>]*class="[^"]*mb-2[^"]*"[^>]*>(.*?)</h1>"#, in: html)
                ?? firstMatch(#"(?is)<title>(.*?)(?:\s*[—-]\s*JkAnime)?</title>"#, in: html)
                ?? "Episodio \(epNum)"
        )

        let seriesTitle = cleanText(
            firstMatch(#"(?s)<a[^>]*href="https://jkanime\.net/[^/"]+/"[^>]*>([^<]+)</a>"#, in: html)
                ?? slug?.replacingOccurrences(of: "-", with: " ").capitalized
                ?? ""
        )

        let imageURL = (firstMatch(#"<meta[^>]*property="og:image"[^>]*content="([^"]+)""#, in: html).flatMap { resolveCDNURL($0) })
            ?? slug.flatMap { URL(string: "\(cdnBase)/assets/images/animes/image/\($0).jpg") }

        let prevURL = firstMatch(#"(?s)<a[^>]*href="(https://jkanime\.net/[^"]+)"[^>]*>\s*<div[^>]*videonav[^>]*>.*?Anterior"#, in: html)
            .flatMap { resolveURL($0) }
        let nextURL = firstMatch(#"(?s)<a[^>]*href="(https://jkanime\.net/[^"]+)"[^>]*>\s*<div[^>]*videonav[^>]*>.*?Siguiente"#, in: html)
            .flatMap { resolveURL($0) }

        var labelByID: [String: String] = [:]
        for match in allMatches(#"data-id="(\d+)"[^>]*>\s*([^<]+?)\s*</a>"#, in: html) {
            labelByID[match[1]] = cleanText(match[2])
        }

        var mirrors: [VideoMirror] = []

        for match in allMatches(#"video\[(\d+)\]\s*=\s*'<iframe[^>]*src="([^"]+)""#, in: html) {
            let idx = match[1]
            let rawSrc = decodeEntities(match[2])
            guard let embedURL = resolveURL(rawSrc) else { continue }
            let serverName = labelByID[idx] ?? "JKPlayer \(idx)"
            let provider = detectProvider(name: serverName, url: embedURL)
            mirrors.append(VideoMirror(
                id: "jk-\(idx)",
                label: "\(serverName) (Directo HD)",
                language: "SUB / LAT",
                provider: provider,
                url: embedURL
            ))
        }

        if let serversJSON = extractJSArray(named: "var servers =", in: html) ?? extractJSArray(named: "servers =", in: html),
           let data = serversJSON.data(using: .utf8),
           let list = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
            for (index, item) in list.enumerated() {
                guard let remoteB64 = item["remote"] as? String,
                      let decodedData = decodeBase64Flexible(remoteB64),
                      let decodedStr = String(data: decodedData, encoding: .utf8)?
                        .trimmingCharacters(in: .whitespacesAndNewlines),
                      let embedURL = URL(string: decodedStr) else {
                    continue
                }
                let serverName = cleanText((item["server"] as? String) ?? "Servidor")
                let sizeStr = cleanText((item["size"] as? String) ?? "")
                let provider = detectProvider(name: serverName, url: embedURL)
                let label = sizeStr.isEmpty ? serverName : "\(serverName) (\(sizeStr))"
                mirrors.append(VideoMirror(
                    id: "srv-\(index)-\(serverName)",
                    label: label,
                    language: "SUB",
                    provider: provider,
                    url: embedURL
                ))
            }
        }

        return EpisodeInfo(
            episodeTitle: episodeTitle,
            episodeNumber: epNum,
            seriesTitle: seriesTitle.isEmpty ? nil : seriesTitle,
            seriesSlug: slug,
            seriesURL: seriesURL,
            imageURL: imageURL,
            prevEpisodeURL: prevURL,
            nextEpisodeURL: nextURL,
            mirrors: mirrors
        )
    }

    func resolveBestPlayableStream(for info: EpisodeInfo, episodeURL: URL) async throws -> ResolvedStream {
        let playable = info.mirrors.filter { $0.provider.isNativelyPlayable }
        for mirror in playable {
            if let stream = try? await resolveStream(for: mirror, info: info, episodeURL: episodeURL) {
                return stream
            }
        }
        throw JKAnimeError.noPlayableStreamFound
    }

    func resolveStream(for mirror: VideoMirror, info: EpisodeInfo, episodeURL: URL) async throws -> ResolvedStream {
        switch mirror.provider {
        case .desu, .magi, .jkplayer:
            return try await extractJKPlayer(url: mirror.url, providerName: mirror.provider.rawValue, info: info, episodeURL: episodeURL)
        case .voe:
            return try await extractVOE(url: mirror.url, info: info, episodeURL: episodeURL)
        case .mediafire:
            return try await extractMediaFire(url: mirror.url, info: info, episodeURL: episodeURL)
        case .other:
            throw JKAnimeError.noPlayableStreamFound
        }
    }

    // MARK: - Stream Extractors

    private func extractJKPlayer(url: URL, providerName: String, info: EpisodeInfo, episodeURL: URL) async throws -> ResolvedStream {
        let html = try await fetchHTML(url: url, referer: episodeURL.absoluteString)
        let directURLStr = firstMatch(#"(https?://[^\s"'<>\\]+\.(?:m3u8|mp4)[^\s"'<>\\]*)"#, in: html)
        guard let rawStr = directURLStr, let streamURL = URL(string: decodeEntities(rawStr)) else {
            throw JKAnimeError.noPlayableStreamFound
        }

        let playerOrigin = "\(url.scheme ?? "https")://\(url.host ?? "jkanime.net")"
        return ResolvedStream(
            title: info.episodeTitle,
            subtitle: "\(providerName) (Directo sin publicidad)",
            seriesTitle: info.seriesTitle,
            seriesSlug: info.seriesSlug,
            episodeNumber: info.episodeNumber,
            seriesURL: info.seriesURL,
            imageURL: info.imageURL,
            streamURL: streamURL,
            headers: [
                "Referer": "https://jkanime.net/",
                "Origin": playerOrigin,
                "User-Agent": userAgent
            ],
            providerName: providerName,
            episodeURL: episodeURL,
            nextEpisodeURL: info.nextEpisodeURL
        )
    }

    private func extractVOE(url: URL, info: EpisodeInfo, episodeURL: URL) async throws -> ResolvedStream {
        var currentURL = url
        var html = try await fetchHTML(url: currentURL, referer: "https://jkanime.net/")

        for _ in 0..<3 {
            if html.contains(#"<script type="application/json">"#) {
                break
            }
            if let redirectStr = firstMatch(#"window\.location\.href\s*=\s*['"](https?://[^'"]+)['"]"#, in: html),
               let redirectURL = URL(string: redirectStr) {
                currentURL = redirectURL
                html = try await fetchHTML(url: currentURL, referer: url.absoluteString)
            } else {
                break
            }
        }

        guard let encodedPayload = firstMatch(#"<script type="application/json">\s*\[\s*"([^"]+)"\s*\]\s*</script>"#, in: html),
              let jsonDict = decodeVOEPayload(encodedPayload) else {
            throw JKAnimeError.noPlayableStreamFound
        }

        let streamURLString = (jsonDict["source"] as? String) ?? (jsonDict["direct_access_url"] as? String)
        guard let streamStr = streamURLString, let streamURL = URL(string: streamStr) else {
            throw JKAnimeError.noPlayableStreamFound
        }

        let origin = "\(currentURL.scheme ?? "https")://\(currentURL.host ?? "voe.sx")"
        return ResolvedStream(
            title: info.episodeTitle,
            subtitle: "VOE (Sin publicidad)",
            seriesTitle: info.seriesTitle,
            seriesSlug: info.seriesSlug,
            episodeNumber: info.episodeNumber,
            seriesURL: info.seriesURL,
            imageURL: info.imageURL,
            streamURL: streamURL,
            headers: [
                "Referer": "\(origin)/",
                "Origin": origin,
                "User-Agent": userAgent
            ],
            providerName: "VOE",
            episodeURL: episodeURL,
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

        guard let data1 = decodeBase64Flexible(cleaned),
              let step1 = String(data: data1, encoding: .utf8) else {
            return nil
        }

        var shiftedScalars: [UnicodeScalar] = []
        shiftedScalars.reserveCapacity(step1.unicodeScalars.count)
        for scalar in step1.unicodeScalars {
            guard scalar.value >= 3, let next = UnicodeScalar(scalar.value - 3) else {
                return nil
            }
            shiftedScalars.append(next)
        }
        let shifted = String(String.UnicodeScalarView(shiftedScalars))
        let reversed = String(shifted.reversed())
        guard let jsonData = decodeBase64Flexible(reversed),
              let jsonObject = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any] else {
            return nil
        }
        return jsonObject
    }

    private func extractMediaFire(url: URL, info: EpisodeInfo, episodeURL: URL) async throws -> ResolvedStream {
        let html = try await fetchHTML(url: url, referer: "https://jkanime.net/")
        let directHref = firstMatch(#"id="downloadButton"[^>]*href="([^"]+)""#, in: html)
            ?? firstMatch(#"href="(https?://download[^"]+)"[^>]*id="downloadButton""#, in: html)
            ?? firstMatch(#"aria-label="Download file"[^>]*href="([^"]+)""#, in: html)

        guard let href = directHref, let streamURL = URL(string: decodeEntities(href)) else {
            throw JKAnimeError.noPlayableStreamFound
        }

        return ResolvedStream(
            title: info.episodeTitle,
            subtitle: "MediaFire MP4 (Sin publicidad)",
            seriesTitle: info.seriesTitle,
            seriesSlug: info.seriesSlug,
            episodeNumber: info.episodeNumber,
            seriesURL: info.seriesURL,
            imageURL: info.imageURL,
            streamURL: streamURL,
            headers: [
                "User-Agent": userAgent
            ],
            providerName: "MediaFire",
            episodeURL: episodeURL,
            nextEpisodeURL: info.nextEpisodeURL
        )
    }

    private func detectProvider(name: String, url: URL) -> MirrorProvider {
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
        if lowerName.contains("voe") || lowerHost.contains("voe.") {
            return .voe
        }
        if lowerName.contains("mediafire") || lowerHost.contains("mediafire.com") {
            return .mediafire
        }
        return .other
    }

    // MARK: - HTML Parsers

    private func parseHomeHeroes(in html: String) -> [HeroBanner] {
        let blocks = html.components(separatedBy: #"<div class="hero__items set-bg""#)
        var heroes: [HeroBanner] = []

        for block in blocks.dropFirst() {
            let img = firstMatch(#"data-setbg="([^"]+)""#, in: block).flatMap { resolveCDNURL($0) }
            let title = cleanText(firstMatch(#"(?s)<h2[^>]*>(.*?)</h2>"#, in: block) ?? "")
            let synopsis = cleanText(firstMatch(#"(?s)<p[^>]*>(.*?)</p>"#, in: block) ?? "")
            let badge = cleanText(firstMatch(#"(?s)<div class="ainfo">\s*<span>.*?</i>\s*([^<]+)</span>"#, in: block) ?? "Destacado")
            let seriesURL = firstMatch(#"href="(https://jkanime\.net/[^/"]+/)"#, in: block).flatMap { URL(string: $0) }
            guard let url = seriesURL, !title.isEmpty else { continue }

            heroes.append(HeroBanner(
                id: url.absoluteString,
                title: title,
                seriesURL: url,
                imageURL: img,
                rating: "",
                synopsis: synopsis,
                badge: badge,
                audioBadge: title.lowercased().contains("latino") ? "LAT" : ""
            ))
        }
        return heroes
    }

    private func parseHomeEpisodes(in html: String) -> [AnimeCard] {
        let blocks = html.components(separatedBy: #"<div class="mb-4 d-flex align-items-stretch mb-3 dir1">"#)
        var items: [AnimeCard] = []
        var seen: Set<String> = []

        for block in blocks.dropFirst() {
            guard let href = firstMatch(#"href="(https://jkanime\.net/[^/"]+/(\d+)/?)"#, in: block),
                  let epURL = URL(string: href),
                  seen.insert(epURL.absoluteString).inserted else { continue }
            let epMatch = allMatches(#"href="https://jkanime\.net/[^/"]+/(\d+)/?""#, in: block).first
            let epNum = epMatch?[1] ?? ""

            let title = cleanText(firstMatch(#"<h5[^>]*>(.*?)</h5>"#, in: block) ?? "")
            guard !title.isEmpty else { continue }

            let imageURL = firstMatch(#"src="([^"]+)""#, in: block).flatMap { resolveCDNURL($0) }
                ?? firstMatch(#"data-animepic="([^"]+)""#, in: block).flatMap { resolveCDNURL($0) }
            let epLabel = cleanText(firstMatch(#"<span class="badge badge-primary">([^<]+)</span>"#, in: block) ?? "Ep \(epNum)")
            let timeAgo = cleanText(firstMatch(#"ti-clock-hour[^>]*></i>\s*([^<]+)"#, in: block) ?? "")

            items.append(AnimeCard(
                id: epURL.absoluteString,
                title: title,
                seriesTitle: title,
                episodeLabel: epLabel,
                imageURL: imageURL,
                url: epURL,
                badge: "HD",
                audioBadge: title.lowercased().contains("latino") ? "LAT" : "",
                timeAgo: timeAgo,
                isEpisode: true
            ))
        }
        return items
    }

    private func parseTopCards(in html: String) -> [AnimeCard] {
        let blocks = html.components(separatedBy: #"<div class="col toplist"#)
        var items: [AnimeCard] = []

        for block in blocks.dropFirst() {
            guard let href = firstMatch(#"href="(https://jkanime\.net/[^/"]+/)"#, in: block),
                  let seriesURL = URL(string: href) else { continue }
            let title = cleanText(firstMatch(#"<h5 class="card-title">(.*?)</h5>"#, in: block) ?? "")
            guard !title.isEmpty else { continue }

            let imageURL = firstMatch(#"src="([^"]+)""#, in: block).flatMap { resolveCDNURL($0) }
            let rank = cleanText(firstMatch(#"<div[^>]*class="ranking"[^>]*><span>([^<]+)</span>"#, in: block) ?? "")
            let likes = cleanText(firstMatch(#"<div class="card-badge">.*?</i>\s*([^<]+)</div>"#, in: block) ?? "")

            items.append(AnimeCard(
                id: seriesURL.absoluteString,
                title: title,
                seriesTitle: title,
                episodeLabel: rank,
                imageURL: imageURL,
                url: seriesURL,
                badge: likes.isEmpty ? "Top" : "★ \(likes)",
                audioBadge: "",
                timeAgo: "",
                isEpisode: false
            ))
        }
        return items
    }

    private func parseAnimeItemGrid(in html: String) -> [AnimeCard] {
        let blocks = html.components(separatedBy: #"<div class="anime__item">"#)
        var items: [AnimeCard] = []

        for block in blocks.dropFirst() {
            guard let href = firstMatch(#"href="(https://jkanime\.net/[^/"]+/)"#, in: block),
                  let seriesURL = URL(string: href) else { continue }
            let title = cleanText(firstMatch(#"<h5>\s*<a[^>]*>(.*?)</a>\s*</h5>"#, in: block) ?? "")
            guard !title.isEmpty else { continue }

            let img = (firstMatch(#"data-setbg="([^"]+)""#, in: block) ?? firstMatch(#"src="([^"]+)""#, in: block))
                .flatMap { resolveCDNURL($0) }
            let type = cleanText(firstMatch(#"<li class="anime">([^<]+)</li>"#, in: block) ?? "Serie")
            let status = cleanText(firstMatch(#"<ul>\s*<li>([^<]+)</li>"#, in: block) ?? "")

            items.append(AnimeCard(
                id: seriesURL.absoluteString,
                title: title,
                seriesTitle: title,
                episodeLabel: status,
                imageURL: img,
                url: seriesURL,
                badge: type,
                audioBadge: title.lowercased().contains("latino") ? "LAT" : "",
                timeAgo: "",
                isEpisode: false
            ))
        }
        return items
    }

    // MARK: - Networking & Helpers

    private func storeAuthCookie(token: String) {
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

    private func makeLoginAPIRequest(url: URL, token: String, pairs: [(String, String)]) -> URLRequest {
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("application/x-www-form-urlencoded; charset=UTF-8", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("https://jkanime.net", forHTTPHeaderField: "Origin")
        req.setValue("https://jkanime.net/", forHTTPHeaderField: "Referer")
        req.setValue("jkauth=\(token)", forHTTPHeaderField: "Cookie")
        req.httpBody = formEncodedBody(pairs)
        return req
    }

    private func fetchHTML(url: URL, referer: String? = nil) async throws -> String {
        let (html, _) = try await fetchHTMLWithResponse(url: url, referer: referer)
        return html
    }

    private func fetchHTMLWithResponse(url: URL, referer: String? = nil) async throws -> (String, URL) {
        var request = URLRequest(url: url)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        if let referer {
            request.setValue(referer, forHTTPHeaderField: "Referer")
        }

        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse, !(200...399).contains(http.statusCode) {
            throw JKAnimeError.networkError("Error HTTP \(http.statusCode) al conectar con \(url.host ?? "servidor").")
        }
        let html = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
        return (html, response.url ?? url)
    }

    private func formEncodedBody(_ pairs: [(String, String)]) -> Data? {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "+&=")
        let encoded = pairs.map { key, value in
            let k = key.addingPercentEncoding(withAllowedCharacters: allowed) ?? key
            let v = value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
            return "\(k)=\(v)"
        }.joined(separator: "&")
        return encoded.data(using: .utf8)
    }

    private func extractJSObject(named marker: String, in html: String) -> String? {
        extractDelimitedJSON(after: marker, open: "{", close: "}", in: html)
    }

    private func extractJSArray(named marker: String, in html: String) -> String? {
        extractDelimitedJSON(after: marker, open: "[", close: "]", in: html)
    }

    private func extractDelimitedJSON(after marker: String, open: Character, close: Character, in text: String) -> String? {
        guard let markerRange = text.range(of: marker) else { return nil }
        guard let startIdx = text[markerRange.upperBound...].firstIndex(of: open) else { return nil }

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
        let remainder = cleaned.count % 4
        let padded = remainder == 0 ? cleaned : cleaned + String(repeating: "=", count: 4 - remainder)
        return Data(base64Encoded: padded)
    }

    private func resolveURL(_ raw: String) -> URL? {
        let cleaned = decodeEntities(raw).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return nil }
        if cleaned.hasPrefix("//") {
            return URL(string: "https:\(cleaned)")
        }
        if cleaned.hasPrefix("http://") || cleaned.hasPrefix("https://") {
            return URL(string: cleaned)
        }
        return URL(string: cleaned, relativeTo: baseURL)?.absoluteURL
    }

    private func resolveCDNURL(_ raw: String) -> URL? {
        let cleaned = decodeEntities(raw).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return nil }
        if cleaned.hasPrefix("http://") || cleaned.hasPrefix("https://") {
            return URL(string: cleaned)
        }
        if cleaned.hasPrefix("/") {
            return URL(string: "\(cdnBase)\(cleaned)")
        }
        return URL(string: cleaned, relativeTo: baseURL)?.absoluteURL
    }

    private func firstMatch(_ pattern: String, in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        guard let match = regex.firstMatch(in: text, options: [], range: range),
              match.numberOfRanges > 1,
              let captureRange = Range(match.range(at: 1), in: text) else {
            return nil
        }
        return String(text[captureRange])
    }

    private func allMatches(_ pattern: String, in text: String) -> [[String]] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { return [] }
        let range = NSRange(text.startIndex..., in: text)
        return regex.matches(in: text, options: [], range: range).map { match in
            (0..<match.numberOfRanges).compactMap { idx in
                Range(match.range(at: idx), in: text).map { String(text[$0]) }
            }
        }
    }

    private func cleanText(_ html: String) -> String {
        let noTags = html.replacingOccurrences(of: #"<[^>]+>"#, with: " ", options: .regularExpression)
        let decoded = decodeEntities(noTags)
        return decoded.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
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
