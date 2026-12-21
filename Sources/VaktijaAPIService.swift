import Foundation

enum VaktijaAPIError: LocalizedError {
    case invalidURL
    case httpError(statusCode: Int)
    case invalidPayload(String)

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Neispravan URL za Vaktija API."
        case .httpError(let statusCode):
            return "API je vratio HTTP status \(statusCode)."
        case .invalidPayload(let details):
            return "Neočekivan format odgovora sa API-ja: \(details)"
        }
    }
}

/// Klijent za zvanični API https://api.vaktija.ba/vaktija/v1
final class VaktijaAPIService: Sendable {
    private let baseURL = "https://api.vaktija.ba/vaktija/v1"
    private let session: URLSession

    init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 45
        config.waitsForConnectivity = false
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.httpAdditionalHeaders = [
            "Accept": "application/json",
            "User-Agent": "VaktijaMenuBar/1.0 (macOS)"
        ]
        self.session = URLSession(configuration: config)
    }

    // MARK: - Pojedinačni dan

    /// Dohvata raspored za tačan dan:
    /// `https://api.vaktija.ba/vaktija/v1/{lokacija}/{godina}/{mjesec}/{dan}`
    func fetchDay(
        locationId: Int,
        year: Int,
        month: Int,
        day: Int,
        fallbackLocationName: String
    ) async throws -> DaySchedule {
        guard let url = URL(string: "\(baseURL)/\(locationId)/\(year)/\(month)/\(day)") else {
            throw VaktijaAPIError.invalidURL
        }

        let data = try await performGET(url: url)
        return try parseDayPayload(
            data: data,
            locationId: locationId,
            year: year,
            month: month,
            day: day,
            fallbackLocationName: fallbackLocationName
        )
    }

    // MARK: - Cijeli mjesec (za offline keš)

    /// Dohvata i kešira kompletan mjesečni raspored.
    /// Prvo pokušava jednim zahtjevom putem mjesečnog endpointa,
    /// a ako format odstupa, pouzdano povlači dane preko zvaničnog dnevnog endpointa.
    func fetchMonth(
        locationId: Int,
        year: Int,
        month: Int,
        fallbackLocationName: String
    ) async throws -> MonthCache {
        if let monthly = try? await fetchMonthSingleRequest(
            locationId: locationId,
            year: year,
            month: month,
            fallbackLocationName: fallbackLocationName
        ), monthly.days.count >= 28 {
            return monthly
        }

        return try await fetchMonthDayByDay(
            locationId: locationId,
            year: year,
            month: month,
            fallbackLocationName: fallbackLocationName
        )
    }

    private func fetchMonthSingleRequest(
        locationId: Int,
        year: Int,
        month: Int,
        fallbackLocationName: String
    ) async throws -> MonthCache {
        guard let url = URL(string: "\(baseURL)/\(locationId)/\(year)/\(month)") else {
            throw VaktijaAPIError.invalidURL
        }

        let data = try await performGET(url: url)
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw VaktijaAPIError.invalidPayload("Korijenski JSON nije objekat.")
        }

        let locationName = (root["lokacija"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            ?? fallbackLocationName

        // API za mjesec vraća niz pod ključem "dan" (ili "dani").
        let rawDays: [[String: Any]]
        if let danArray = root["dan"] as? [[String: Any]] {
            rawDays = danArray
        } else if let daniArray = root["dani"] as? [[String: Any]] {
            rawDays = daniArray
        } else {
            throw VaktijaAPIError.invalidPayload("Nedostaje polje 'dan' u mjesečnom odgovoru.")
        }

        let locationKey = "vaktija-\(locationId)"
        let coords = QiblaCalculator.vaktijaCoordinates(forLocationId: locationId)
        var parsedDays: [String: DaySchedule] = [:]
        for (index, dayObj) in rawDays.enumerated() {
            guard let vakat = dayObj["vakat"] as? [String], vakat.count == 6 else {
                continue
            }

            let dayNumber: Int
            if let explicitId = dayObj["id"] as? Int, (1...31).contains(explicitId) {
                dayNumber = explicitId
            } else {
                dayNumber = index + 1
            }

            let (hijri, gregorian) = extractDates(from: dayObj["datum"])
            let hijriComps = HijriCalendarHelper.parseBosnianHijriString(hijri)
                ?? HijriCalendarHelper.hijriDate(
                    year: year,
                    month: month,
                    day: dayNumber,
                    timeZoneIdentifier: "Europe/Sarajevo"
                )
            parsedDays[String(dayNumber)] = DaySchedule(
                year: year,
                month: month,
                day: dayNumber,
                locationKey: locationKey,
                locationName: locationName,
                hijriDate: hijri,
                hijriComponents: hijriComps,
                gregorianDate: gregorian,
                timeZoneIdentifier: "Europe/Sarajevo",
                methodName: "Takvim IZ BiH",
                latitude: coords.latitude,
                longitude: coords.longitude,
                times: vakat
            )
        }

        guard !parsedDays.isEmpty else {
            throw VaktijaAPIError.invalidPayload("Nije pronađen nijedan validan dan u mjesečnom odgovoru.")
        }

        return MonthCache(
            locationKey: locationKey,
            locationName: locationName,
            year: year,
            month: month,
            timeZoneIdentifier: "Europe/Sarajevo",
            methodName: "Takvim IZ BiH",
            latitude: coords.latitude,
            longitude: coords.longitude,
            fetchedAt: Date(),
            days: parsedDays
        )
    }

    /// Fallback: povlači sve dane u mjesecu paralelno (max 4 istovremena zahtjeva)
    /// koristeći `/{lokacija}/{godina}/{mjesec}/{dan}`.
    private func fetchMonthDayByDay(
        locationId: Int,
        year: Int,
        month: Int,
        fallbackLocationName: String
    ) async throws -> MonthCache {
        let totalDays = Self.numberOfDays(inMonth: month, year: year)
        var daysMap: [String: DaySchedule] = [:]
        var resolvedLocationName = fallbackLocationName

        let batchSize = 4
        var currentDay = 1
        while currentDay <= totalDays {
            let batchEnd = min(currentDay + batchSize - 1, totalDays)
            let range = currentDay...batchEnd

            let batchResults: [DaySchedule] = try await withThrowingTaskGroup(of: DaySchedule.self) { group in
                for day in range {
                    group.addTask {
                        try await self.fetchDay(
                            locationId: locationId,
                            year: year,
                            month: month,
                            day: day,
                            fallbackLocationName: fallbackLocationName
                        )
                    }
                }

                var collected: [DaySchedule] = []
                for try await schedule in group {
                    collected.append(schedule)
                }
                return collected
            }

            for schedule in batchResults {
                daysMap[String(schedule.day)] = schedule
                if !schedule.locationName.isEmpty {
                    resolvedLocationName = schedule.locationName
                }
            }

            currentDay = batchEnd + 1
        }

        guard !daysMap.isEmpty else {
            throw VaktijaAPIError.invalidPayload("Nije moguće preuzeti dane za \(month)/\(year).")
        }

        let coords = QiblaCalculator.vaktijaCoordinates(forLocationId: locationId)
        return MonthCache(
            locationKey: "vaktija-\(locationId)",
            locationName: resolvedLocationName,
            year: year,
            month: month,
            timeZoneIdentifier: "Europe/Sarajevo",
            methodName: "Takvim IZ BiH",
            latitude: coords.latitude,
            longitude: coords.longitude,
            fetchedAt: Date(),
            days: daysMap
        )
    }

    // MARK: - Lista lokacija

    /// Dohvata ažurnu listu gradova sa `https://api.vaktija.ba/vaktija/v1/lokacije`.
    func fetchLocations() async throws -> [City] {
        guard let url = URL(string: "\(baseURL)/lokacije") else {
            throw VaktijaAPIError.invalidURL
        }

        let data = try await performGET(url: url)

        // Format 1: JSON niz stringova ["Banovići", "Banja Luka", ...]
        if let jsonNames = try? JSONDecoder().decode([String].self, from: data), !jsonNames.isEmpty {
            return jsonNames.enumerated().map {
                City(id: $0.offset, name: $0.element.trimmingCharacters(in: .whitespacesAndNewlines))
            }
        }

        // Format 2: Tekst razdvojen tačka-zarezom "Banovići; Banja Luka; ..."
        if let rawText = String(data: data, encoding: .utf8) {
            let names = rawText
                .split(separator: ";")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            if names.count > 10 {
                return names.enumerated().map { City(id: $0.offset, name: $0.element) }
            }
        }

        throw VaktijaAPIError.invalidPayload("Nepoznat format za /lokacije.")
    }

    // MARK: - Helpers

    private func performGET(url: URL) async throws -> Data {
        let (data, response) = try await session.data(from: url)
        guard let http = response as? HTTPURLResponse else {
            throw VaktijaAPIError.invalidPayload("Nedostaje HTTP odgovor.")
        }
        guard (200...299).contains(http.statusCode) else {
            throw VaktijaAPIError.httpError(statusCode: http.statusCode)
        }
        return data
    }

    private func parseDayPayload(
        data: Data,
        locationId: Int,
        year: Int,
        month: Int,
        day: Int,
        fallbackLocationName: String
    ) throws -> DaySchedule {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw VaktijaAPIError.invalidPayload("Odgovor za dan nije JSON objekat.")
        }
        guard let vakat = root["vakat"] as? [String], vakat.count == 6 else {
            throw VaktijaAPIError.invalidPayload("Polje 'vakat' nema 6 elemenata.")
        }

        let locationName = (root["lokacija"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            ?? fallbackLocationName
        let (hijri, gregorian) = extractDates(from: root["datum"])

        let coords = QiblaCalculator.vaktijaCoordinates(forLocationId: locationId)
        let hijriComps = HijriCalendarHelper.parseBosnianHijriString(hijri)
            ?? HijriCalendarHelper.hijriDate(
                year: year,
                month: month,
                day: day,
                timeZoneIdentifier: "Europe/Sarajevo"
            )
        return DaySchedule(
            year: year,
            month: month,
            day: day,
            locationKey: "vaktija-\(locationId)",
            locationName: locationName,
            hijriDate: hijri,
            hijriComponents: hijriComps,
            gregorianDate: gregorian,
            timeZoneIdentifier: "Europe/Sarajevo",
            methodName: "Takvim IZ BiH",
            latitude: coords.latitude,
            longitude: coords.longitude,
            times: vakat
        )
    }

    private func extractDates(from rawDatum: Any?) -> (hijri: String?, gregorian: String?) {
        guard let array = rawDatum as? [String] else { return (nil, nil) }
        let hijri = array.indices.contains(0) ? nonEmpty(array[0]) : nil
        let gregorian = array.indices.contains(1) ? nonEmpty(array[1]) : nil
        return (hijri, gregorian)
    }

    private func nonEmpty(_ value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    static func numberOfDays(inMonth month: Int, year: Int) -> Int {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone.current
        var comps = DateComponents()
        comps.year = year
        comps.month = month
        comps.day = 1
        guard let date = cal.date(from: comps),
              let range = cal.range(of: .day, in: .month, for: date) else {
            return 30
        }
        return range.count
    }
}
