import Foundation

/// Podržani jezici aplikacije.
enum AppLanguage: String, CaseIterable, Codable, Sendable {
    case bs
    case en
    case de
    case tr
    case fr
    case ar

    /// Naziv jezika na samom tom jeziku (za prikaz u podmeniju Jezik / Language).
    var nativeName: String {
        switch self {
        case .bs: return "Bosanski"
        case .en: return "English"
        case .de: return "Deutsch"
        case .tr: return "Türkçe"
        case .fr: return "Français"
        case .ar: return "العربية"
        }
    }

    var locale: Locale {
        switch self {
        case .bs: return Locale(identifier: "bs_BA")
        case .en: return Locale(identifier: "en_US")
        case .de: return Locale(identifier: "de_DE")
        case .tr: return Locale(identifier: "tr_TR")
        case .fr: return Locale(identifier: "fr_FR")
        case .ar: return Locale(identifier: "ar")
        }
    }
}

/// Korisnički izbor jezika: automatski po državi/gradu ili ručno zaključan jezik.
enum LanguagePreference: String, CaseIterable, Codable, Sendable {
    case auto
    case bs
    case en
    case de
    case tr
    case fr
    case ar

    var forcedLanguage: AppLanguage? {
        switch self {
        case .auto: return nil
        case .bs: return .bs
        case .en: return .en
        case .de: return .de
        case .tr: return .tr
        case .fr: return .fr
        case .ar: return .ar
        }
    }

    init(language: AppLanguage) {
        switch language {
        case .bs: self = .bs
        case .en: self = .en
        case .de: self = .de
        case .tr: self = .tr
        case .fr: self = .fr
        case .ar: self = .ar
        }
    }
}

/// Centralni sistem za lokalizaciju: automatsko prepoznavanje jezika po lokaciji
/// i svi tekstovi za Menu Bar, padajući meni, dijaloge, statuse i notifikacije.
struct LocalizationManager: Sendable {
    // MARK: - Automatsko prepoznavanje jezika po državi/gradu

    static func resolveLanguage(
        preference: LanguagePreference,
        for location: LocationSelection
    ) -> AppLanguage {
        if let forced = preference.forcedLanguage {
            return forced
        }
        return autoDetectLanguage(for: location)
    }

    static func autoDetectLanguage(for location: LocationSelection) -> AppLanguage {
        switch location {
        case .vaktija:
            return .bs
        case .world(_, let country):
            return detectLanguage(forCountry: country)
        }
    }

    static func detectLanguage(forCountry rawCountry: String) -> AppLanguage {
        let trimmed = rawCountry.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .en }

        // Provjera arapskih naziva država (prije ASCII normalizacije)
        let arabicCountries = [
            "السعودية", "المملكة العربية السعودية", "الإمارات", "الامارات",
            "قطر", "مصر", "الأردن", "الاردن", "الكويت", "المغرب",
            "تونس", "الجزائر", "البحرين", "عمان", "عُمان", "العراق",
            "سوريا", "لبنان", "فلسطين", "اليمن", "ليبيا", "السودان",
            "موريتانيا", "الصومال", "جيبوتي", "جزر القمر"
        ]
        if arabicCountries.contains(where: { trimmed.contains($0) }) {
            return .ar
        }

        let normalized = trimmed
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .lowercased()

        // 1. Bosanski: BiH, Hrvatska, Srbija, Crna Gora
        let bsExact: Set<String> = [
            "ba", "bih", "hr", "rs", "me", "srb", "cg",
            "bosnia", "bosna", "croatia", "hrvatska", "serbia", "srbija", "montenegro", "crna gora"
        ]
        let bsKeywords = ["bosn", "herzeg", "herceg", "croat", "hrvat", "serb", "srbij", "montenegr", "crna gora"]
        if bsExact.contains(normalized) || bsKeywords.contains(where: { normalized.contains($0) }) {
            return .bs
        }

        // 2. Njemački: Njemačka, Austrija, Švicarska (i Lihtenštajn)
        let deExact: Set<String> = [
            "de", "at", "ch", "li",
            "germany", "deutschland", "njemacka", "nemacka",
            "austria", "osterreich", "austrija",
            "switzerland", "schweiz", "suisse", "svicarska", "svajcarska",
            "liechtenstein"
        ]
        let deKeywords = ["german", "deutsch", "njemack", "austri", "osterreich", "switzer", "schweiz", "svicarsk", "liechtenstein"]
        if deExact.contains(normalized) || deKeywords.contains(where: { normalized.contains($0) }) {
            return .de
        }

        // 3. Turski: Turska
        let trExact: Set<String> = ["tr", "turkey", "turkiye", "turska"]
        let trKeywords = ["turkey", "turkiy", "tursk"]
        if trExact.contains(normalized) || trKeywords.contains(where: { normalized.contains($0) }) {
            return .tr
        }

        // 4. Francuski: Francuska, Belgija (i Luksemburg, Monako)
        let frExact: Set<String> = [
            "fr", "be", "lu", "mc",
            "france", "francuska", "belgium", "belgique", "belgien", "belgija",
            "luxembourg", "luksemburg", "monaco", "monako"
        ]
        let frKeywords = ["franc", "belgi", "luxemb", "monaco"]
        if frExact.contains(normalized) || frKeywords.contains(where: { normalized.contains($0) }) {
            return .fr
        }

        // 5. Arapski: Arapske zemlje
        let arExact: Set<String> = [
            "sa", "ksa", "ae", "uae", "qa", "eg", "jo", "kw", "ma", "tn",
            "dz", "bh", "om", "iq", "sy", "lb", "ps", "ye", "ly", "sd", "mr"
        ]
        let arKeywords = [
            "saudi", "arabia", "arabija", "emirates", "emirati", "qatar", "katar",
            "egypt", "egipat", "jordan", "kuwait", "kuvajt", "morocco", "maroc", "maroko",
            "tunisia", "tunisie", "tunis", "algeria", "algerie", "alzir",
            "bahrain", "bahrein", "oman", "iraq", "irak", "syria", "sirija",
            "lebanon", "liban", "palestin", "yemen", "jemen", "libya", "libija",
            "sudan", "mauritania"
        ]
        if arExact.contains(normalized) || arKeywords.contains(where: { normalized.contains($0) }) {
            return .ar
        }

