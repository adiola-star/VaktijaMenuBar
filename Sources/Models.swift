import Foundation

/// Šest dnevnih vremena (Zora/Sabah, Izlazak sunca, Podne, Ikindija, Akšam, Jacija).
enum VakatType: Int, CaseIterable, Codable, Sendable {
    case zora = 0
    case izlazakSunca = 1
    case podne = 2
    case ikindija = 3
    case aksam = 4
    case jacija = 5

    /// Puni naziv za padajući meni i notifikacije (Bosanski + Arapski + Transkripcija).
    var displayName: String {
        switch self {
        case .zora:
            return "Sabah (zora) — الفَجْر / الصُّبْح (Al-Fajr / Aṣ-Ṣubḥ)"
        case .izlazakSunca:
            return "Izlazak sunca — الشُّرُوق (Ash-Shurūq)"
        case .podne:
            return "Podne — الظُّهْر (Aẓ-Ẓuhr)"
        case .ikindija:
            return "Ikindija — العَصْر (Al-ʿAṣr)"
        case .aksam:
            return "Akšam — المَغْرِب (Al-Maghrib)"
        case .jacija:
            return "Jacija — العِشَاء (Al-ʿIshāʾ)"
        }
    }

    /// Kratki kompaktni bosanski naziv za gornju sistemsku traku (Menu Bar).
    var shortName: String {
        switch self {
        case .zora: return "Sabah"
        case .izlazakSunca: return "Izlazak"
        case .podne: return "Podne"
        case .ikindija: return "Ikindija"
        case .aksam: return "Akšam"
        case .jacija: return "Jacija"
        }
    }

    /// Kompaktni naziv sa transkripcijom za naslov notifikacije.
    var notificationName: String {
        switch self {
        case .zora: return "Sabah (Al-Fajr)"
        case .izlazakSunca: return "Izlazak sunca (Ash-Shurūq)"
        case .podne: return "Podne (Aẓ-Ẓuhr)"
        case .ikindija: return "Ikindija (Al-ʿAṣr)"
        case .aksam: return "Akšam (Al-Maghrib)"
        case .jacija: return "Jacija (Al-ʿIshāʾ)"
        }
    }

    /// Stabilni ključ za deduplikaciju notifikacija.
    var identifierKey: String {
        switch self {
        case .zora: return "sabah"
        case .izlazakSunca: return "izlazak"
        case .podne: return "podne"
        case .ikindija: return "ikindija"
        case .aksam: return "aksam"
        case .jacija: return "jacija"
        }
    }
}

/// Režim prikaza u gornjoj sistemskoj traci (Menu Bar) — prilagođen i MacBook Airu sa notchom.
enum MenuBarDisplayMode: String, CaseIterable, Codable, Sendable {
    /// Ikonica + kratko odbrojavanje (npr. "1h 24m") — podrazumijevano, staje pored notcha.
    case iconAndCountdown
    /// Samo nativna jednobojna ikonica — najkompaktnije, nikada se ne sakriva iza notcha.
    case iconOnly
    /// Ikonica + puni naziv vakta i odbrojavanje (npr. "Podne za 1h 24m") — za eksterne monitore.
    case iconAndFullText
}

/// Opcije za podsjetnik prije nastupa namaza (i izlaska sunca / kraja sabaha).
enum PrePrayerReminderOption: Int, CaseIterable, Codable, Sendable {
    case off = 0
    case min5 = 5
    case min10 = 10
    case min15 = 15
    case min30 = 30

    var minutes: Int? {
        self == .off ? nil : rawValue
    }
}

/// Opcije zvuka za sistemske obavijesti.
enum NotificationSoundOption: String, CaseIterable, Codable, Sendable {
    case system
    case gentle
    case chime
    case silent
}

/// Metode proračuna namaskih vremena za AlAdhan API (lokacije izvan Vaktija.ba).
enum AlAdhanMethod: Int, CaseIterable, Codable, Sendable {
    case auto = -1
    case mwl = 3
    case diyanet = 13
    case isna = 2
    case makkah = 4
    case egypt = 5
    case karachi = 1
    case uoif = 12

    /// Numerička vrijednost za `method` parametar AlAdhan API-ja (`nil` = automatski po državi).
    var apiQueryValue: Int? {
        self == .auto ? nil : rawValue
    }

