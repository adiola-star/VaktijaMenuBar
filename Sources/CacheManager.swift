import Foundation

/// Upravlja lokalnim keširanjem mjesečnih rasporeda (za offline rad — i za Vaktija.ba i za AlAdhan),
/// korisničkim postavkama i evidencijom već poslanih notifikacija.
final class CacheManager {
    private let fileManager = FileManager.default
    private let defaults = UserDefaults.standard
    private let alarmLock = NSLock()
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    private enum DefaultsKey {
        static let legacySelectedLocationId = "vaktija.selectedLocationId"
        static let selectedLocationData = "vaktija.selectedLocationData"
        static let autoLocationEnabled = "vaktija.autoLocationEnabled"
        static let alAdhanMethod = "vaktija.alAdhanMethod"
        static let languagePreference = "vaktija.languagePreference"
        static let recentWorldLocations = "vaktija.recentWorldLocations"
        static let notificationsEnabled = "vaktija.notificationsEnabled"
        static let prePrayerReminder = "vaktija.prePrayerReminder"
        static let notificationSound = "vaktija.notificationSound"
        static let menuBarDisplayMode = "vaktija.menuBarDisplayMode"
        static let firedAlarmRecords = "vaktija.firedAlarmRecords"
    }

    private let appSupportDirectory: URL
    private let cacheDirectory: URL

    init() {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        self.encoder = enc

        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        self.decoder = dec

        let base = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        self.appSupportDirectory = base.appendingPathComponent("VaktijaMenuBar", isDirectory: true)
        self.cacheDirectory = appSupportDirectory.appendingPathComponent("cache", isDirectory: true)

        try? fileManager.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)

