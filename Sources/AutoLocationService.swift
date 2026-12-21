import Foundation

struct DetectedGeoLocation: Sendable {
    let city: String
    let country: String
    let countryCode: String
    let latitude: Double?
    let longitude: Double?
    let timeZoneIdentifier: String?
}

enum AutoLocationError: LocalizedError {
    case detectionFailed

    var errorDescription: String? {
        switch self {
        case .detectionFailed:
            return "Nije moguće automatski odrediti trenutnu lokaciju."
        }
    }
}

/// Pouzdana automatska detekcija grada i države bez blokiranja na TCC dozvolama za ad-hoc potpisane .app pakete.
/// Koristi primarni HTTPS servis (`ipwho.is`) uz automatski fallback (`ipapi.co`).
final class AutoLocationService: Sendable {
    private let session: URLSession

    init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 10
        config.timeoutIntervalForResource = 15
        config.waitsForConnectivity = false
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.httpAdditionalHeaders = [
            "Accept": "application/json",
            "User-Agent": "VaktijaMenuBar/1.3 (macOS)"
        ]
        self.session = URLSession(configuration: config)
    }

    func detectCurrentLocation() async throws -> DetectedGeoLocation {
        if let primary = try? await fetchFromIPWhoIs() {
            return primary
        }
        if let fallback = try? await fetchFromIPApiCo() {
            return fallback
        }
        throw AutoLocationError.detectionFailed
    }

    /// Mapira detektovanu lokaciju na `LocationSelection`:
    /// - Za BiH (i podržane gradove regije) uparuje tačan ili najbliži grad sa Vaktija.ba radi tačnog Takvima.
    /// - Za sve ostale države vraća `.world(city:country:)` za AlAdhan API.
    static func resolveSelection(
        from detected: DetectedGeoLocation,
        availableVaktijaCities: [City]
    ) -> LocationSelection {
        let cities = availableVaktijaCities.isEmpty ? City.defaultCities : availableVaktijaCities
        let code = detected.countryCode.uppercased()
        let lowerCountry = detected.country.lowercased()
        let isBiH = (code == "BA") || lowerCountry.contains("bosn")

        // 1. Pokušaj tačnog poklapanja naziva grada sa Vaktija.ba (BiH + Sandžak)
        if isBiH || code == "RS" || code == "ME" {
            if let matched = matchVaktijaCity(named: detected.city, in: cities) {
                return .vaktija(cityId: matched.id, cityName: matched.name)
            }
        }

        // 2. Ako je korisnik u BiH, ali ISP vraća općinu/naselje izvan liste (npr. Ilidža, Vogošća),
        //    odaberi geografski najbliži grad sa Vaktija.ba prema koordinatama
        if isBiH {
            if let lat = detected.latitude, let lon = detected.longitude {
                let nearestId = QiblaCalculator.nearestVaktijaCityId(latitude: lat, longitude: lon)
                let nearestName = cities.first(where: { $0.id == nearestId })?.name ?? "Sarajevo"
                return .vaktija(cityId: nearestId, cityName: nearestName)
            }
            return .default
        }

        // 3. Sve ostale države na svijetu → AlAdhan API
        return .world(city: detected.city, country: detected.country)
    }

    // MARK: - IP geolokacijski provajderi

    private func fetchFromIPWhoIs() async throws -> DetectedGeoLocation {
        guard let url = URL(string: "https://ipwho.is/") else {
            throw AutoLocationError.detectionFailed
        }
        let (data, response) = try await session.data(from: url)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw AutoLocationError.detectionFailed
        }

        if let success = json["success"] as? Bool, !success {
            throw AutoLocationError.detectionFailed
        }

        guard let city = nonEmpty(json["city"] as? String),
              let country = nonEmpty(json["country"] as? String) else {
            throw AutoLocationError.detectionFailed
        }

        let countryCode = (json["country_code"] as? String) ?? ""
        let lat = parseDouble(json["latitude"])
        let lon = parseDouble(json["longitude"])
        let tzObj = json["timezone"] as? [String: Any]
        let tzId = nonEmpty(tzObj?["id"] as? String)

        return DetectedGeoLocation(
            city: city,
            country: country,
            countryCode: countryCode,
            latitude: lat,
            longitude: lon,
            timeZoneIdentifier: tzId
        )
    }

    private func fetchFromIPApiCo() async throws -> DetectedGeoLocation {
        guard let url = URL(string: "https://ipapi.co/json/") else {
            throw AutoLocationError.detectionFailed
        }
        let (data, response) = try await session.data(from: url)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw AutoLocationError.detectionFailed
        }

        if json["error"] as? Bool == true {
            throw AutoLocationError.detectionFailed
        }

        guard let city = nonEmpty(json["city"] as? String),
              let country = nonEmpty((json["country_name"] as? String) ?? (json["country"] as? String)) else {
            throw AutoLocationError.detectionFailed
        }

        let countryCode = (json["country_code"] as? String) ?? ""
        let lat = parseDouble(json["latitude"])
        let lon = parseDouble(json["longitude"])
        let tzId = nonEmpty(json["timezone"] as? String)

        return DetectedGeoLocation(
            city: city,
            country: country,
            countryCode: countryCode,
            latitude: lat,
            longitude: lon,
            timeZoneIdentifier: tzId
        )
    }

    // MARK: - Helpers

    private static func matchVaktijaCity(named rawCity: String, in cities: [City]) -> City? {
        let locale = Locale(identifier: "bs_BA")
        let normalizedQuery = normalize(rawCity, locale: locale)

        // Česti alternativni zapisi (npr. Livno → Hlivno, Tomislavgrad → Tomislav-Grad)
        let aliases: [String: String] = [
            "livno": "hlivno",
            "tomislavgrad": "tomislav-grad",
            "mrkonjic grad": "mrkonjic-grad",
            "kotor varos": "kotor-varos",
            "han pijesak": "han-pijesak",
            "skender vakuf": "skender-vakuf",
            "knezevo": "skender-vakuf",
            "gradiska": "bosanska gradiska",
            "dubica": "bosanska dubica",
            "kozarska dubica": "bosanska dubica",
            "novi grad": "bosanski novi",
            "samac": "bosanski samac",
            "brod": "bosanski brod",
            "ilidza": "sarajevo",
            "vogosca": "sarajevo",
            "istocno sarajevo": "sarajevo",
            "east sarajevo": "sarajevo"
        ]
        let target = aliases[normalizedQuery] ?? normalizedQuery

        return cities.first { normalize($0.name, locale: locale) == target }
    }

    private static func normalize(_ text: String, locale: Locale) -> String {
        text
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: locale)
            .lowercased()
    }

    private func nonEmpty(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }

    private func parseDouble(_ raw: Any?) -> Double? {
        if let d = raw as? Double { return d }
        if let n = raw as? NSNumber { return n.doubleValue }
        if let s = raw as? String { return Double(s) }
        return nil
    }
}
