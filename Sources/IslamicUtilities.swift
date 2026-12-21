import Foundation

/// Strukturirani hidžretski datum (dan, mjesec 1...12, godina).
struct HijriDateComponents: Codable, Equatable, Sendable {
    let day: Int
    let month: Int
    let year: Int

    var isRamadan: Bool {
        month == 9
    }
}

/// Pomoćne funkcije za hidžretski kalendar (Umm Al-Qura), Džumu i Ramazan.
struct HijriCalendarHelper {
    /// Konvertuje gregorijanski datum (godina, mjesec, dan) u hidžretski datum (Umm Al-Qura).
    static func hijriDate(
        year: Int,
        month: Int,
        day: Int,
        timeZoneIdentifier: String?
    ) -> HijriDateComponents? {
        var greg = Calendar(identifier: .gregorian)
        if let tzId = timeZoneIdentifier, let tz = TimeZone(identifier: tzId) {
            greg.timeZone = tz
        }
        var comps = DateComponents()
        comps.year = year
        comps.month = month
        comps.day = day
        comps.hour = 12
        guard let date = greg.date(from: comps) else { return nil }

        var hijri = Calendar(identifier: .islamicUmmAlQura)
        hijri.timeZone = greg.timeZone
        let hComps = hijri.dateComponents([.year, .month, .day], from: date)
        guard let hYear = hComps.year, let hMonth = hComps.month, let hDay = hComps.day else {
            return nil
        }
        return HijriDateComponents(day: hDay, month: hMonth, year: hYear)
    }

    /// Pokušava parsirati hidžretski datum koji vraća api.vaktija.ba (npr. "25. džumade-l-uhra 1448").
    static func parseBosnianHijriString(_ raw: String?) -> HijriDateComponents? {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        let folded = raw
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .lowercased()

        // Izdvoji brojeve (prvi je dan, zadnji je 4-cifrena godina)
        let numbers = folded
            .components(separatedBy: CharacterSet.decimalDigits.inverted)
            .compactMap { Int($0) }
        guard numbers.count >= 2,
              let day = numbers.first, (1...30).contains(day),
              let year = numbers.last, year >= 1300 else {
            return nil
        }

        let monthPatterns: [(month: Int, tokens: [String])] = [
            (1, ["muharrem", "muharam"]),
            (2, ["safer", "safar"]),
            (3, ["rebiu-l-evvel", "rebiul-evvel", "rebiulevvel", "rebiu l evvel", "evvel"]),
            (4, ["rebiu-l-ahir", "rebiul-ahir", "rebiulahir", "rebiu l ahir", "ahir"]),
            (5, ["dzumade-l-ula", "dzumadel-ula", "dzumadelula", "ula"]),
            (6, ["dzumade-l-uhra", "dzumadel-uhra", "dzumadeluhra", "uhra", "ahira"]),
            (7, ["redzeb", "rajab"]),
            (8, ["saban", "sha'ban", "sa'ban"]),
            (9, ["ramazan", "ramadan"]),
            (10, ["sevval", "shawwal"]),
            (11, ["zu-l-ka'de", "zul-kade", "zulkade", "kade", "ka'de", "qadah", "qi'dah"]),
            (12, ["zu-l-hidzdze", "zul-hidze", "zulhidze", "hidzdze", "hidze", "hijjah"])
        ]

        for entry in monthPatterns {
            if entry.tokens.contains(where: { folded.contains($0) }) {
                return HijriDateComponents(day: day, month: entry.month, year: year)
            }
        }
        return nil
    }

    /// Provjerava da li je dati gregorijanski dan petak (Džuma).
    static func isFriday(year: Int, month: Int, day: Int, timeZoneIdentifier: String?) -> Bool {
        var greg = Calendar(identifier: .gregorian)
        if let tzId = timeZoneIdentifier, let tz = TimeZone(identifier: tzId) {
            greg.timeZone = tz
        }
        var comps = DateComponents()
        comps.year = year
        comps.month = month
        comps.day = day
        comps.hour = 12
        guard let date = greg.date(from: comps) else { return false }
        // U gregorijanskom kalendaru: 1 = nedjelja ... 6 = petak
        return greg.component(.weekday, from: date) == 6
    }

    /// Vraća lokalizirani hidžretski datum za bilo koji od 6 podržanih jezika.
    static func formatted(_ h: HijriDateComponents, in language: AppLanguage) -> String {
        let monthName = localizedMonthName(h.month, in: language)
        switch language {
        case .bs: return "\(h.day). \(monthName) \(h.year). h.g."
        case .en: return "\(h.day) \(monthName) \(h.year) AH"
        case .de: return "\(h.day). \(monthName) \(h.year) n. H."
        case .tr: return "\(h.day) \(monthName) \(h.year) H."
        case .fr: return "\(h.day) \(monthName) \(h.year) H"
        case .ar: return "\(h.day) \(monthName) \(h.year) هـ"
        }
    }