    var displayName: String {
        switch self {
        case .auto: return "Automatski (preporuka za državu)"
        case .mwl: return "Muslim World League (MWL)"
        case .diyanet: return "Diyanet (Turska / Balkan)"
        case .isna: return "ISNA (Sjeverna Amerika)"
        case .makkah: return "Umm Al-Qura (Meka / S. Arabija)"
        case .egypt: return "Egipatska generalna uprava"
        case .karachi: return "Univerzitet u Karačiju (Južna Azija)"
        case .uoif: return "UOIF (Francuska)"
        }
    }

    var shortLabel: String {
        switch self {
        case .auto: return "Auto"
        case .mwl: return "MWL"
        case .diyanet: return "Diyanet"
        case .isna: return "ISNA"
        case .makkah: return "Umm Al-Qura"
        case .egypt: return "Egipat"
        case .karachi: return "Karachi"
        case .uoif: return "UOIF"
        }
    }
}

/// Odabrana lokacija — ili zvanična Vaktija.ba lokacija (BiH i regija), ili bilo koji grad/država na svijetu (AlAdhan).
enum LocationSelection: Codable, Equatable, Hashable, Sendable {
    case vaktija(cityId: Int, cityName: String)
    case world(city: String, country: String)

    static let `default`: LocationSelection = .vaktija(cityId: City.defaultLocationId, cityName: "Sarajevo")

    var displayName: String {
        switch self {
        case .vaktija(_, let cityName):
            return cityName
        case .world(let city, let country):
            return "\(city), \(country)"
        }
    }

    var shortDisplayName: String {
        switch self {
        case .vaktija(_, let cityName):
            return cityName
        case .world(let city, _):
            return city
        }
    }

    var isVaktija: Bool {
        if case .vaktija = self { return true }
        return false
    }

    /// Stabilan ključ bez specijalnih znakova za nazive keš fajlova i ID-jeve alarma.
    func cacheKey(alAdhanMethod: AlAdhanMethod) -> String {
        switch self {
        case .vaktija(let cityId, _):
            return "vaktija-\(cityId)"
        case .world(let city, let country):
            let citySlug = Self.slug(city)
            let countrySlug = Self.slug(country)
            return "world-\(citySlug)-\(countrySlug)-m\(alAdhanMethod.rawValue)"
        }
    }

    private static func slug(_ text: String) -> String {
        let folded = text
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .lowercased()
        let allowed = CharacterSet.alphanumerics
        var output = ""
        var previousWasDash = false
        for scalar in folded.unicodeScalars {
            if allowed.contains(scalar) {
                output.unicodeScalars.append(scalar)
                previousWasDash = false
            } else if !previousWasDash && !output.isEmpty {
                output.append("-")
                previousWasDash = true
            }
        }
        while output.hasSuffix("-") {
            output.removeLast()
        }
        return output.isEmpty ? "loc" : output
    }
}

/// Sačuvani svjetski grad/država (za historiju i brzi odabir).
struct WorldLocation: Codable, Hashable, Sendable {
    let city: String
    let country: String

    var displayName: String {
        "\(city), \(country)"
    }
}

/// Unaprijed pripremljeni popularni svjetski gradovi sa tačnim API parametrima.
struct WorldCityPreset: Sendable {
    let displayTitle: String
    let apiCity: String
    let apiCountry: String

