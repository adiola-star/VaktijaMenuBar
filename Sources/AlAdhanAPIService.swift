import Foundation

enum AlAdhanAPIError: LocalizedError {
    case invalidURL
    case locationNotFound(city: String, country: String)
    case httpError(statusCode: Int)
    case invalidPayload(String)

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Neispravan URL za AlAdhan API."
        case .locationNotFound(let city, let country):
            return "Lokacija '\(city), \(country)' nije pronađena. Provjerite naziv grada i države (npr. Berlin, Germany)."
        case .httpError(let statusCode):
            return "AlAdhan API je vratio HTTP status \(statusCode)."
        case .invalidPayload(let details):
            return "Neočekivan odgovor sa AlAdhan API-ja: \(details)"
        }
    }
}

/// Klijent za međunarodni AlAdhan API (https://api.aladhan.com/v1) za sve gradove i države na svijetu.
final class AlAdhanAPIService: Sendable {
    private let session: URLSession

    init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 45
        config.waitsForConnectivity = false
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.httpAdditionalHeaders = [
            "Accept": "application/json",
            "User-Agent": "VaktijaMenuBar/1.1 (macOS)"
        ]
        self.session = URLSession(configuration: config)
    }

    /// Preuzima kompletan mjesečni raspored u jednom HTTP zahtjevu:
    /// `https://api.aladhan.com/v1/calendarByCity/{year}/{month}?city=...&country=...[&method=...]`
    func fetchMonth(
        city: String,
        country: String,
        year: Int,
        month: Int,
        method: AlAdhanMethod
    ) async throws -> MonthCache {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "api.aladhan.com"
        components.path = "/v1/calendarByCity/\(year)/\(month)"

        var queryItems: [URLQueryItem] = [
            URLQueryItem(name: "city", value: city),
            URLQueryItem(name: "country", value: country)
        ]
        if let methodId = method.apiQueryValue {
            queryItems.append(URLQueryItem(name: "method", value: String(methodId)))
        }
        components.queryItems = queryItems

        guard let url = components.url else {
            throw AlAdhanAPIError.invalidURL
        }

        let (data, response) = try await session.data(from: url)
        guard let http = response as? HTTPURLResponse else {
            throw AlAdhanAPIError.invalidPayload("Nedostaje HTTP odgovor.")
        }

        if http.statusCode == 400 || http.statusCode == 404 {
            throw AlAdhanAPIError.locationNotFound(city: city, country: country)
        }
        guard (200...299).contains(http.statusCode) else {
            throw AlAdhanAPIError.httpError(statusCode: http.statusCode)
        }

        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw AlAdhanAPIError.invalidPayload("Korijenski JSON nije objekat.")
        }

        if let code = root["code"] as? Int, code != 200 {
            if code == 400 || code == 404 {
                throw AlAdhanAPIError.locationNotFound(city: city, country: country)
            }
            throw AlAdhanAPIError.httpError(statusCode: code)
        }

        guard let daysArray = root["data"] as? [[String: Any]], !daysArray.isEmpty else {
            throw AlAdhanAPIError.locationNotFound(city: city, country: country)
        }

        let selection = LocationSelection.world(city: city, country: country)
        let locationKey = selection.cacheKey(alAdhanMethod: method)
        let displayLocationName = selection.displayName

        var parsedDays: [String: DaySchedule] = [:]
        var resolvedTimeZone: String?
        var resolvedMethodName: String?
        var resolvedLatitude: Double?
        var resolvedLongitude: Double?

        let bosnianLocale = Locale(identifier: "bs_BA")
        let dateFormatter = DateFormatter()
        dateFormatter.locale = bosnianLocale
        dateFormatter.dateFormat = "EEEE, d. MMMM yyyy"

        for (index, dayObj) in daysArray.enumerated() {
            guard let timings = dayObj["timings"] as? [String: Any],
                  let fajr = timings["Fajr"] as? String,
                  let sunrise = timings["Sunrise"] as? String,
                  let dhuhr = timings["Dhuhr"] as? String,
                  let asr = timings["Asr"] as? String,
                  let maghrib = timings["Maghrib"] as? String,
                  let isha = timings["Isha"] as? String else {
                continue
            }

            let dateObj = dayObj["date"] as? [String: Any]
            let gregObj = dateObj?["gregorian"] as? [String: Any]
            let hijriObj = dateObj?["hijri"] as? [String: Any]
            let metaObj = dayObj["meta"] as? [String: Any]

            let dayNumber: Int
            if let dayStr = gregObj?["day"] as? String, let parsed = Int(dayStr), (1...31).contains(parsed) {
                dayNumber = parsed
            } else {
                dayNumber = index + 1
            }

            if resolvedTimeZone == nil, let tz = metaObj?["timezone"] as? String, !tz.isEmpty {
                resolvedTimeZone = tz
            }
            if resolvedMethodName == nil,
               let methodObj = metaObj?["method"] as? [String: Any],
               let name = methodObj["name"] as? String,
               !name.isEmpty {
                resolvedMethodName = name
            }
            if resolvedLatitude == nil, let lat = parseCoordinate(metaObj?["latitude"]) {
                resolvedLatitude = lat
            }
            if resolvedLongitude == nil, let lon = parseCoordinate(metaObj?["longitude"]) {
                resolvedLongitude = lon
            }

            let hijriComps = parseHijriComponents(hijriObj)
                ?? HijriCalendarHelper.hijriDate(
                    year: year,
                    month: month,
                    day: dayNumber,
                    timeZoneIdentifier: resolvedTimeZone
                )
            let hijriString = formatHijriDate(hijriObj)
            let gregorianString = formatGregorianDate(
                year: year,
                month: month,
                day: dayNumber,
                timeZoneId: resolvedTimeZone,
                formatter: dateFormatter
            )

            let cleanedTimes = [fajr, sunrise, dhuhr, asr, maghrib, isha].map { cleanTimeString($0) }

            parsedDays[String(dayNumber)] = DaySchedule(
                year: year,
                month: month,
                day: dayNumber,
                locationKey: locationKey,
                locationName: displayLocationName,
                hijriDate: hijriString,
                hijriComponents: hijriComps,
                gregorianDate: gregorianString,
                timeZoneIdentifier: resolvedTimeZone,
                methodName: resolvedMethodName ?? method.displayName,
                latitude: resolvedLatitude,
                longitude: resolvedLongitude,
                times: cleanedTimes
            )
        }

        guard !parsedDays.isEmpty else {
            throw AlAdhanAPIError.invalidPayload("Nije pronađen nijedan validan dan za \(displayLocationName).")
        }

        return MonthCache(
            locationKey: locationKey,
            locationName: displayLocationName,
            year: year,
            month: month,
            timeZoneIdentifier: resolvedTimeZone,
            methodName: resolvedMethodName ?? method.displayName,
            latitude: resolvedLatitude,
            longitude: resolvedLongitude,
            fetchedAt: Date(),
            days: parsedDays
        )
    }

    // MARK: - Helpers

    /// Pretvara "05:42 (CET)" u čist "05:42".
    private func cleanTimeString(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let first = trimmed.split(whereSeparator: { $0.isWhitespace }).first {
            return String(first)
        }
        return trimmed
    }

    private func parseCoordinate(_ raw: Any?) -> Double? {
        if let num = raw as? Double { return num }
        if let num = raw as? NSNumber { return num.doubleValue }
        if let str = raw as? String { return Double(str) }
        return nil
    }

    private func parseHijriComponents(_ hijriObj: [String: Any]?) -> HijriDateComponents? {
        guard let hijriObj = hijriObj else { return nil }
        let dayStr = (hijriObj["day"] as? String) ?? ""
        let yearStr = (hijriObj["year"] as? String) ?? ""
        let monthObj = hijriObj["month"] as? [String: Any]

        let monthNum: Int?
        if let num = monthObj?["number"] as? Int {
            monthNum = num
        } else if let str = monthObj?["number"] as? String {
            monthNum = Int(str)
        } else {
            monthNum = nil
        }

        guard let day = Int(dayStr), (1...30).contains(day),
              let month = monthNum, (1...12).contains(month),
              let year = Int(yearStr), year >= 1300 else {
            return nil
        }
        return HijriDateComponents(day: day, month: month, year: year)
    }

    private func formatHijriDate(_ hijriObj: [String: Any]?) -> String? {
        guard let hijriObj = hijriObj else { return nil }
        let dayRaw = (hijriObj["day"] as? String) ?? ""
        let dayNum = Int(dayRaw).map(String.init) ?? dayRaw
        let monthObj = hijriObj["month"] as? [String: Any]
        let monthEn = (monthObj?["en"] as? String) ?? ""
        let yearStr = (hijriObj["year"] as? String) ?? ""
        guard !dayNum.isEmpty, !monthEn.isEmpty, !yearStr.isEmpty else { return nil }
        return "\(dayNum). \(monthEn) \(yearStr) H."
    }

    private func formatGregorianDate(
        year: Int,
        month: Int,
        day: Int,
        timeZoneId: String?,
        formatter: DateFormatter
    ) -> String? {
        var cal = Calendar(identifier: .gregorian)
        if let tzId = timeZoneId, let tz = TimeZone(identifier: tzId) {
            cal.timeZone = tz
            formatter.timeZone = tz
        }
        var comps = DateComponents()
        comps.year = year
        comps.month = month
        comps.day = day
        comps.hour = 12
        guard let date = cal.date(from: comps) else { return nil }
        return formatter.string(from: date)
    }
}