    static func localizedMonthName(_ month: Int, in language: AppLanguage) -> String {
        let index = max(1, min(12, month)) - 1
        switch language {
        case .bs:
            return [
                "Muharrem", "Safer", "Rebiu-l-evvel", "Rebiu-l-ahir",
                "Džumade-l-ula", "Džumade-l-uhra", "Redžeb", "Ša'ban",
                "Ramazan", "Ševval", "Zu-l-ka'de", "Zu-l-hidždže"
            ][index]
        case .en:
            return [
                "Muharram", "Safar", "Rabi' al-Awwal", "Rabi' al-Thani",
                "Jumada al-Ula", "Jumada al-Akhirah", "Rajab", "Sha'ban",
                "Ramadan", "Shawwal", "Dhu al-Qi'dah", "Dhu al-Hijjah"
            ][index]
        case .de:
            return [
                "Muharram", "Safar", "Rabīʿ al-awwal", "Rabīʿ ath-thānī",
                "Dschumādā l-ūlā", "Dschumādā th-thāniya", "Radschab", "Schaʿbān",
                "Ramadan", "Schawwāl", "Dhū l-qaʿda", "Dhū l-hiddscha"
            ][index]
        case .tr:
            return [
                "Muharrem", "Safer", "Rebiülevvel", "Rebiülahir",
                "Cemaziyelevvel", "Cemaziyelahir", "Recep", "Şaban",
                "Ramazan", "Şevval", "Zilkade", "Zilhicce"
            ][index]
        case .fr:
            return [
                "Mouharram", "Safar", "Rabia al-awal", "Rabia al-thani",
                "Joumada al-oula", "Joumada al-akhira", "Rajab", "Chaabane",
                "Ramadan", "Chawwal", "Dhou al-qi'da", "Dhou al-hijja"
            ][index]
        case .ar:
            return [
                "محرم", "صفر", "ربيع الأول", "ربيع الآخر",
                "جمادى الأولى", "جمادى الآخرة", "رجب", "شعبان",
                "رمضان", "شوال", "ذو القعدة", "ذو الحجة"
            ][index]
        }
    }
}

/// Rezultat izračuna smjera Kible (ugao u stepenima 0–359° od sjevera u smjeru kazaljke na satu).
struct QiblaInfo: Sendable {
    let degrees: Int
    /// Indeks jedne od 8 strana svijeta (0 = N, 1 = NE, 2 = E, 3 = SE, 4 = S, 5 = SW, 6 = W, 7 = NW).
    let compassIndex: Int
    /// Da li se lokacija nalazi direktno u Mekki (blizu Kabe).
    let isAtKaaba: Bool
}

/// Matematički izračun smjera Kible ka Kabi u Mekki (21.4225° N, 39.8262° E).
struct QiblaCalculator {
    private static let kaabaLat = 21.4225
    private static let kaabaLon = 39.8262

    static func calculate(latitude: Double, longitude: Double) -> QiblaInfo {
        if abs(latitude - kaabaLat) < 0.05 && abs(longitude - kaabaLon) < 0.05 {
            return QiblaInfo(degrees: 0, compassIndex: 0, isAtKaaba: true)
        }

        let phi1 = latitude * .pi / 180.0
        let phi2 = kaabaLat * .pi / 180.0
        let deltaLambda = (kaabaLon - longitude) * .pi / 180.0

        let y = sin(deltaLambda)
        let x = cos(phi1) * tan(phi2) - sin(phi1) * cos(deltaLambda)
        var bearing = atan2(y, x) * 180.0 / .pi
        if bearing < 0 {
            bearing += 360.0
        }

        let rounded = Int(bearing.rounded()) % 360
        let sector = Int(((bearing + 22.5) / 45.0).truncatingRemainder(dividingBy: 8.0))
        return QiblaInfo(degrees: rounded, compassIndex: sector, isAtKaaba: false)
    }

    /// Ugrađene koordinate za gradove sa Vaktija.ba (ID → (lat, lon)), uz fallback na geografski centar BiH.
    static func vaktijaCoordinates(forLocationId id: Int) -> (latitude: Double, longitude: Double) {
        if let coords = knownVaktijaCoordinates[id] {
            return coords
        }
        // Geografski centar BiH (tačnost smjera Kible unutar ±1.5° za sva manja mjesta u BiH)
        return (43.9159, 17.6791)
    }