    static let regions: [(key: String, presets: [WorldCityPreset])] = [
        ("europe", [
            WorldCityPreset(displayTitle: "Vienna, Austria (Beč)", apiCity: "Vienna", apiCountry: "Austria"),
            WorldCityPreset(displayTitle: "Graz, Austria", apiCity: "Graz", apiCountry: "Austria"),
            WorldCityPreset(displayTitle: "Berlin, Germany", apiCity: "Berlin", apiCountry: "Germany"),
            WorldCityPreset(displayTitle: "Munich, Germany (Minhen)", apiCity: "Munich", apiCountry: "Germany"),
            WorldCityPreset(displayTitle: "Frankfurt, Germany", apiCity: "Frankfurt", apiCountry: "Germany"),
            WorldCityPreset(displayTitle: "Stuttgart, Germany", apiCity: "Stuttgart", apiCountry: "Germany"),
            WorldCityPreset(displayTitle: "Zurich, Switzerland (Cirih)", apiCity: "Zurich", apiCountry: "Switzerland"),
            WorldCityPreset(displayTitle: "Geneva, Switzerland (Ženeva)", apiCity: "Geneva", apiCountry: "Switzerland"),
            WorldCityPreset(displayTitle: "London, United Kingdom", apiCity: "London", apiCountry: "United Kingdom"),
            WorldCityPreset(displayTitle: "Paris, France", apiCity: "Paris", apiCountry: "France"),
            WorldCityPreset(displayTitle: "Amsterdam, Netherlands", apiCity: "Amsterdam", apiCountry: "Netherlands"),
            WorldCityPreset(displayTitle: "Brussels, Belgium", apiCity: "Brussels", apiCountry: "Belgium"),
            WorldCityPreset(displayTitle: "Stockholm, Sweden", apiCity: "Stockholm", apiCountry: "Sweden"),
            WorldCityPreset(displayTitle: "Oslo, Norway", apiCity: "Oslo", apiCountry: "Norway"),
            WorldCityPreset(displayTitle: "Copenhagen, Denmark", apiCity: "Copenhagen", apiCountry: "Denmark"),
            WorldCityPreset(displayTitle: "Rome, Italy", apiCity: "Rome", apiCountry: "Italy"),
            WorldCityPreset(displayTitle: "Madrid, Spain", apiCity: "Madrid", apiCountry: "Spain"),
            WorldCityPreset(displayTitle: "Zagreb, Croatia", apiCity: "Zagreb", apiCountry: "Croatia"),
            WorldCityPreset(displayTitle: "Ljubljana, Slovenia", apiCity: "Ljubljana", apiCountry: "Slovenia"),
            WorldCityPreset(displayTitle: "Belgrade, Serbia (Beograd)", apiCity: "Belgrade", apiCountry: "Serbia"),
            WorldCityPreset(displayTitle: "Podgorica, Montenegro", apiCity: "Podgorica", apiCountry: "Montenegro")
        ]),
        ("turkey_me", [
            WorldCityPreset(displayTitle: "Istanbul, Turkey", apiCity: "Istanbul", apiCountry: "Turkey"),
            WorldCityPreset(displayTitle: "Ankara, Turkey", apiCity: "Ankara", apiCountry: "Turkey"),
            WorldCityPreset(displayTitle: "Bursa, Turkey", apiCity: "Bursa", apiCountry: "Turkey"),
            WorldCityPreset(displayTitle: "Mecca, Saudi Arabia (Meka)", apiCity: "Mecca", apiCountry: "Saudi Arabia"),
            WorldCityPreset(displayTitle: "Medina, Saudi Arabia", apiCity: "Medina", apiCountry: "Saudi Arabia"),
            WorldCityPreset(displayTitle: "Riyadh, Saudi Arabia", apiCity: "Riyadh", apiCountry: "Saudi Arabia"),
            WorldCityPreset(displayTitle: "Dubai, United Arab Emirates", apiCity: "Dubai", apiCountry: "United Arab Emirates"),
            WorldCityPreset(displayTitle: "Doha, Qatar", apiCity: "Doha", apiCountry: "Qatar"),
            WorldCityPreset(displayTitle: "Cairo, Egypt (Kairo)", apiCity: "Cairo", apiCountry: "Egypt"),
            WorldCityPreset(displayTitle: "Amman, Jordan", apiCity: "Amman", apiCountry: "Jordan")
        ]),
        ("north_america", [
            WorldCityPreset(displayTitle: "New York, United States", apiCity: "New York", apiCountry: "United States"),
            WorldCityPreset(displayTitle: "Chicago, United States", apiCity: "Chicago", apiCountry: "United States"),
            WorldCityPreset(displayTitle: "St. Louis, United States", apiCity: "St. Louis", apiCountry: "United States"),
            WorldCityPreset(displayTitle: "Washington, United States", apiCity: "Washington", apiCountry: "United States"),
            WorldCityPreset(displayTitle: "Detroit, United States", apiCity: "Detroit", apiCountry: "United States"),
            WorldCityPreset(displayTitle: "Toronto, Canada", apiCity: "Toronto", apiCountry: "Canada"),
            WorldCityPreset(displayTitle: "Vancouver, Canada", apiCity: "Vancouver", apiCountry: "Canada")
        ]),
        ("asia_australia", [
            WorldCityPreset(displayTitle: "Kuala Lumpur, Malaysia", apiCity: "Kuala Lumpur", apiCountry: "Malaysia"),
            WorldCityPreset(displayTitle: "Jakarta, Indonesia", apiCity: "Jakarta", apiCountry: "Indonesia"),
            WorldCityPreset(displayTitle: "Singapore, Singapore", apiCity: "Singapore", apiCountry: "Singapore"),
            WorldCityPreset(displayTitle: "Tokyo, Japan", apiCity: "Tokyo", apiCountry: "Japan"),
            WorldCityPreset(displayTitle: "Sydney, Australia", apiCity: "Sydney", apiCountry: "Australia"),
            WorldCityPreset(displayTitle: "Melbourne, Australia", apiCity: "Melbourne", apiCountry: "Australia")
        ])
    ]
}