        // Za potpuno novu instalaciju (npr. korisnik koji dobije .zip) uključi Automatsku lokaciju;
        // za postojeće instalacije sa već odabranim gradom zadrži ručni izbor dok korisnik ne uključi automatsku.
        let defaultAutoLocation = (defaults.data(forKey: DefaultsKey.selectedLocationData) == nil)
        defaults.register(defaults: [
            DefaultsKey.legacySelectedLocationId: City.defaultLocationId,
            DefaultsKey.autoLocationEnabled: defaultAutoLocation,
            DefaultsKey.alAdhanMethod: AlAdhanMethod.auto.rawValue,
            DefaultsKey.languagePreference: LanguagePreference.auto.rawValue,
            DefaultsKey.notificationsEnabled: true,
            DefaultsKey.prePrayerReminder: PrePrayerReminderOption.off.rawValue,
            DefaultsKey.notificationSound: NotificationSoundOption.system.rawValue,
            DefaultsKey.menuBarDisplayMode: MenuBarDisplayMode.iconAndCountdown.rawValue
        ])
    }

    // MARK: - Postavke

    var selectedLocation: LocationSelection {
        get {
            if let data = defaults.data(forKey: DefaultsKey.selectedLocationData),
               let decoded = try? decoder.decode(LocationSelection.self, from: data) {
                return decoded
            }
            // Migracija sa stare verzije (samo Vaktija.ba ID)
            let legacyId = defaults.integer(forKey: DefaultsKey.legacySelectedLocationId)
            let city = City.defaultCities.first(where: { $0.id == legacyId })
                ?? City(id: City.defaultLocationId, name: "Sarajevo")
            return .vaktija(cityId: city.id, cityName: city.name)
        }
        set {
            if let data = try? encoder.encode(newValue) {
                defaults.set(data, forKey: DefaultsKey.selectedLocationData)
            }
            if case .vaktija(let cityId, _) = newValue {
                defaults.set(cityId, forKey: DefaultsKey.legacySelectedLocationId)
            }
        }
    }

    var autoLocationEnabled: Bool {
        get { defaults.bool(forKey: DefaultsKey.autoLocationEnabled) }
        set { defaults.set(newValue, forKey: DefaultsKey.autoLocationEnabled) }
    }

    var alAdhanMethod: AlAdhanMethod {
        get {
            let raw = defaults.integer(forKey: DefaultsKey.alAdhanMethod)
            return AlAdhanMethod(rawValue: raw) ?? .auto
        }
        set {
            defaults.set(newValue.rawValue, forKey: DefaultsKey.alAdhanMethod)
        }
    }

    var languagePreference: LanguagePreference {
        get {
            let raw = defaults.string(forKey: DefaultsKey.languagePreference) ?? LanguagePreference.auto.rawValue
            return LanguagePreference(rawValue: raw) ?? .auto
        }
        set {
            defaults.set(newValue.rawValue, forKey: DefaultsKey.languagePreference)
        }
    }

    var recentWorldLocations: [WorldLocation] {
        get {
            guard let data = defaults.data(forKey: DefaultsKey.recentWorldLocations),
                  let decoded = try? decoder.decode([WorldLocation].self, from: data) else {
                return []
            }
            return decoded
        }
        set {
            let trimmed = Array(newValue.prefix(8))
            if let data = try? encoder.encode(trimmed) {
                defaults.set(data, forKey: DefaultsKey.recentWorldLocations)
            }
        }
    }

    func recordRecentWorldLocation(city: String, country: String) {
        let entry = WorldLocation(city: city, country: country)
        var list = recentWorldLocations.filter {
            !($0.city.caseInsensitiveCompare(city) == .orderedSame
              && $0.country.caseInsensitiveCompare(country) == .orderedSame)
        }
        list.insert(entry, at: 0)
        recentWorldLocations = list
    }

    /// Vraća nedavne ručno unesene svjetske gradove koji nisu već na listi popularnih preseta (sprječava dupliranje u meniju).
    func nonPresetRecentWorldLocations() -> [WorldLocation] {
        let allPresets = WorldCityPreset.regions.flatMap(\.presets)
        return recentWorldLocations.filter { entry in
            !allPresets.contains {
                $0.apiCity.caseInsensitiveCompare(entry.city) == .orderedSame
                    && $0.apiCountry.caseInsensitiveCompare(entry.country) == .orderedSame
            }
        }
    }

    var notificationsEnabled: Bool {
        get { defaults.bool(forKey: DefaultsKey.notificationsEnabled) }
        set { defaults.set(newValue, forKey: DefaultsKey.notificationsEnabled) }
    }

    var prePrayerReminder: PrePrayerReminderOption {
        get {
            let raw = defaults.integer(forKey: DefaultsKey.prePrayerReminder)
            return PrePrayerReminderOption(rawValue: raw) ?? .off
        }
        set {
            defaults.set(newValue.rawValue, forKey: DefaultsKey.prePrayerReminder)
        }
    }

    var notificationSound: NotificationSoundOption {
        get {
            let raw = defaults.string(forKey: DefaultsKey.notificationSound) ?? NotificationSoundOption.system.rawValue
            return NotificationSoundOption(rawValue: raw) ?? .system
        }
        set {
            defaults.set(newValue.rawValue, forKey: DefaultsKey.notificationSound)
        }
    }

    var menuBarDisplayMode: MenuBarDisplayMode {
        get {
            let raw = defaults.string(forKey: DefaultsKey.menuBarDisplayMode) ?? MenuBarDisplayMode.iconAndCountdown.rawValue
            return MenuBarDisplayMode(rawValue: raw) ?? .iconAndCountdown
        }
        set {
            defaults.set(newValue.rawValue, forKey: DefaultsKey.menuBarDisplayMode)
        }
    }

    // MARK: - Mjesečni keš (unificiran za Vaktija.ba i AlAdhan)

    private func monthFileURL(locationKey: String, year: Int, month: Int) -> URL {
        let fileName = String(format: "%@_%04d_%02d.json", locationKey, year, month)
        return cacheDirectory.appendingPathComponent(fileName)
    }

    func loadMonth(locationKey: String, year: Int, month: Int) -> MonthCache? {
        let url = monthFileURL(locationKey: locationKey, year: year, month: month)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? decoder.decode(MonthCache.self, from: data)
    }

    func saveMonth(_ cache: MonthCache) {
        let url = monthFileURL(locationKey: cache.locationKey, year: cache.year, month: cache.month)
        guard let data = try? encoder.encode(cache) else { return }
        try? data.write(to: url, options: [.atomic])
    }

    /// Upisuje pojedinačni dan u postojeći (ili novi) mjesečni keš.
    func upsertDay(_ daySchedule: DaySchedule) {
        var existing = loadMonth(
            locationKey: daySchedule.locationKey,
            year: daySchedule.year,
            month: daySchedule.month
        ) ?? MonthCache(
            locationKey: daySchedule.locationKey,
            locationName: daySchedule.locationName,
            year: daySchedule.year,
            month: daySchedule.month,
            timeZoneIdentifier: daySchedule.timeZoneIdentifier,
            methodName: daySchedule.methodName,
            latitude: daySchedule.latitude,
            longitude: daySchedule.longitude,
            fetchedAt: Date(),
            days: [:]
        )
        existing.setSchedule(daySchedule)
        saveMonth(existing)
    }

    func daySchedule(for date: Date, locationKey: String, calendar: Calendar = .current) -> DaySchedule? {
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        guard let year = comps.year, let month = comps.month, let day = comps.day else {
            return nil
        }
        return loadMonth(locationKey: locationKey, year: year, month: month)?.schedule(forDay: day)
    }

    /// Provjerava da li je u kešu spremljen kompletan mjesec (svi dani).
    func hasCompleteMonth(locationKey: String, year: Int, month: Int) -> Bool {
        guard let cache = loadMonth(locationKey: locationKey, year: year, month: month) else {
            return false
        }
        let expectedDays = VaktijaAPIService.numberOfDays(inMonth: month, year: year)
        return cache.days.count >= expectedDays
    }

    /// Briše mjesečne fajlove starije od 2 mjeseca radi čistoće diska.
    func pruneOldMonthCaches(referenceDate: Date = Date(), calendar: Calendar = .current) {
        guard let cutoff = calendar.date(byAdding: .month, value: -2, to: referenceDate),
              let files = try? fileManager.contentsOfDirectory(at: cacheDirectory, includingPropertiesForKeys: nil) else {
            return
        }

        let cutoffComps = calendar.dateComponents([.year, .month], from: cutoff)
        guard let cutoffYear = cutoffComps.year, let cutoffMonth = cutoffComps.month else { return }
        let cutoffKey = cutoffYear * 100 + cutoffMonth

        for fileURL in files where fileURL.pathExtension == "json" {
            let name = fileURL.deletingPathExtension().lastPathComponent
            let parts = name.split(separator: "_")
            // Format: <locationKey>_<YYYY>_<MM>
            guard parts.count >= 3,
                  let year = Int(parts[parts.count - 2]),
                  let month = Int(parts[parts.count - 1]) else {
                continue
            }
            if year * 100 + month < cutoffKey {
                try? fileManager.removeItem(at: fileURL)
            }
        }
    }

    // MARK: - Lista lokacija (Vaktija.ba)

    private var locationsFileURL: URL {
        appSupportDirectory.appendingPathComponent("locations.json")
    }

    func loadLocations() -> [City] {
        if let data = try? Data(contentsOf: locationsFileURL),
           let decoded = try? decoder.decode([City].self, from: data),
           !decoded.isEmpty {
            return decoded
        }
        return City.defaultCities
    }

    func saveLocations(_ cities: [City]) {
        guard !cities.isEmpty, let data = try? encoder.encode(cities) else { return }
        try? data.write(to: locationsFileURL, options: [.atomic])
    }

    // MARK: - Evidencija poslanih alarma (sprječavanje dupliranja)

    private func loadFiredAlarmRecords() -> [String: TimeInterval] {
        defaults.dictionary(forKey: DefaultsKey.firedAlarmRecords) as? [String: TimeInterval] ?? [:]
    }

    func hasAlarmFired(id: String) -> Bool {
        alarmLock.lock()
        defer { alarmLock.unlock() }
        return loadFiredAlarmRecords()[id] != nil
    }

    func markAlarmFired(id: String, at date: Date = Date()) {
        alarmLock.lock()
        defer { alarmLock.unlock() }

        var records = loadFiredAlarmRecords()
        records[id] = date.timeIntervalSince1970

        // Zadrži samo zapise iz zadnjih 7 dana
        let sevenDaysAgo = date.addingTimeInterval(-7 * 24 * 3600).timeIntervalSince1970
        records = records.filter { $0.value >= sevenDaysAgo }

        defaults.set(records, forKey: DefaultsKey.firedAlarmRecords)
    }

    /// Čisti stare zapise poslanih alarma prilikom promjene lokacije ili metode proračuna.
    func clearFiredAlarmsForLocationChange() {
        alarmLock.lock()
        defer { alarmLock.unlock() }
        defaults.removeObject(forKey: DefaultsKey.firedAlarmRecords)
    }
}