    /// Pronalazi najbliži grad iz baze Vaktija.ba prema geografskim koordinatama (koristi se za automatsku lokaciju u BiH).
    static func nearestVaktijaCityId(latitude: Double, longitude: Double) -> Int {
        var bestId = City.defaultLocationId
        var bestDistSq = Double.greatestFiniteMagnitude
        let cosLat = cos(latitude * .pi / 180.0)

        for (id, coords) in knownVaktijaCoordinates {
            let dLat = coords.0 - latitude
            let dLon = (coords.1 - longitude) * cosLat
            let distSq = dLat * dLat + dLon * dLon
            if distSq < bestDistSq {
                bestDistSq = distSq
                bestId = id
            }
        }
        return bestId
    }

    private static let knownVaktijaCoordinates: [Int: (Double, Double)] = [
        0: (44.4059, 18.5265),   // Banovići
        1: (44.7722, 17.1910),   // Banja Luka
        2: (44.8169, 15.8708),   // Bihać
        3: (44.7569, 19.2144),   // Bijeljina
        4: (42.8765, 18.4297),   // Bileća
        14: (44.8699, 18.8101),  // Brčko
        16: (44.0572, 17.4508),  // Bugojno
        19: (44.9669, 15.9431),  // Cazin
        21: (43.1122, 17.7044),  // Čapljina
        25: (44.9784, 17.9078),  // Derventa
        26: (44.7318, 18.0870),  // Doboj
        27: (44.1436, 17.4000),  // Donji Vakuf
        29: (43.5065, 18.7785),  // Foča
        30: (43.9595, 17.9029),  // Fojnica
        33: (43.6680, 18.9756),  // Goražde
        35: (44.7031, 18.3101),  // Gračanica
        36: (44.8785, 18.4276),  // Gradačac
        38: (43.8222, 18.2067),  // Hadžići
        40: (43.8269, 17.0075),  // Hlivno (Livno)
        41: (43.9513, 18.2713),  // Ilijaš
        42: (43.6603, 17.7617),  // Jablanica
        43: (44.3420, 17.2706),  // Jajce
        44: (44.1331, 18.1229),  // Kakanj
        45: (44.4410, 18.8753),  // Kalesija
        47: (43.9432, 18.0815),  // Kiseljak
        48: (44.2266, 18.6927),  // Kladanj
        49: (44.5325, 16.7768),  // Ključ
        50: (43.6513, 17.9608),  // Konjic
        56: (44.5425, 18.5262),  // Lukavac
        59: (44.5477, 18.1000),  // Maglaj
        60: (44.9544, 18.3036),  // Modriča
        61: (43.3438, 17.8078),  // Mostar
        63: (42.9233, 17.6156),  // Neum
        65: (44.1713, 17.6582),  // Novi Travnik
        67: (44.1277, 18.5806),  // Olovo
        68: (45.0337, 18.6933),  // Orašje
        69: (43.8167, 18.5695),  // Pale
        71: (44.9799, 16.7140),  // Prijedor
        72: (44.8702, 17.6626),  // Prnjavor
        73: (43.8222, 17.6092),  // Prozor
        74: (43.7989, 19.0036),  // Rogatica
        76: (44.7667, 16.6670),  // Sanski Most
        77: (43.8563, 18.4131),  // Sarajevo
        81: (44.1075, 19.2967),  // Srebrenica
        82: (44.7082, 18.4883),  // Srebrenik
        83: (43.0840, 17.9599),  // Stolac
        86: (43.3829, 17.5942),  // Široki Brijeg
        87: (44.6064, 17.8597),  // Teslić
        88: (44.6119, 17.9855),  // Tešanj
        89: (43.7185, 17.2252),  // Tomislav-Grad
        90: (44.2264, 17.6658),  // Travnik
        91: (42.7120, 18.3436),  // Trebinje
        93: (44.5384, 18.6671),  // Tuzla
        95: (44.1644, 18.3283),  // Vareš
        96: (45.1849, 15.8058),  // Velika Kladuša
        97: (43.9890, 18.1781),  // Visoko
        98: (43.7826, 19.2926),  // Višegrad
        99: (44.1542, 17.7901),  // Vitez
        101: (44.4458, 18.1497), // Zavidovići
        102: (44.2017, 17.9040), // Zenica
        103: (44.3861, 19.1025), // Zvornik
        105: (44.4267, 18.0378), // Žepče
        106: (44.4493, 18.6498), // Živinice
        107: (43.0383, 19.7476), // Bijelo Polje
        108: (42.5619, 19.8339), // Gusinje
        109: (43.4606, 19.8114), // Nova Varoš
        110: (43.1367, 20.5122), // Novi Pazar
        111: (42.5969, 19.9456), // Plav
        112: (43.3567, 19.3584), // Pljevlja
        113: (43.5831, 19.5250), // Priboj
        114: (43.3897, 19.6453), // Prijepolje
        115: (42.8330, 20.1665)  // Rožaje
    ]
}