/// Raspored svih 6 vremena za jedan kalendarski dan (bilo iz Vaktija.ba ili AlAdhan API-ja).
struct DaySchedule: Codable, Equatable, Sendable {
    let year: Int
    let month: Int
    let day: Int
    /// Jedinstveni ključ lokacije (npr. "vaktija-77" ili "world-berlin-germany-m-1").
    let locationKey: String
    let locationName: String
    let hijriDate: String?
    let hijriComponents: HijriDateComponents?
    let gregorianDate: String?
    /// IANA vremenska zona lokacije (npr. "Europe/Sarajevo", "America/New_York").
    let timeZoneIdentifier: String?
    /// Naziv izvora/metode (npr. "Takvim IZ BiH" ili "Muslim World League").
    let methodName: String?
    /// Geografske koordinate lokacije (za tačan izračun smjera Kible).
    let latitude: Double?
    let longitude: Double?
    /// Tačno 6 stringova formata "H:MM" ili "HH:MM" (mogu sadržavati i "(CET)" koji se ignoriše).
    let times: [String]

    init(
        year: Int,
        month: Int,
        day: Int,
        locationKey: String,
        locationName: String,
        hijriDate: String?,
        hijriComponents: HijriDateComponents? = nil,
        gregorianDate: String?,
        timeZoneIdentifier: String?,
        methodName: String?,
        latitude: Double? = nil,
        longitude: Double? = nil,
        times: [String]
    ) {
        self.year = year
        self.month = month
        self.day = day
        self.locationKey = locationKey
        self.locationName = locationName
        self.hijriDate = hijriDate
        self.hijriComponents = hijriComponents
        self.gregorianDate = gregorianDate
        self.timeZoneIdentifier = timeZoneIdentifier
        self.methodName = methodName
        self.latitude = latitude
        self.longitude = longitude
        self.times = times
    }

    var dateKey: String {
        String(format: "%04d-%02d-%02d", year, month, day)
    }

    /// Tačan hidžretski datum (iz API-ja ili iz Umm Al-Qura konverzije).
    var resolvedHijriComponents: HijriDateComponents? {
        if let explicit = hijriComponents {
            return explicit
        }
        if let parsed = HijriCalendarHelper.parseBosnianHijriString(hijriDate) {
            return parsed
        }
        return HijriCalendarHelper.hijriDate(
            year: year,
            month: month,
            day: day,
            timeZoneIdentifier: timeZoneIdentifier
        )
    }

    var isFriday: Bool {
        HijriCalendarHelper.isFriday(
            year: year,
            month: month,
            day: day,
            timeZoneIdentifier: timeZoneIdentifier
        )
    }

    /// Kalendar podešen na vremensku zonu same lokacije radi tačnog odbrojavanja za bilo koji grad u svijetu.
    var scheduleCalendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        if let tzId = timeZoneIdentifier, let tz = TimeZone(identifier: tzId) {
            cal.timeZone = tz
        } else {
            cal.timeZone = TimeZone.current
        }
        return cal
    }

    /// Parsira vrijeme određenog vakta u tačan `Date` koristeći vremensku zonu lokacije.
    func date(for vakat: VakatType, calendar: Calendar? = nil) -> Date? {
        guard vakat.rawValue < times.count else { return nil }
        guard let (hour, minute) = Self.parseHourMinute(times[vakat.rawValue]) else {
            return nil
        }

        let resolvedCalendar = calendar ?? scheduleCalendar
        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = day
        components.hour = hour
        components.minute = minute
        components.second = 0
        return resolvedCalendar.date(from: components)
    }

    /// Formatira vrijeme kao "HH:MM" radi urednog poravnanja u meniju.
    func formattedTime(for vakat: VakatType) -> String {
        guard vakat.rawValue < times.count else { return "--:--" }
        guard let (hour, minute) = Self.parseHourMinute(times[vakat.rawValue]) else {
            return times[vakat.rawValue]
        }
        return String(format: "%02d:%02d", hour, minute)
    }

    /// Parsira "5:30", "05:30" ili "05:30 (CET)" u `(hour, minute)`.
    static func parseHourMinute(_ raw: String) -> (Int, Int)? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let firstToken = trimmed.split(whereSeparator: { $0.isWhitespace }).first else {
            return nil
        }
        let parts = firstToken.split(separator: ":")
        guard parts.count >= 2,
              let hour = Int(parts[0]),
              let minute = Int(parts[1]),
              (0...23).contains(hour),
              (0...59).contains(minute) else {
            return nil
        }
        return (hour, minute)
    }
}