        // 6. Sve ostale države (SAD, UK, Kanada, Australija, itd.) → Engleski fallback
        return .en
    }

    // MARK: - Nazivi namaza

    /// Puni naziv u padajućem meniju: prilagođen jeziku + arapski + transkripcija
    /// (na arapskom: samo arapski naziv + transkripcija).
    static func fullVakatName(_ vakat: VakatType, in language: AppLanguage) -> String {
        switch language {
        case .bs:
            switch vakat {
            case .zora: return "Sabah (zora) — الفَجْر / الصُّبْح (Al-Fajr / Aṣ-Ṣubḥ)"
            case .izlazakSunca: return "Izlazak sunca — الشُّرُوق (Ash-Shurūq)"
            case .podne: return "Podne — الظُّهْر (Aẓ-Ẓuhr)"
            case .ikindija: return "Ikindija — العَصْر (Al-ʿAṣr)"
            case .aksam: return "Akšam — المَغْرِب (Al-Maghrib)"
            case .jacija: return "Jacija — العِشَاء (Al-ʿIshāʾ)"
            }
        case .en:
            switch vakat {
            case .zora: return "Fajr (Dawn) — الفَجْر / الصُّبْح (Al-Fajr / Aṣ-Ṣubḥ)"
            case .izlazakSunca: return "Sunrise — الشُّرُوق (Ash-Shurūq)"
            case .podne: return "Dhuhr (Noon) — الظُّهْر (Aẓ-Ẓuhr)"
            case .ikindija: return "Asr (Afternoon) — العَصْر (Al-ʿAṣr)"
            case .aksam: return "Maghrib (Sunset) — المَغْرِب (Al-Maghrib)"
            case .jacija: return "Isha (Night) — العِشَاء (Al-ʿIshāʾ)"
            }
        case .de:
            switch vakat {
            case .zora: return "Fajr (Morgengebet) — الفَجْر / الصُّبْح (Al-Fajr / Aṣ-Ṣubḥ)"
            case .izlazakSunca: return "Sonnenaufgang — الشُّرُوق (Ash-Shurūq)"
            case .podne: return "Dhuhr (Mittagsgebet) — الظُّهْر (Aẓ-Ẓuhr)"
            case .ikindija: return "Asr (Nachmittagsgebet) — العَصْر (Al-ʿAṣr)"
            case .aksam: return "Maghrib (Abendgebet) — المَغْرِب (Al-Maghrib)"
            case .jacija: return "Isha (Nachtgebet) — العِشَاء (Al-ʿIshāʾ)"
            }
        case .tr:
            switch vakat {
            case .zora: return "Sabah / İmsak — الفَجْر / الصُّبْح (Al-Fajr / Aṣ-Ṣubḥ)"
            case .izlazakSunca: return "Güneş — الشُّرُوق (Ash-Shurūq)"
            case .podne: return "Öğle — الظُّهْر (Aẓ-Ẓuhr)"
            case .ikindija: return "İkindi — العَصْر (Al-ʿAṣr)"
            case .aksam: return "Akşam — المَغْرِب (Al-Maghrib)"
            case .jacija: return "Yatsı — العِشَاء (Al-ʿIshāʾ)"
            }
        case .fr:
            switch vakat {
            case .zora: return "Fajr (Aube) — الفَجْر / الصُّبْح (Al-Fajr / Aṣ-Ṣubḥ)"
            case .izlazakSunca: return "Lever du soleil — الشُّرُوق (Ash-Shurūq)"
            case .podne: return "Dhuhr (Midi) — الظُّهْر (Aẓ-Ẓuhr)"
            case .ikindija: return "Asr (Après-midi) — العَصْر (Al-ʿAṣr)"
            case .aksam: return "Maghrib (Coucher) — المَغْرِب (Al-Maghrib)"
            case .jacija: return "Isha (Nuit) — العِشَاء (Al-ʿIshāʾ)"
            }
        case .ar:
            switch vakat {
            case .zora: return "الفَجْر / الصُّبْح (Al-Fajr / Aṣ-Ṣubḥ)"
            case .izlazakSunca: return "الشُّرُوق (Ash-Shurūq)"
            case .podne: return "الظُّهْر (Aẓ-Ẓuhr)"
            case .ikindija: return "العَصْر (Al-ʿAṣr)"
            case .aksam: return "المَغْرِب (Al-Maghrib)"
            case .jacija: return "العِشَاء (Al-ʿIshāʾ)"
            }
        }
    }

    /// Samo primarni naziv namaza za gornji red u SwiftUI kartici.
    static func primaryVakatName(_ vakat: VakatType, in language: AppLanguage) -> String {
        switch language {
        case .bs:
            switch vakat {
            case .zora: return "Sabah (zora)"
            case .izlazakSunca: return "Izlazak sunca"
            case .podne: return "Podne"
            case .ikindija: return "Ikindija"
            case .aksam: return "Akšam"
            case .jacija: return "Jacija"
            }
        case .en:
            switch vakat {
            case .zora: return "Fajr (Dawn)"
            case .izlazakSunca: return "Sunrise"
            case .podne: return "Dhuhr (Noon)"
            case .ikindija: return "Asr (Afternoon)"
            case .aksam: return "Maghrib (Sunset)"
            case .jacija: return "Isha (Night)"
            }
        case .de:
            switch vakat {
            case .zora: return "Fajr (Morgengebet)"
            case .izlazakSunca: return "Sonnenaufgang"
            case .podne: return "Dhuhr (Mittagsgebet)"
            case .ikindija: return "Asr (Nachmittagsgebet)"
            case .aksam: return "Maghrib (Abendgebet)"
            case .jacija: return "Isha (Nachtgebet)"
            }
        case .tr:
            switch vakat {
            case .zora: return "Sabah / İmsak"
            case .izlazakSunca: return "Güneş"
            case .podne: return "Öğle"
            case .ikindija: return "İkindi"
            case .aksam: return "Akşam"
            case .jacija: return "Yatsı"
            }
        case .fr:
            switch vakat {
            case .zora: return "Fajr (Aube)"
            case .izlazakSunca: return "Lever du soleil"
            case .podne: return "Dhuhr (Midi)"
            case .ikindija: return "Asr (Après-midi)"
            case .aksam: return "Maghrib (Coucher)"
            case .jacija: return "Isha (Nuit)"
            }
        case .ar:
            switch vakat {
            case .zora: return "الفَجْر / الصُّبْح"
            case .izlazakSunca: return "الشُّرُوق"
            case .podne: return "الظُّهْر"
            case .ikindija: return "العَصْر"
            case .aksam: return "المَغْرِب"
            case .jacija: return "العِشَاء"
            }
        }
    }

    /// Arapski naziv + transkripcija za podnaslov u SwiftUI kartici (na arapskom samo transkripcija).
    static func secondaryVakatSubtitle(_ vakat: VakatType, in language: AppLanguage) -> String {
        if language == .ar {
            switch vakat {
            case .zora: return "Al-Fajr / Aṣ-Ṣubḥ"
            case .izlazakSunca: return "Ash-Shurūq"
            case .podne: return "Aẓ-Ẓuhr"
            case .ikindija: return "Al-ʿAṣr"
            case .aksam: return "Al-Maghrib"
            case .jacija: return "Al-ʿIshāʾ"
            }
        }
        switch vakat {
        case .zora: return "الفَجْر / الصُّبْح • Al-Fajr / Aṣ-Ṣubḥ"
        case .izlazakSunca: return "الشُّرُوق • Ash-Shurūq"
        case .podne: return "الظُّهْر • Aẓ-Ẓuhr"
        case .ikindija: return "العَصْر • Al-ʿAṣr"
        case .aksam: return "المَغْرِب • Al-Maghrib"
        case .jacija: return "العِشَاء • Al-ʿIshāʾ"
        }
    }

    /// Kratki naziv za gornju sistemsku traku (kompaktno za MacBook Air s notchom).
    static func shortVakatName(_ vakat: VakatType, in language: AppLanguage) -> String {
        switch language {
        case .bs:
            switch vakat {
            case .zora: return "Sabah"
            case .izlazakSunca: return "Izlazak"
            case .podne: return "Podne"
            case .ikindija: return "Ikindija"
            case .aksam: return "Akšam"
            case .jacija: return "Jacija"
            }
        case .en:
            switch vakat {
            case .zora: return "Fajr"
            case .izlazakSunca: return "Sunrise"
            case .podne: return "Dhuhr"
            case .ikindija: return "Asr"
            case .aksam: return "Maghrib"
            case .jacija: return "Isha"
            }
        case .de:
            switch vakat {
            case .zora: return "Fajr"
            case .izlazakSunca: return "Aufgang"
            case .podne: return "Dhuhr"
            case .ikindija: return "Asr"
            case .aksam: return "Maghrib"
            case .jacija: return "Isha"
            }
        case .tr:
            switch vakat {
            case .zora: return "Sabah"
            case .izlazakSunca: return "Güneş"
            case .podne: return "Öğle"
            case .ikindija: return "İkindi"
            case .aksam: return "Akşam"
            case .jacija: return "Yatsı"
            }
        case .fr:
            switch vakat {
            case .zora: return "Fajr"
            case .izlazakSunca: return "Lever"
            case .podne: return "Dhuhr"
            case .ikindija: return "Asr"
            case .aksam: return "Maghrib"
            case .jacija: return "Isha"
            }
        case .ar:
            switch vakat {
            case .zora: return "الفجر"
            case .izlazakSunca: return "الشروق"
            case .podne: return "الظهر"
            case .ikindija: return "العصر"
            case .aksam: return "المغرب"
            case .jacija: return "العشاء"
            }
        }
    }

    /// Naziv namaza za naslove notifikacija i statusne linije.
    static func notificationVakatName(_ vakat: VakatType, in language: AppLanguage) -> String {
        switch language {
        case .bs:
            switch vakat {
            case .zora: return "Sabah (Al-Fajr)"
            case .izlazakSunca: return "Izlazak sunca (Ash-Shurūq)"
            case .podne: return "Podne (Aẓ-Ẓuhr)"
            case .ikindija: return "Ikindija (Al-ʿAṣr)"
            case .aksam: return "Akšam (Al-Maghrib)"
            case .jacija: return "Jacija (Al-ʿIshāʾ)"
            }
        case .en:
            switch vakat {
            case .zora: return "Fajr"
            case .izlazakSunca: return "Sunrise"
            case .podne: return "Dhuhr"
            case .ikindija: return "Asr"
            case .aksam: return "Maghrib"
            case .jacija: return "Isha"
            }
        case .de:
            switch vakat {
            case .zora: return "Fajr"
            case .izlazakSunca: return "Sonnenaufgang"
            case .podne: return "Dhuhr"
            case .ikindija: return "Asr"
            case .aksam: return "Maghrib"
            case .jacija: return "Isha"
            }
        case .tr:
            switch vakat {
            case .zora: return "Sabah"
            case .izlazakSunca: return "Güneş"
            case .podne: return "Öğle"
            case .ikindija: return "İkindi"
            case .aksam: return "Akşam"
            case .jacija: return "Yatsı"
            }
        case .fr:
            switch vakat {
            case .zora: return "Fajr"
            case .izlazakSunca: return "Lever du soleil"
            case .podne: return "Dhuhr"
            case .ikindija: return "Asr"
            case .aksam: return "Maghrib"
            case .jacija: return "Isha"
            }
        case .ar:
            switch vakat {
            case .zora: return "الفجر"
            case .izlazakSunca: return "الشروق"
            case .podne: return "الظهر"
            case .ikindija: return "العصر"
            case .aksam: return "المغرب"
            case .jacija: return "العشاء"
            }
        }
    }

    // MARK: - Odbrojavanje (gornja traka i meni)

    static func formatDuration(_ seconds: TimeInterval, in language: AppLanguage) -> String {
        let totalMinutes = Int(max(0, seconds)) / 60
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60

        switch language {
        case .tr:
            if totalMinutes >= 60 {
                return minutes > 0 ? "\(hours)s \(minutes)d" : "\(hours)s"
            } else if totalMinutes >= 1 {
                return "\(totalMinutes)d"
            } else {
                return "<1d"
            }
        case .ar:
            if totalMinutes >= 60 {
                return minutes > 0 ? "\(hours)س \(minutes)د" : "\(hours)س"
            } else if totalMinutes >= 1 {
                return "\(totalMinutes)د"
            } else {
                return "<1د"
            }
        case .bs, .en, .de, .fr:
            if totalMinutes >= 60 {
                return minutes > 0 ? "\(hours)h \(minutes)m" : "\(hours)h"
            } else if totalMinutes >= 1 {
                return "\(totalMinutes)m"
            } else {
                return "<1m"
            }
        }
    }

    /// Puni tekst odbrojavanja za gornju traku (uz nativnu template ikonicu, bez emojija).
    static func menuBarCountdown(vakat: VakatType, remainingSeconds: TimeInterval, in language: AppLanguage) -> String {
        let name = shortVakatName(vakat, in: language)
        let dur = formatDuration(remainingSeconds, in: language)
        switch language {
        case .bs: return "\(name) za \(dur)"
        case .en: return "\(name) in \(dur)"
        case .de: return "\(name) in \(dur)"
        case .tr: return "\(name) \(dur)"
        case .fr: return "\(name) dans \(dur)"
        case .ar: return "\(name) بعد \(dur)"
        }
    }

    // MARK: - Statusi u Menu Baru i meniju

    static func loadingTitle(in language: AppLanguage) -> String {
        switch language {
        case .bs: return "..."
        case .en: return "..."
        case .de: return "..."
        case .tr: return "..."
        case .fr: return "..."
        case .ar: return "..."
        }
    }

    static func offlineTitle(in language: AppLanguage) -> String {
        switch language {
        case .bs: return "Offline"
        case .en: return "Offline"
        case .de: return "Offline"
        case .tr: return "Çevrimdışı"
        case .fr: return "Hors ligne"
        case .ar: return "غير متصل"
        }
    }

    static func sourceVaktija(in language: AppLanguage) -> String {
        switch language {
        case .bs: return "Izvor: Vaktija.ba (Takvim IZ BiH)"
        case .en: return "Source: Vaktija.ba (Takvim IZ BiH)"
        case .de: return "Quelle: Vaktija.ba (Takvim IZ BiH)"
        case .tr: return "Kaynak: Vaktija.ba (Takvim IZ BiH)"
        case .fr: return "Source : Vaktija.ba (Takvim IZ BiH)"
        case .ar: return "المصدر: Vaktija.ba (تقويم البوسنة)"
        }
    }

    static func sourceAlAdhan(method: String, timeZone: String?, in language: AppLanguage) -> String {
        let suffix = timeZone.map { " • \($0)" } ?? ""
        switch language {
        case .bs: return "Izvor: AlAdhan • \(method)\(suffix)"
        case .en: return "Source: AlAdhan • \(method)\(suffix)"
        case .de: return "Quelle: AlAdhan • \(method)\(suffix)"
        case .tr: return "Kaynak: AlAdhan • \(method)\(suffix)"
        case .fr: return "Source : AlAdhan • \(method)\(suffix)"
        case .ar: return "المصدر: AlAdhan • \(method)\(suffix)"
        }
    }

    static func activePrayerStatus(prayer: VakatType, remainingSeconds: TimeInterval, in language: AppLanguage) -> String {
        let name = notificationVakatName(prayer, in: language)
        let dur = formatDuration(remainingSeconds, in: language)
        switch language {
        case .bs: return "Aktivni vakat: \(name) • Ističe za \(dur)"
        case .en: return "Current prayer: \(name) • Ends in \(dur)"
        case .de: return "Aktuelles Gebet: \(name) • Endet in \(dur)"
        case .tr: return "Aktif vakit: \(name) • Bitimine \(dur)"
        case .fr: return "Prière en cours : \(name) • Fin dans \(dur)"
        case .ar: return "الوقت الحالي: \(name) • ينتهي بعد \(dur)"
        }
    }

    static func nextPrayerStatus(vakat: VakatType, remainingSeconds: TimeInterval, in language: AppLanguage) -> String {
        let name = notificationVakatName(vakat, in: language)
        let dur = formatDuration(remainingSeconds, in: language)
        switch language {
        case .bs: return "Sljedeći vakat: \(name) za \(dur)"
        case .en: return "Next prayer: \(name) in \(dur)"
        case .de: return "Nächstes Gebet: \(name) in \(dur)"
        case .tr: return "Sonraki vakit: \(name) (\(dur))"
        case .fr: return "Prochaine prière : \(name) dans \(dur)"
        case .ar: return "الصلاة القادمة: \(name) بعد \(dur)"
        }
    }

    static func offlineCacheBanner(in language: AppLanguage) -> String {
        switch language {
        case .bs: return "Offline režim (lokalni mjesečni keš)"
        case .en: return "Offline mode (local monthly cache)"
        case .de: return "Offline-Modus (lokaler Monats-Cache)"
        case .tr: return "Çevrimdışı mod (yerel aylık önbellek)"
        case .fr: return "Mode hors ligne (cache mensuel local)"
        case .ar: return "وضع عدم الاتصال (الذاكرة المحلية)"
        }
    }

    static func noInternetNoCacheBanner(in language: AppLanguage) -> String {
        switch language {
        case .bs: return "Nema interneta i lokalnog keša"
        case .en: return "No internet connection and no local cache"
        case .de: return "Keine Internetverbindung und kein lokaler Cache"
        case .tr: return "İnternet bağlantısı ve yerel önbellek yok"
        case .fr: return "Pas de connexion Internet ni de cache local"
        case .ar: return "لا يوجد اتصال بالإنترنت ولا توجد بيانات مخزنة"
        }
    }

    static func fetchingFrom(source: String, in language: AppLanguage) -> String {
        switch language {
        case .bs: return "Preuzimam vaktiju sa \(source)..."
        case .en: return "Fetching prayer times from \(source)..."
        case .de: return "Lade Gebetszeiten von \(source)..."
        case .tr: return "\(source) üzerinden vakitler alınıyor..."
        case .fr: return "Récupération des horaires depuis \(source)..."
        case .ar: return "جارٍ جلب مواقيت الصلاة من \(source)..."
        }
    }

    static func noDataHint(in language: AppLanguage) -> String {
        switch language {
        case .bs: return "Podaci nisu dostupni. Kliknite 'Osvježi sada'."
        case .en: return "No data available. Click 'Refresh Now'."
        case .de: return "Keine Daten verfügbar. Klicken Sie auf 'Jetzt aktualisieren'."
        case .tr: return "Veri mevcut değil. 'Şimdi Yenile'ye tıklayın."
        case .fr: return "Aucune donnée disponible. Cliquez sur 'Actualiser'."
        case .ar: return "لا توجد بيانات. انقر على 'تحديث الآن'."
        }
    }

    // MARK: - Stavke menija

    static func locationMenuTitle(_ locationName: String, in language: AppLanguage) -> String {
        switch language {
        case .bs: return "Lokacija: \(locationName)"
        case .en: return "Location: \(locationName)"
        case .de: return "Standort: \(locationName)"
        case .tr: return "Konum: \(locationName)"
        case .fr: return "Lieu : \(locationName)"
        case .ar: return "الموقع: \(locationName)"
        }
    }

    static func vaktijaRegionSubmenuTitle(in language: AppLanguage) -> String {
        switch language {
        case .bs: return "Bosna i Hercegovina i regija (Vaktija.ba)"
        case .en: return "Bosnia & Herzegovina and Region (Vaktija.ba)"
        case .de: return "Bosnien & Herzegowina und Region (Vaktija.ba)"
        case .tr: return "Bosna-Hersek ve Bölge (Vaktija.ba)"
        case .fr: return "Bosnie-Herzégovine et région (Vaktija.ba)"
        case .ar: return "البوسنة والهرسك والمنطقة (Vaktija.ba)"
        }
    }

    static func popularBiHCitiesHeader(in language: AppLanguage) -> String {
        switch language {
        case .bs: return "Najčešći gradovi (Takvim IZ BiH)"
        case .en: return "Popular Cities (Takvim IZ BiH)"
        case .de: return "Beliebte Städte (Takvim IZ BiH)"
        case .tr: return "Popüler Şehirler (Takvim IZ BiH)"
        case .fr: return "Villes populaires (Takvim IZ BiH)"
        case .ar: return "المدن الشائعة (تقويم البوسنة)"
        }
    }

    static func allCitiesGroupTitle(range: String, in language: AppLanguage) -> String {
        switch language {
        case .bs: return "Svi gradovi (\(range))"
        case .en: return "All Cities (\(range))"
        case .de: return "Alle Städte (\(range))"
        case .tr: return "Tüm Şehirler (\(range))"
        case .fr: return "Toutes les villes (\(range))"
        case .ar: return "جميع المدن (\(range))"
        }
    }

    static func worldPresetsSubmenuTitle(in language: AppLanguage) -> String {
        switch language {
        case .bs: return "Svijet (AlAdhan)"
        case .en: return "World (AlAdhan)"
        case .de: return "Weltweit (AlAdhan)"
        case .tr: return "Dünya (AlAdhan)"
        case .fr: return "Monde (AlAdhan)"
        case .ar: return "العالم (AlAdhan)"
        }
    }

    static func autoLocationMenuTitle(
        isEnabled: Bool,
        currentName: String,
        in language: AppLanguage
    ) -> String {
        let suffix = isEnabled ? " (\(currentName))" : ""
        switch language {
        case .bs: return "Automatska lokacija\(suffix)"
        case .en: return "Automatic Location\(suffix)"
        case .de: return "Automatischer Standort\(suffix)"
        case .tr: return "Otomatik Konum\(suffix)"
        case .fr: return "Localisation automatique\(suffix)"
        case .ar: return "الموقع التلقائي\(suffix)"
        }
    }

    static func autoLocationErrorMessage(in language: AppLanguage) -> String {
        switch language {
        case .bs: return "Automatska detekcija lokacije trenutno nije dostupna. Prikazuje se zadnja sačuvana lokacija."
        case .en: return "Automatic location detection is currently unavailable. Showing the last saved location."
        case .de: return "Automatische Standorterkennung derzeit nicht verfügbar. Letzter gespeicherter Standort wird angezeigt."
        case .tr: return "Otomatik konum algılama şu anda kullanılamıyor. Son kaydedilen konum gösteriliyor."
        case .fr: return "La détection automatique est indisponible. Affichage du dernier lieu enregistré."
        case .ar: return "تحديد الموقع التلقائي غير متاح حالياً. يتم عرض آخر موقع محفوظ."
        }
    }

    static func notificationsAndSoundMenuTitle(in language: AppLanguage) -> String {
        switch language {
        case .bs: return "Obavijesti i zvuk"
        case .en: return "Notifications & Sound"
        case .de: return "Benachrichtigungen & Ton"
        case .tr: return "Bildirimler ve Ses"
        case .fr: return "Notifications et son"
        case .ar: return "الإشعارات والصوت"
        }
    }

    static func launchAtLoginTitle(in language: AppLanguage) -> String {
        switch language {
        case .bs: return "Pokreni pri prijavi"
        case .en: return "Launch at Login"
        case .de: return "Bei Anmeldung starten"
        case .tr: return "Oturum Açıldığında Başlat"
        case .fr: return "Ouvrir à la session"
        case .ar: return "التشغيل عند تسجيل الدخول"
        }
    }

    static func launchAtLoginErrorTitle(in language: AppLanguage) -> String {
        switch language {
        case .bs: return "Pokretanje pri prijavi"
        case .en: return "Launch at Login"
        case .de: return "Bei Anmeldung starten"
        case .tr: return "Oturum Açıldığında Başlat"
        case .fr: return "Ouverture à la session"
        case .ar: return "التشغيل عند تسجيل الدخول"
        }
    }

    static func launchAtLoginErrorMessage(in language: AppLanguage) -> String {
        switch language {
        case .bs: return "Nije moguće automatski izmijeniti ovu postavku. Provjerite System Settings → General → Login Items (i da je aplikacija u folderu /Applications)."
        case .en: return "Could not update this setting automatically. Check System Settings → General → Login Items (and ensure the app is in /Applications)."
        case .de: return "Einstellung konnte nicht automatisch geändert werden. Prüfen Sie Systemeinstellungen → Allgemein → Anmeldeobjekte."
        case .tr: return "Bu ayar otomatik güncellenemedi. Sistem Ayarları → Genel → Oturum Açma Öğeleri bölümünü kontrol edin."
        case .fr: return "Impossible de modifier ce réglage automatiquement. Vérifiez Réglages Système → Général → Ouverture."
        case .ar: return "تعذّر تحديث هذا الإعداد تلقائياً. يرجى مراجعة إعدادات النظام → عام → عناصر تسجيل الدخول."
        }
    }

    static func qiblaOpenFinderTooltip(_ qibla: QiblaInfo, in language: AppLanguage) -> String {
        let base = qiblaLine(qibla, in: language)
        switch language {
        case .bs: return "\(base) — Otvori Qibla Finder"
        case .en: return "\(base) — Open Qibla Finder"
        case .de: return "\(base) — Qibla Finder öffnen"
        case .tr: return "\(base) — Qibla Finder'ı Aç"
        case .fr: return "\(base) — Ouvrir Qibla Finder"
        case .ar: return "\(base) — فتح محدد القبلة"
        }
    }

    static func localizedAPIError(_ error: Error, in language: AppLanguage) -> String {
        if let alAdhanError = error as? AlAdhanAPIError {
            switch alAdhanError {
            case .locationNotFound(let city, let country):
                switch language {
                case .bs: return "Lokacija '\(city), \(country)' nije pronađena. Provjerite naziv grada i države (npr. Berlin, Germany)."
                case .en: return "Location '\(city), \(country)' was not found. Please check the city and country names (e.g. Berlin, Germany)."
                case .de: return "Standort '\(city), \(country)' wurde nicht gefunden. Bitte prüfen Sie Stadt- und Ländernamen (z. B. Berlin, Germany)."
                case .tr: return "'\(city), \(country)' konumu bulunamadı. Lütfen şehir ve ülke adını kontrol edin (örn. Berlin, Germany)."
                case .fr: return "Lieu « \(city), \(country) » introuvable. Vérifiez les noms de la ville et du pays (ex. Berlin, Germany)."
                case .ar: return "تعذّر العثور على الموقع '\(city), \(country)'. يرجى التحقق من اسم المدينة والدولة."
                }
            case .httpError(let code):
                return httpErrorText(code: code, in: language)
            case .invalidURL, .invalidPayload:
                return invalidResponseText(in: language)
            }
        }

        if let vaktijaError = error as? VaktijaAPIError {
            switch vaktijaError {
            case .httpError(let code):
                return httpErrorText(code: code, in: language)
            case .invalidURL, .invalidPayload:
                return invalidResponseText(in: language)
            }
        }

        if error is AutoLocationError {
            return autoLocationErrorMessage(in: language)
        }

        if let urlError = error as? URLError {
            switch urlError.code {
            case .notConnectedToInternet, .networkConnectionLost, .cannotFindHost, .cannotConnectToHost, .timedOut:
                switch language {
                case .bs: return "Nema internet konekcije ili server trenutno nije dostupan."
                case .en: return "No internet connection or the server is currently unreachable."
                case .de: return "Keine Internetverbindung oder Server derzeit nicht erreichbar."
                case .tr: return "İnternet bağlantısı yok veya sunucuya şu anda ulaşılamıyor."
                case .fr: return "Pas de connexion Internet ou serveur temporairement inaccessible."
                case .ar: return "لا يوجد اتصال بالإنترنت أو تعذّر الوصول إلى الخادم حالياً."
                }
            default:
                break
            }
        }

        return error.localizedDescription
    }

    private static func httpErrorText(code: Int, in language: AppLanguage) -> String {
        switch language {
        case .bs: return "Server je vratio grešku (HTTP \(code))."
        case .en: return "The server returned an error (HTTP \(code))."
        case .de: return "Der Server hat einen Fehler gemeldet (HTTP \(code))."
        case .tr: return "Sunucu bir hata döndürdü (HTTP \(code))."
        case .fr: return "Le serveur a renvoyé une erreur (HTTP \(code))."
        case .ar: return "أعاد الخادم خطأً (HTTP \(code))."
        }
    }

    private static func invalidResponseText(in language: AppLanguage) -> String {
        switch language {
        case .bs: return "Neočekivan format odgovora sa servera."
        case .en: return "Unexpected response format from the server."
        case .de: return "Unerwartetes Antwortformat vom Server."
        case .tr: return "Sunucudan beklenmeyen yanıt formatı alındı."
        case .fr: return "Format de réponse inattendu du serveur."
        case .ar: return "تنسيق استجابة غير متوقع من الخادم."
        }
    }

    static func worldRegionTitle(_ key: String, in language: AppLanguage) -> String {
        switch key {
        case "europe":
            switch language {
            case .bs: return "Evropa"
            case .en: return "Europe"
            case .de: return "Europa"
            case .tr: return "Avrupa"
            case .fr: return "Europe"
            case .ar: return "أوروبا"
            }
        case "turkey_me":
            switch language {
            case .bs: return "Turska i Bliski istok"
            case .en: return "Turkey & Middle East"
            case .de: return "Türkei & Naher Osten"
            case .tr: return "Türkiye ve Orta Doğu"
            case .fr: return "Turquie et Moyen-Orient"
            case .ar: return "تركيا والشرق الأوسط"
            }
        case "north_america":
            switch language {
            case .bs: return "Sjeverna Amerika"
            case .en: return "North America"
            case .de: return "Nordamerika"
            case .tr: return "Kuzey Amerika"
            case .fr: return "Amérique du Nord"
            case .ar: return "أمريكا الشمالية"
            }
        case "asia_australia":
            switch language {
            case .bs: return "Azija i Australija"
            case .en: return "Asia & Australia"
            case .de: return "Asien & Australien"
            case .tr: return "Asya ve Avustralya"
            case .fr: return "Asie et Australie"
            case .ar: return "آسيا وأستراليا"
            }
        default:
            return key
        }
    }

    static func recentWorldLocationsHeader(in language: AppLanguage) -> String {
        switch language {
        case .bs: return "Nedavne svjetske lokacije"
        case .en: return "Recent World Locations"
        case .de: return "Zuletzt gewählte Orte"
        case .tr: return "Son Dünya Konumları"
        case .fr: return "Lieux récents"
        case .ar: return "المواقع العالمية الأخيرة"
        }
    }

    static func enterCustomLocationMenuItem(in language: AppLanguage) -> String {
        switch language {
        case .bs: return "Unesi bilo koji grad i državu..."
        case .en: return "Enter Any City & Country..."
        case .de: return "Beliebige Stadt & Land eingeben..."
        case .tr: return "Herhangi Bir Şehir ve Ülke Gir..."
        case .fr: return "Saisir une ville et un pays..."
        case .ar: return "إدخال أي مدينة ودولة..."
        }
    }

    static func calculationMethodMenuTitle(_ shortLabel: String, in language: AppLanguage) -> String {
        switch language {
        case .bs: return "Metoda proračuna (Svijet): \(shortLabel)"
        case .en: return "Calculation Method (World): \(shortLabel)"
        case .de: return "Berechnungsmethode (Welt): \(shortLabel)"
        case .tr: return "Hesaplama Yöntemi (Dünya): \(shortLabel)"
        case .fr: return "Méthode de calcul (Monde) : \(shortLabel)"
        case .ar: return "طريقة الحساب (العالم): \(shortLabel)"
        }
    }

    static func methodDisplayName(_ method: AlAdhanMethod, in language: AppLanguage) -> String {
        switch method {
        case .auto:
            switch language {
            case .bs: return "Automatski (preporuka za državu)"
            case .en: return "Automatic (Recommended by Country)"
            case .de: return "Automatisch (nach Land empfohlen)"
            case .tr: return "Otomatik (Ülkeye göre)"
            case .fr: return "Automatique (selon le pays)"
            case .ar: return "تلقائي (حسب الدولة)"
            }
        case .mwl:
            return "Muslim World League (MWL)"
        case .diyanet:
            switch language {
            case .bs: return "Diyanet (Turska / Balkan)"
            case .en: return "Diyanet (Turkey / Balkans)"
            case .de: return "Diyanet (Türkei / Balkan)"
            case .tr: return "Diyanet İşleri Başkanlığı"
            case .fr: return "Diyanet (Turquie / Balkans)"
            case .ar: return "رئاسة الشؤون الدينية التركية (Diyanet)"
            }
        case .isna:
            switch language {
            case .bs: return "ISNA (Sjeverna Amerika)"
            case .en: return "ISNA (North America)"
            case .de: return "ISNA (Nordamerika)"
            case .tr: return "ISNA (Kuzey Amerika)"
            case .fr: return "ISNA (Amérique du Nord)"
            case .ar: return "ISNA (أمريكا الشمالية)"
            }
        case .makkah:
            switch language {
            case .bs: return "Umm Al-Qura (Meka / S. Arabija)"
            case .en: return "Umm Al-Qura (Makkah / Saudi Arabia)"
            case .de: return "Umm Al-Qura (Mekka / Saudi-Arabien)"
            case .tr: return "Ümmü'l-Kura (Mekke / S. Arabistan)"
            case .fr: return "Umm Al-Qura (La Mecque / Arabie saoudite)"
            case .ar: return "أم القرى (مكة المكرمة)"
            }
        case .egypt:
            switch language {
            case .bs: return "Egipatska generalna uprava"
            case .en: return "Egyptian General Authority of Survey"
            case .de: return "Ägyptische Generalbehörde"
            case .tr: return "Mısır Genel Ölçüm Kurumu"
            case .fr: return "Autorité générale égyptienne"
            case .ar: return "الهيئة المصرية العامة للمساحة"
            }
        case .karachi:
            switch language {
            case .bs: return "Univerzitet u Karačiju (Južna Azija)"
            case .en: return "University of Islamic Sciences, Karachi"
            case .de: return "Universität Karachi (Südasien)"
            case .tr: return "Karaçi İslam Bilimleri Üniversitesi"
            case .fr: return "Université de Karachi (Asie du Sud)"
            case .ar: return "جامعة العلوم الإسلامية بكراتشي"
            }
        case .uoif:
            switch language {
            case .bs: return "UOIF (Francuska)"
            case .en: return "UOIF (France)"
            case .de: return "UOIF (Frankreich)"
            case .tr: return "UOIF (Fransa)"
            case .fr: return "UOIF (Musulmans de France)"
            case .ar: return "اتحاد المنظمات الإسلامية في فرنسا (UOIF)"
            }
        }
    }

    static func methodShortLabel(_ method: AlAdhanMethod, in language: AppLanguage) -> String {
        if method == .auto {
            switch language {
            case .bs: return "Auto"
            case .en: return "Auto"
            case .de: return "Auto"
            case .tr: return "Oto"
            case .fr: return "Auto"
            case .ar: return "تلقائي"
            }
        }
        return method.shortLabel
    }

    // MARK: - Podmeni Jezik / Language

    static func languageMenuTitle(
        preference: LanguagePreference,
        activeLanguage: AppLanguage
    ) -> String {
        let valueLabel: String
        if preference == .auto {
            switch activeLanguage {
            case .bs: valueLabel = "Automatski (\(activeLanguage.nativeName))"
            case .en: valueLabel = "Auto (\(activeLanguage.nativeName))"
            case .de: valueLabel = "Automatisch (\(activeLanguage.nativeName))"
            case .tr: valueLabel = "Otomatik (\(activeLanguage.nativeName))"
            case .fr: valueLabel = "Automatique (\(activeLanguage.nativeName))"
            case .ar: valueLabel = "تلقائي (\(activeLanguage.nativeName))"
            }
        } else {
            valueLabel = activeLanguage.nativeName
        }

        switch activeLanguage {
        case .bs: return "Jezik / Language: \(valueLabel)"
        case .en: return "Language: \(valueLabel)"
        case .de: return "Sprache / Language: \(valueLabel)"
        case .tr: return "Dil / Language: \(valueLabel)"
        case .fr: return "Langue / Language : \(valueLabel)"
        case .ar: return "اللغة / Language: \(valueLabel)"
        }
    }

    static func autoLanguageOptionTitle(detected: AppLanguage, in activeLanguage: AppLanguage) -> String {
        switch activeLanguage {
        case .bs: return "Automatski (po lokaciji → \(detected.nativeName))"
        case .en: return "Automatic (by Location → \(detected.nativeName))"
        case .de: return "Automatisch (nach Standort → \(detected.nativeName))"
        case .tr: return "Otomatik (Konuma göre → \(detected.nativeName))"
        case .fr: return "Automatique (selon le lieu → \(detected.nativeName))"
        case .ar: return "تلقائي (حسب الموقع ← \(detected.nativeName))"
        }
    }

    // MARK: - Alarmi, osvježavanje, keš i izlaz

    static func alarmsToggleTitle(in language: AppLanguage) -> String {
        switch language {
        case .bs: return "Alarmi (30m i 15m prije isteka)"
        case .en: return "Alarms (30m & 15m before end)"
        case .de: return "Alarme (30m & 15m vor Ende)"
        case .tr: return "Alarmlar (bitiminden 30dk ve 15dk önce)"
        case .fr: return "Alertes (30m et 15m avant la fin)"
        case .ar: return "التنبيهات (قبل الانتهاء بـ 30 و 15 د)"
        }
    }

    static func sendTestNotificationTitle(in language: AppLanguage) -> String {
        switch language {
        case .bs: return "Pošalji testnu zvučnu obavijest"
        case .en: return "Send Test Sound Notification"
        case .de: return "Test-Benachrichtigung senden"
        case .tr: return "Test Sesli Bildirimi Gönder"
        case .fr: return "Envoyer une notification de test"
        case .ar: return "إرسال إشعار صوتي تجريبي"
        }
    }

    static func refreshNowTitle(isRefreshing: Bool, in language: AppLanguage) -> String {
        if isRefreshing {
            switch language {
            case .bs: return "Osvježavam podatke..."
            case .en: return "Refreshing..."
            case .de: return "Aktualisiere..."
            case .tr: return "Yenileniyor..."
            case .fr: return "Actualisation..."
            case .ar: return "جارٍ التحديث..."
            }
        }
        switch language {
        case .bs: return "Osvježi sada"
        case .en: return "Refresh Now"
        case .de: return "Jetzt aktualisieren"
        case .tr: return "Şimdi Yenile"
        case .fr: return "Actualiser maintenant"
        case .ar: return "تحديث الآن"
        }
    }

    static func cacheNotLoadedLine(in language: AppLanguage) -> String {
        switch language {
        case .bs: return "Lokalni keš: nije preuzet"
        case .en: return "Local cache: not downloaded"
        case .de: return "Lokaler Cache: nicht geladen"
        case .tr: return "Yerel önbellek: indirilmedi"
        case .fr: return "Cache local : non téléchargé"
        case .ar: return "الذاكرة المحلية: غير محملة"
        }
    }

    static func cacheStatusLine(month: Int, year: Int, daysCount: Int, syncTime: String, in language: AppLanguage) -> String {
        let monthYear = String(format: "%02d/%04d", month, year)
        switch language {
        case .bs: return "Keš: \(monthYear) (\(daysCount) dana) • Osvježeno \(syncTime)"
        case .en: return "Cache: \(monthYear) (\(daysCount) days) • Synced \(syncTime)"
        case .de: return "Cache: \(monthYear) (\(daysCount) Tage) • Stand \(syncTime)"
        case .tr: return "Önbellek: \(monthYear) (\(daysCount) gün) • Güncellendi \(syncTime)"
        case .fr: return "Cache : \(monthYear) (\(daysCount) jours) • Synchronisé \(syncTime)"
        case .ar: return "التخزين: \(monthYear) (\(daysCount) يوماً) • التحديث \(syncTime)"
        }
    }

    static func quitTitle(in language: AppLanguage) -> String {
        switch language {
        case .bs: return "Zatvori Vaktiju"
        case .en: return "Quit Vaktija"
        case .de: return "Vaktija beenden"
        case .tr: return "Vaktija'dan Çık"
        case .fr: return "Quitter Vaktija"
        case .ar: return "إغلاق Vaktija"
        }
    }

    // MARK: - Dijalog za unos grada i države

    static func customDialogTitle(in language: AppLanguage) -> String {
        switch language {
        case .bs: return "Odabir grada i države (Svijet)"
        case .en: return "Select City & Country (World)"
        case .de: return "Stadt & Land wählen (Weltweit)"
        case .tr: return "Şehir ve Ülke Seçimi (Dünya)"
        case .fr: return "Choisir une ville et un pays (Monde)"
        case .ar: return "اختيار المدينة والدولة (العالم)"
        }
    }

    static func customDialogInfo(in language: AppLanguage) -> String {
        switch language {
        case .bs: return "Unesite bilo koji grad i državu na svijetu (AlAdhan API). Za gradove u BiH i Sandžaku koristite Vaktija.ba radi tačnosti Takvima IZ BiH."
        case .en: return "Enter any city and country in the world (AlAdhan API). For Bosnia & Herzegovina and Sandžak, Vaktija.ba is used for official Takvim accuracy."
        case .de: return "Geben Sie eine beliebige Stadt und ein Land weltweit ein (AlAdhan API). Für Bosnien & Herzegowina wird Vaktija.ba verwendet."
        case .tr: return "Dünyadaki herhangi bir şehir ve ülkeyi girin (AlAdhan API). Bosna-Hersek için resmi Vaktija.ba takvimi kullanılır."
        case .fr: return "Saisissez n'importe quelle ville et pays du monde (AlAdhan API). Pour la Bosnie-Herzégovine, Vaktija.ba est utilisé."
        case .ar: return "أدخل أي مدينة ودولة في العالم (AlAdhan API). بالنسبة للبوسنة والهرسك يُستخدم موقع Vaktija.ba الرسمي."
        }
    }

    static func saveAndLoadButton(in language: AppLanguage) -> String {
        switch language {
        case .bs: return "Sačuvaj i učitaj"
        case .en: return "Save & Load"
        case .de: return "Speichern & Laden"
        case .tr: return "Kaydet ve Yükle"
        case .fr: return "Enregistrer et charger"
        case .ar: return "حفظ وتحميل"
        }
    }

    static func cancelButton(in language: AppLanguage) -> String {
        switch language {
        case .bs: return "Odustani"
        case .en: return "Cancel"
        case .de: return "Abbrechen"
        case .tr: return "İptal"
        case .fr: return "Annuler"
        case .ar: return "إلغاء"
        }
    }

    static func okButton(in language: AppLanguage) -> String {
        switch language {
        case .bs: return "U redu"
        case .en: return "OK"
        case .de: return "OK"
        case .tr: return "Tamam"
        case .fr: return "OK"
        case .ar: return "حسناً"
        }
    }

    static func cityFieldLabel(in language: AppLanguage) -> String {
        switch language {
        case .bs: return "Grad:"
        case .en: return "City:"
        case .de: return "Stadt:"
        case .tr: return "Şehir:"
        case .fr: return "Ville :"
        case .ar: return "المدينة:"
        }
    }

    static func countryFieldLabel(in language: AppLanguage) -> String {
        switch language {
        case .bs: return "Država:"
        case .en: return "Country:"
        case .de: return "Land:"
        case .tr: return "Ülke:"
        case .fr: return "Pays :"
        case .ar: return "الدولة:"
        }
    }

    static func methodFieldLabel(in language: AppLanguage) -> String {
        switch language {
        case .bs: return "Metoda:"
        case .en: return "Method:"
        case .de: return "Methode:"
        case .tr: return "Yöntem:"
        case .fr: return "Méthode :"
        case .ar: return "الطريقة:"
        }
    }

    static func cityPlaceholder(in language: AppLanguage) -> String {
        switch language {
        case .bs: return "npr. Vienna, Berlin, Tokyo"
        case .en: return "e.g. London, New York, Tokyo"
        case .de: return "z. B. Berlin, Wien, Zürich"
        case .tr: return "örn. Istanbul, Ankara, Berlin"
        case .fr: return "ex. Paris, Lyon, Bruxelles"
        case .ar: return "مثال: Mecca, Riyadh, Cairo"
        }
    }

    static func countryPlaceholder(in language: AppLanguage) -> String {
        switch language {
        case .bs: return "npr. Austria, Germany, Japan"
        case .en: return "e.g. United Kingdom, USA, Japan"
        case .de: return "z. B. Germany, Austria, Switzerland"
        case .tr: return "örn. Turkey, Germany"
        case .fr: return "ex. France, Belgium"
        case .ar: return "مثال: Saudi Arabia, Egypt"
        }
    }

    static func missingInputTitle(in language: AppLanguage) -> String {
        switch language {
        case .bs: return "Nedostaju podaci"
        case .en: return "Missing Information"
        case .de: return "Fehlende Angaben"
        case .tr: return "Eksik Bilgi"
        case .fr: return "Informations manquantes"
        case .ar: return "بيانات ناقصة"
        }
    }

    static func missingInputMessage(in language: AppLanguage) -> String {
        switch language {
        case .bs: return "Molimo unesite i naziv grada i naziv države (npr. Grad: London, Država: United Kingdom)."
        case .en: return "Please enter both city and country (e.g. City: London, Country: United Kingdom)."
        case .de: return "Bitte geben Sie sowohl Stadt als auch Land ein (z. B. Stadt: Berlin, Land: Germany)."
        case .tr: return "Lütfen hem şehir hem de ülke adını girin (örn. Şehir: Istanbul, Ülke: Turkey)."
        case .fr: return "Veuillez saisir la ville et le pays (ex. Ville : Paris, Pays : France)."
        case .ar: return "يرجى إدخال اسم المدينة والدولة معاً (مثال: Mecca, Saudi Arabia)."
        }
    }

    static func loadLocationErrorTitle(in language: AppLanguage) -> String {
        switch language {
        case .bs: return "Nije moguće učitati lokaciju"
        case .en: return "Unable to Load Location"
        case .de: return "Standort konnte nicht geladen werden"
        case .tr: return "Konum Yüklenemedi"
        case .fr: return "Impossible de charger le lieu"
        case .ar: return "تعذّر تحميل الموقع"
        }
    }

    // MARK: - Notifikacije

    static func alarmNotificationTitle(
        expiringPrayer: VakatType,
        minutesBefore: Int,
        in language: AppLanguage
    ) -> String {
        let name = notificationVakatName(expiringPrayer, in: language)
        switch language {
        case .bs: return "🕌 \(name) ističe za \(minutesBefore) min"
        case .en: return "🕌 \(name) ends in \(minutesBefore) min"
        case .de: return "🕌 \(name) endet in \(minutesBefore) Min."
        case .tr: return "🕌 \(name) vakti \(minutesBefore) dk sonra bitiyor"
        case .fr: return "🕌 \(name) se termine dans \(minutesBefore) min"
        case .ar: return "🕌 ينتهي وقت \(name) بعد \(minutesBefore) د"
        }
    }

    static func alarmNotificationBody(
        boundaryVakat: VakatType,
        locationName: String,
        boundaryTimeFormatted: String,
        in language: AppLanguage
    ) -> String {
        let boundaryName = fullVakatName(boundaryVakat, in: language)
        switch language {
        case .bs: return "\(boundaryName) (\(locationName)) nastupa u \(boundaryTimeFormatted)."
        case .en: return "\(boundaryName) (\(locationName)) starts at \(boundaryTimeFormatted)."
        case .de: return "\(boundaryName) (\(locationName)) beginnt um \(boundaryTimeFormatted)."
        case .tr: return "\(boundaryName) (\(locationName)) saat \(boundaryTimeFormatted) itibarıyla giriyor."
        case .fr: return "\(boundaryName) (\(locationName)) commence à \(boundaryTimeFormatted)."
        case .ar: return "\(boundaryName) (\(locationName)) يحين الساعة \(boundaryTimeFormatted)."
        }
    }

    static func testNotificationTitle(in language: AppLanguage) -> String {
        switch language {
        case .bs: return "🕌 Vaktija — Testna obavijest"
        case .en: return "🕌 Vaktija — Test Notification"
        case .de: return "🕌 Vaktija — Test-Benachrichtigung"
        case .tr: return "🕌 Vaktija — Test Bildirimi"
        case .fr: return "🕌 Vaktija — Notification de test"
        case .ar: return "🕌 Vaktija — إشعار تجريبي"
        }
    }

    static func testNotificationBody(cityName: String, in language: AppLanguage) -> String {
        switch language {
        case .bs: return "Obavijesti su aktivne za \(cityName)."
        case .en: return "Notifications are active for \(cityName)."
        case .de: return "Benachrichtigungen sind aktiv für \(cityName)."
        case .tr: return "\(cityName) için bildirimler aktif."
        case .fr: return "Les notifications sont actives pour \(cityName)."
        case .ar: return "الإشعارات مفعّلة لـ \(cityName)."
        }
    }

    // MARK: - Podsjetnik prije nastupa namaza

    static func prePrayerReminderMenuTitle(
        option: PrePrayerReminderOption,
        in language: AppLanguage
    ) -> String {
        let value = prePrayerOptionLabel(option, in: language)
        switch language {
        case .bs: return "Podsjetnik prije namaza: \(value)"
        case .en: return "Pre-Prayer Reminder: \(value)"
        case .de: return "Erinnerung vor dem Gebet: \(value)"
        case .tr: return "Vakit Öncesi Hatırlatma: \(value)"
        case .fr: return "Rappel avant la prière : \(value)"
        case .ar: return "تذكير قبل الصلاة: \(value)"
        }
    }

    static func prePrayerOptionLabel(
        _ option: PrePrayerReminderOption,
        in language: AppLanguage
    ) -> String {
        guard let mins = option.minutes else {
            switch language {
            case .bs: return "Isključeno"
            case .en: return "Off"
            case .de: return "Aus"
            case .tr: return "Kapalı"
            case .fr: return "Désactivé"
            case .ar: return "متوقف"
            }
        }
        switch language {
        case .bs: return "\(mins) min prije"
        case .en: return "\(mins) min before"
        case .de: return "\(mins) Min. vorher"
        case .tr: return "\(mins) dk önce"
        case .fr: return "\(mins) min avant"
        case .ar: return "قبل \(mins) د"
        }
    }

    static func prePrayerNotificationTitle(
        vakat: VakatType,
        minutesBefore: Int,
        in language: AppLanguage
    ) -> String {
        if vakat == .izlazakSunca {
            // Poseban naglasak za izlazak sunca / kraj sabaha
            switch language {
            case .bs: return "🌅 Kraj sabaha (Izlazak sunca) za \(minutesBefore) min"
            case .en: return "🌅 End of Fajr (Sunrise) in \(minutesBefore) min"
            case .de: return "🌅 Ende von Fajr (Sonnenaufgang) in \(minutesBefore) Min."
            case .tr: return "🌅 Sabah Vakti Bitiyor (Güneş) — \(minutesBefore) dk"
            case .fr: return "🌅 Fin de Fajr (Lever du soleil) dans \(minutesBefore) min"
            case .ar: return "🌅 ينتهي وقت الفجر (الشروق) بعد \(minutesBefore) د"
            }
        }
        let name = notificationVakatName(vakat, in: language)
        switch language {
        case .bs: return "🕌 \(name) nastupa za \(minutesBefore) min"
        case .en: return "🕌 \(name) starts in \(minutesBefore) min"
        case .de: return "🕌 \(name) beginnt in \(minutesBefore) Min."
        case .tr: return "🕌 \(name) vaktine \(minutesBefore) dk kaldı"
        case .fr: return "🕌 \(name) commence dans \(minutesBefore) min"
        case .ar: return "🕌 يحين وقت \(name) بعد \(minutesBefore) د"
        }
    }

    static func prePrayerNotificationBody(
        vakat: VakatType,
        locationName: String,
        timeFormatted: String,
        in language: AppLanguage
    ) -> String {
        let fullName = fullVakatName(vakat, in: language)
        if vakat == .izlazakSunca {
            switch language {
            case .bs: return "\(fullName) (\(locationName)) nastupa u \(timeFormatted) — vrijeme sabaha uskoro ističe."
            case .en: return "\(fullName) (\(locationName)) is at \(timeFormatted) — Fajr prayer time is ending soon."
            case .de: return "\(fullName) (\(locationName)) ist um \(timeFormatted) — die Fajr-Gebetszeit endet bald."
            case .tr: return "\(fullName) (\(locationName)) saat \(timeFormatted) — sabah namazı vakti yakında çıkıyor."
            case .fr: return "\(fullName) (\(locationName)) à \(timeFormatted) — le temps de Fajr se termine bientôt."
            case .ar: return "\(fullName) (\(locationName)) الساعة \(timeFormatted) — وقت الفجر يوشك على الانتهاء."
            }
        }
        switch language {
        case .bs: return "\(fullName) (\(locationName)) nastupa u \(timeFormatted)."
        case .en: return "\(fullName) (\(locationName)) begins at \(timeFormatted)."
        case .de: return "\(fullName) (\(locationName)) beginnt um \(timeFormatted)."
        case .tr: return "\(fullName) (\(locationName)) saat \(timeFormatted) itibarıyla giriyor."
        case .fr: return "\(fullName) (\(locationName)) commence à \(timeFormatted)."
        case .ar: return "\(fullName) (\(locationName)) يحين الساعة \(timeFormatted)."
        }
    }

    // MARK: - Zvuk obavijesti

    static func notificationSoundMenuTitle(
        option: NotificationSoundOption,
        in language: AppLanguage
    ) -> String {
        let value = notificationSoundLabel(option, in: language)
        switch language {
        case .bs: return "Zvuk obavijesti: \(value)"
        case .en: return "Notification Sound: \(value)"
        case .de: return "Benachrichtigungston: \(value)"
        case .tr: return "Bildirim Sesi: \(value)"
        case .fr: return "Son des notifications : \(value)"
        case .ar: return "صوت الإشعارات: \(value)"
        }
    }

    static func notificationSoundLabel(
        _ option: NotificationSoundOption,
        in language: AppLanguage
    ) -> String {
        switch option {
        case .system:
            switch language {
            case .bs: return "Sistemski zvuk"
            case .en: return "System Sound"
            case .de: return "Systemton"
            case .tr: return "Sistem Sesi"
            case .fr: return "Son système"
            case .ar: return "صوت النظام"
            }
        case .gentle:
            switch language {
            case .bs: return "Blagi ton"
            case .en: return "Gentle Tone"
            case .de: return "Sanfter Ton"
            case .tr: return "Yumuşak Ton"
            case .fr: return "Ton doux"
            case .ar: return "نغمة هادئة"
            }
        case .chime:
            switch language {
            case .bs: return "Zvono (Glass)"
            case .en: return "Chime (Glass)"
            case .de: return "Klang (Glass)"
            case .tr: return "Çan Sesi (Glass)"
            case .fr: return "Carillon (Glass)"
            case .ar: return "رنين لطيف (Glass)"
            }
        case .silent:
            switch language {
            case .bs: return "Tihi režim (bez zvuka)"
            case .en: return "Silent (No Sound)"
            case .de: return "Lautlos (kein Ton)"
            case .tr: return "Sessiz Mod (Ses Yok)"
            case .fr: return "Silencieux (sans son)"
            case .ar: return "وضع صامت (بدون صوت)"
            }
        }
    }

    // MARK: - Džuma (petak), Ramazan (Sehur / Iftar) i Kibla

    static func jumuahBanner(dhuhrTime: String, in language: AppLanguage) -> String {
        switch language {
        case .bs: return "Džuma-namaz (petak) • Podne u \(dhuhrTime)"
        case .en: return "Jumu'ah (Friday) • Dhuhr at \(dhuhrTime)"
        case .de: return "Dschumu'a (Freitag) • Dhuhr um \(dhuhrTime)"
        case .tr: return "Cuma Namazı • Öğle \(dhuhrTime)"
        case .fr: return "Jumu'ah (Vendredi) • Dhuhr à \(dhuhrTime)"
        case .ar: return "صلاة الجمعة • الظهر الساعة \(dhuhrTime)"
        }
    }

    static func ramadanBeforeSuhoor(
        suhoorTime: String,
        remainingSeconds: TimeInterval,
        iftarTime: String,
        in language: AppLanguage
    ) -> String {
        let dur = formatDuration(remainingSeconds, in: language)
        switch language {
        case .bs: return "Ramazan • Sehur do \(suhoorTime) (za \(dur)) • Iftar u \(iftarTime)"
        case .en: return "Ramadan • Suhoor until \(suhoorTime) (in \(dur)) • Iftar at \(iftarTime)"
        case .de: return "Ramadan • Sahūr bis \(suhoorTime) (in \(dur)) • Iftār um \(iftarTime)"
        case .tr: return "Ramazan • Sahur \(suhoorTime) (\(dur)) • İftar \(iftarTime)"
        case .fr: return "Ramadan • Souhour jusqu'à \(suhoorTime) (dans \(dur)) • Iftar à \(iftarTime)"
        case .ar: return "رمضان • السحور حتى \(suhoorTime) (بعد \(dur)) • الإفطار \(iftarTime)"
        }
    }

    static func ramadanBeforeIftar(
        iftarTime: String,
        remainingSeconds: TimeInterval,
        suhoorTime: String,
        in language: AppLanguage
    ) -> String {
        let dur = formatDuration(remainingSeconds, in: language)
        switch language {
        case .bs: return "Ramazan • Iftar u \(iftarTime) (za \(dur)) • Sehur \(suhoorTime)"
        case .en: return "Ramadan • Iftar at \(iftarTime) (in \(dur)) • Suhoor \(suhoorTime)"
        case .de: return "Ramadan • Iftār um \(iftarTime) (in \(dur)) • Sahūr \(suhoorTime)"
        case .tr: return "Ramazan • İftar \(iftarTime) (\(dur)) • Sahur \(suhoorTime)"
        case .fr: return "Ramadan • Iftar à \(iftarTime) (dans \(dur)) • Souhour \(suhoorTime)"
        case .ar: return "رمضان • الإفطار الساعة \(iftarTime) (بعد \(dur)) • السحور \(suhoorTime)"
        }
    }

    static func ramadanAfterIftar(
        nextSuhoorTime: String?,
        remainingSeconds: TimeInterval?,
        todayIftarTime: String,
        in language: AppLanguage
    ) -> String {
        if let nextSuhoor = nextSuhoorTime, let rem = remainingSeconds {
            let dur = formatDuration(rem, in: language)
            switch language {
            case .bs: return "Ramazan • Sljedeći sehur \(nextSuhoor) (za \(dur)) • Iftar bio \(todayIftarTime)"
            case .en: return "Ramadan • Next Suhoor \(nextSuhoor) (in \(dur)) • Iftar was \(todayIftarTime)"
            case .de: return "Ramadan • Nächster Sahūr \(nextSuhoor) (in \(dur)) • Iftār \(todayIftarTime)"
            case .tr: return "Ramazan • Sonraki Sahur \(nextSuhoor) (\(dur)) • İftar \(todayIftarTime)"
            case .fr: return "Ramadan • Prochain Souhour \(nextSuhoor) (dans \(dur)) • Iftar \(todayIftarTime)"
            case .ar: return "رمضان • السحور القادم \(nextSuhoor) (بعد \(dur)) • الإفطار \(todayIftarTime)"
            }
        }
        switch language {
        case .bs: return "Ramazan • Iftar je nastupio u \(todayIftarTime)"
        case .en: return "Ramadan • Iftar began at \(todayIftarTime)"
        case .de: return "Ramadan • Iftār war um \(todayIftarTime)"
        case .tr: return "Ramazan • İftar saati \(todayIftarTime)"
        case .fr: return "Ramadan • Iftar à \(todayIftarTime)"
        case .ar: return "رمضان • وقت الإفطار \(todayIftarTime)"
        }
    }

    static func qiblaLine(_ qibla: QiblaInfo, in language: AppLanguage) -> String {
        if qibla.isAtKaaba {
            switch language {
            case .bs: return "Kibla: Meka (Kaba)"
            case .en: return "Qibla: Makkah (Kaaba)"
            case .de: return "Qibla: Mekka (Kaaba)"
            case .tr: return "Kıble: Mekke (Kâbe)"
            case .fr: return "Qibla : La Mecque (Kaaba)"
            case .ar: return "القبلة: مكة المكرمة (الكعبة)"
            }
        }

        let dir = compassDirection(index: qibla.compassIndex, in: language)
        switch language {
        case .bs: return "Kibla: \(qibla.degrees)° \(dir)"
        case .en: return "Qibla: \(qibla.degrees)° \(dir)"
        case .de: return "Qibla: \(qibla.degrees)° \(dir)"
        case .tr: return "Kıble: \(qibla.degrees)° \(dir)"
        case .fr: return "Qibla : \(qibla.degrees)° \(dir)"
        case .ar: return "القبلة: \(qibla.degrees)° \(dir)"
        }
    }

    // MARK: - Prikaz u gornjoj traci (Menu Bar Display Mode)

    static func menuBarDisplayMenuTitle(
        mode: MenuBarDisplayMode,
        in language: AppLanguage
    ) -> String {
        let shortVal = menuBarDisplayShortLabel(mode, in: language)
        switch language {
        case .bs: return "Prikaz u traci: \(shortVal)"
        case .en: return "Menu Bar Display: \(shortVal)"
        case .de: return "Menüleiste: \(shortVal)"
        case .tr: return "Menü Çubuğu: \(shortVal)"
        case .fr: return "Barre des menus : \(shortVal)"
        case .ar: return "العرض في الشريط: \(shortVal)"
        }
    }

    static func menuBarDisplayOptionLabel(
        _ mode: MenuBarDisplayMode,
        in language: AppLanguage
    ) -> String {
        switch mode {
        case .iconAndCountdown:
            switch language {
            case .bs: return "Ikonica + kratko odbrojavanje (preporučeno za notch)"
            case .en: return "Icon + Short Countdown (Notch-Friendly)"
            case .de: return "Symbol + Kurzer Countdown (Notch-freundlich)"
            case .tr: return "Simge + Kısa Geri Sayım (Çentik uyumlu)"
            case .fr: return "Icône + Compte à rebours court (compact)"
            case .ar: return "أيقونة + عداد مختصر (مناسب للنوتش)"
            }
        case .iconOnly:
            switch language {
            case .bs: return "Samo ikonica (najkompaktnije)"
            case .en: return "Icon Only (Most Compact)"
            case .de: return "Nur Symbol (am kompaktesten)"
            case .tr: return "Sadece Simge (en kompakt)"
            case .fr: return "Icône uniquement (le plus compact)"
            case .ar: return "أيقونة فقط (الأكثر اختصاراً)"
            }
        case .iconAndFullText:
            switch language {
            case .bs: return "Ikonica + puni naziv i odbrojavanje"
            case .en: return "Icon + Full Name & Countdown"
            case .de: return "Symbol + Gebetsname & Countdown"
            case .tr: return "Simge + Vakit Adı ve Geri Sayım"
            case .fr: return "Icône + Nom complet et décompte"
            case .ar: return "أيقونة + الاسم الكامل والعداد"
            }
        }
    }

    static func menuBarDisplayShortLabel(
        _ mode: MenuBarDisplayMode,
        in language: AppLanguage
    ) -> String {
        switch mode {
        case .iconAndCountdown:
            switch language {
            case .bs: return "Kratko"
            case .en: return "Compact"
            case .de: return "Kompakt"
            case .tr: return "Kısa"
            case .fr: return "Compact"
            case .ar: return "مختصر"
            }
        case .iconOnly:
            switch language {
            case .bs: return "Samo ikonica"
            case .en: return "Icon Only"
            case .de: return "Nur Symbol"
            case .tr: return "Sadece Simge"
            case .fr: return "Icône"
            case .ar: return "أيقونة فقط"
            }
        case .iconAndFullText:
            switch language {
            case .bs: return "Puni prikaz"
            case .en: return "Full"
            case .de: return "Vollständig"
            case .tr: return "Tam"
            case .fr: return "Complet"
            case .ar: return "كامل"
            }
        }
    }

    // MARK: - SwiftUI Popover oznake (Hero sekcija i donja traka)

    static func heroNextPrayerLabel(vakat: VakatType, timeString: String?, in language: AppLanguage) -> String {
        let name = shortVakatName(vakat, in: language)
        let suffix = timeString.map { " (\($0))" } ?? ""
        switch language {
        case .bs: return "Sljedeći namaz: \(name)\(suffix)"
        case .en: return "Next prayer: \(name)\(suffix)"
        case .de: return "Nächstes Gebet: \(name)\(suffix)"
        case .tr: return "Sonraki vakit: \(name)\(suffix)"
        case .fr: return "Prochaine prière : \(name)\(suffix)"
        case .ar: return "الصلاة القادمة: \(name)\(suffix)"
        }
    }

    static func nextBadgeLabel(in language: AppLanguage) -> String {
        switch language {
        case .bs: return "Sljedeći"
        case .en: return "Next"
        case .de: return "Nächstes"
        case .tr: return "Sonraki"
        case .fr: return "Suivant"
        case .ar: return "التالي"
        }
    }

    static func qiblaBadgeCompact(_ qibla: QiblaInfo, in language: AppLanguage) -> String {
        if qibla.isAtKaaba {
            switch language {
            case .bs: return "Meka"
            case .en: return "Makkah"
            case .de: return "Mekka"
            case .tr: return "Mekke"
            case .fr: return "La Mecque"
            case .ar: return "مكة"
            }
        }
        let dir = compassDirection(index: qibla.compassIndex, in: language)
        return "\(qibla.degrees)° \(dir)"
    }

    static func bottomLocationButton(in language: AppLanguage) -> String {
        switch language {
        case .bs: return "Lokacija"
        case .en: return "Location"
        case .de: return "Standort"
        case .tr: return "Konum"
        case .fr: return "Lieu"
        case .ar: return "الموقع"
        }
    }

    static func bottomSettingsButton(in language: AppLanguage) -> String {
        switch language {
        case .bs: return "Postavke"
        case .en: return "Settings"
        case .de: return "Optionen"
        case .tr: return "Ayarlar"
        case .fr: return "Réglages"
        case .ar: return "الإعدادات"
        }
    }

    static func compassDirection(index: Int, in language: AppLanguage) -> String {
        let safeIdx = max(0, min(7, index))
        switch language {
        case .bs: return ["S", "SI", "I", "JI", "J", "JZ", "Z", "SZ"][safeIdx]
        case .en: return ["N", "NE", "E", "SE", "S", "SW", "W", "NW"][safeIdx]
        case .de: return ["N", "NO", "O", "SO", "S", "SW", "W", "NW"][safeIdx]
        case .tr: return ["K", "KD", "D", "GD", "G", "GB", "B", "KB"][safeIdx]
        case .fr: return ["N", "NE", "E", "SE", "S", "SO", "O", "NO"][safeIdx]
        case .ar: return ["ش", "ش.ق", "ق", "ج.ق", "ج", "ج.غ", "غ", "ش.غ"][safeIdx]
        }
    }
}