/// Lokalni mjesečni keš za jednu lokaciju i mjesec (omogućava potpuni offline rad).
struct MonthCache: Codable, Sendable {
    let locationKey: String
    let locationName: String
    let year: Int
    let month: Int
    let timeZoneIdentifier: String?
    let methodName: String?
    let latitude: Double?
    let longitude: Double?
    let fetchedAt: Date
    /// Ključ je redni broj dana u mjesecu kao string ("1"..."31") radi čitljivog JSON-a.
    var days: [String: DaySchedule]

    init(
        locationKey: String,
        locationName: String,
        year: Int,
        month: Int,
        timeZoneIdentifier: String?,
        methodName: String?,
        latitude: Double? = nil,
        longitude: Double? = nil,
        fetchedAt: Date,
        days: [String: DaySchedule]
    ) {
        self.locationKey = locationKey
        self.locationName = locationName
        self.year = year
        self.month = month
        self.timeZoneIdentifier = timeZoneIdentifier
        self.methodName = methodName
        self.latitude = latitude
        self.longitude = longitude
        self.fetchedAt = fetchedAt
        self.days = days
    }

    func schedule(forDay day: Int) -> DaySchedule? {
        days[String(day)]
    }

    mutating func setSchedule(_ schedule: DaySchedule) {
        days[String(schedule.day)] = schedule
    }
}

/// Grad / lokacija sa zvanične liste api.vaktija.ba/vaktija/v1/lokacije.
struct City: Codable, Identifiable, Hashable, Sendable {
    let id: Int
    let name: String

    static let defaultLocationId = 77 // Sarajevo

    /// Najčešće birani gradovi prikazani na vrhu podmenija radi bržeg odabira.
    static let popularCityIds: [Int] = [
        77,  // Sarajevo
        93,  // Tuzla
        102, // Zenica
        61,  // Mostar
        1,   // Banja Luka
        2,   // Bihać
        90,  // Travnik
        3,   // Bijeljina
        14,  // Brčko
        33,  // Goražde
        40,  // Livno (Hlivno)
        110  // Novi Pazar
    ]

    /// Kompletna ugrađena fallback lista svih 116 lokacija sa vaktija.ba (indeks = ID).
    static let defaultCities: [City] = [
        "Banovići", "Banja Luka", "Bihać", "Bijeljina", "Bileća",
        "Bosanski Brod", "Bosanska Dubica", "Bosanska Gradiška", "Bosansko Grahovo", "Bosanska Krupa",
        "Bosanski Novi", "Bosanski Petrovac", "Bosanski Šamac", "Bratunac", "Brčko",
        "Breza", "Bugojno", "Busovača", "Bužim", "Cazin",
        "Čajniče", "Čapljina", "Čelić", "Čelinac", "Čitluk",
        "Derventa", "Doboj", "Donji Vakuf", "Drvar", "Foča",
        "Fojnica", "Gacko", "Glamoč", "Goražde", "Gornji Vakuf",
        "Gračanica", "Gradačac", "Grude", "Hadžići", "Han-Pijesak",
        "Hlivno", "Ilijaš", "Jablanica", "Jajce", "Kakanj",
        "Kalesija", "Kalinovik", "Kiseljak", "Kladanj", "Ključ",
        "Konjic", "Kotor-Varoš", "Kreševo", "Kupres", "Laktaši",
        "Lopare", "Lukavac", "Ljubinje", "Ljubuški", "Maglaj",
        "Modriča", "Mostar", "Mrkonjić-Grad", "Neum", "Nevesinje",
        "Novi Travnik", "Odžak", "Olovo", "Orašje", "Pale",
        "Posušje", "Prijedor", "Prnjavor", "Prozor", "Rogatica",
        "Rudo", "Sanski Most", "Sarajevo", "Skender-Vakuf", "Sokolac",
        "Srbac", "Srebrenica", "Srebrenik", "Stolac", "Šekovići",
        "Šipovo", "Široki Brijeg", "Teslić", "Tešanj", "Tomislav-Grad",
        "Travnik", "Trebinje", "Trnovo", "Tuzla", "Ugljevik",
        "Vareš", "Velika Kladuša", "Visoko", "Višegrad", "Vitez",
        "Vlasenica", "Zavidovići", "Zenica", "Zvornik", "Žepa",
        "Žepče", "Živinice", "Bijelo Polje", "Gusinje", "Nova Varoš",
        "Novi Pazar", "Plav", "Pljevlja", "Priboj", "Prijepolje",
        "Rožaje"
    ].enumerated().map { City(id: $0.offset, name: $0.element) }
}
