import Foundation

/// Informacija o sljedećem vaktu za odbrojavanje u gornjoj sistemskoj traci.
struct NextVakatInfo: Sendable {
    let vakat: VakatType
    let targetDate: Date
    let isTomorrow: Bool
    let remainingSeconds: TimeInterval

    func formattedCountdown(in language: AppLanguage) -> String {
        LocalizationManager.formatDuration(remainingSeconds, in: language)
    }

    /// Formatira preostalo vrijeme u realnom vremenu kao "HH:MM:SS" (npr. "08:12:45").
    var formattedHHMMSS: String {
        let totalSeconds = max(0, Int(remainingSeconds.rounded(.down)))
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        let seconds = totalSeconds % 60
        return String(format: "%02d:%02d:%02d", hours, minutes, seconds)
    }

    /// Tekst za gornju sistemsku traku prilagođen odabranom režimu prikaza i jeziku.
    func menuBarTitle(mode: MenuBarDisplayMode, in language: AppLanguage) -> String {
        switch mode {
        case .iconOnly:
            return ""
        case .iconAndCountdown:
            return " \(formattedCountdown(in: language))"
        case .iconAndFullText:
            return " \(LocalizationManager.menuBarCountdown(vakat: vakat, remainingSeconds: remainingSeconds, in: language))"
        }
    }

    /// Puni tekst za tooltip na hoveru (uvijek prikazuje puni naziv vakta i odbrojavanje).
    func fullTooltipDescription(in language: AppLanguage) -> String {
        LocalizationManager.menuBarCountdown(vakat: vakat, remainingSeconds: remainingSeconds, in: language)
    }
}

/// Informacija o trenutno aktivnom namaskom vremenu i trenutku njegovog isteka.
struct ActivePrayerInfo: Sendable {
    let prayer: VakatType
    let expirationBoundary: VakatType
    let expirationDate: Date?
}

/// Vrsta alarma: prije isteka trenutnog namaza (30m/15m) ili korisnički podsjetnik prije nastupa vakta.
enum PrayerAlarmKind: Sendable {
    case expiration(expiringPrayer: VakatType, boundaryVakat: VakatType)
    case prePrayer(vakat: VakatType)
}

/// Jedan konkretan alarm (za istek namaza ili podsjetnik prije nastupa).
struct PrayerAlarm: Identifiable, Sendable {
    /// Stabilan jedinstveni ID za zaštitu od dupliranja.
    let id: String
    let kind: PrayerAlarmKind
    let minutesBefore: Int
    let triggerDate: Date
    let targetTimeFormatted: String
    let locationName: String

    func notificationTitle(in language: AppLanguage) -> String {
        switch kind {
        case .expiration(let expiringPrayer, _):
            return LocalizationManager.alarmNotificationTitle(
                expiringPrayer: expiringPrayer,
                minutesBefore: minutesBefore,
                in: language
            )
        case .prePrayer(let vakat):
            return LocalizationManager.prePrayerNotificationTitle(
                vakat: vakat,
                minutesBefore: minutesBefore,
                in: language
            )
        }
    }

    func notificationBody(in language: AppLanguage) -> String {
        switch kind {
        case .expiration(_, let boundaryVakat):
            return LocalizationManager.alarmNotificationBody(
                boundaryVakat: boundaryVakat,
                locationName: locationName,
                boundaryTimeFormatted: targetTimeFormatted,
                in: language
            )
        case .prePrayer(let vakat):
            return LocalizationManager.prePrayerNotificationBody(
                vakat: vakat,
                locationName: locationName,
                timeFormatted: targetTimeFormatted,
                in: language
            )
        }
    }
}

/// Čista domenska logika za izračun odbrojavanja, aktivnog vakta i alarma.
struct PrayerScheduleEngine {
    static let expirationAlarmOffsetsMinutes: [Int] = [30, 15]

    /// Pet namaskih vremena i njihove tačne granice isteka:
    /// - Sabah ističe izlaskom sunca
    /// - Podne ističe nastupom ikindije
    /// - Ikindija ističe nastupom akšama
    /// - Akšam ističe nastupom jacije
    /// - Jacija ističe nastupom zore (sabaha)
    private static let prayerExpirations: [(prayer: VakatType, boundary: VakatType)] = [
        (.jacija, .zora),
        (.zora, .izlazakSunca),
        (.podne, .ikindija),
        (.ikindija, .aksam),
        (.aksam, .jacija)
    ]

    /// Vraća sljedeći vakat i preostalo vrijeme u sekundama.
    static func nextVakat(
        now: Date,
        today: DaySchedule,
        tomorrow: DaySchedule?
    ) -> NextVakatInfo? {
        for vakat in VakatType.allCases {
            if let date = today.date(for: vakat), date > now {
                return NextVakatInfo(
                    vakat: vakat,
                    targetDate: date,
                    isTomorrow: false,
                    remainingSeconds: date.timeIntervalSince(now)
                )
            }
        }

        if let tomorrow = tomorrow,
           let nextZora = tomorrow.date(for: .zora),
           nextZora > now {
            return NextVakatInfo(
                vakat: .zora,
                targetDate: nextZora,
                isTomorrow: true,
                remainingSeconds: nextZora.timeIntervalSince(now)
            )
        }

        return nil
    }

    /// Vraća trenutno aktivni namaz (ili `nil` u periodu između izlaska sunca i podneva).
    static func activePrayer(
        now: Date,
        today: DaySchedule,
        tomorrow: DaySchedule?
    ) -> ActivePrayerInfo? {
        guard let zora = today.date(for: .zora),
              let izlazak = today.date(for: .izlazakSunca),
              let podne = today.date(for: .podne),
              let ikindija = today.date(for: .ikindija),
              let aksam = today.date(for: .aksam),
              let jacija = today.date(for: .jacija) else {
            return nil
        }

        if now < zora {
            return ActivePrayerInfo(prayer: .jacija, expirationBoundary: .zora, expirationDate: zora)
        } else if now < izlazak {
            return ActivePrayerInfo(prayer: .zora, expirationBoundary: .izlazakSunca, expirationDate: izlazak)
        } else if now < podne {
            return nil
        } else if now < ikindija {
            return ActivePrayerInfo(prayer: .podne, expirationBoundary: .ikindija, expirationDate: ikindija)
        } else if now < aksam {
            return ActivePrayerInfo(prayer: .ikindija, expirationBoundary: .aksam, expirationDate: aksam)
        } else if now < jacija {
            return ActivePrayerInfo(prayer: .aksam, expirationBoundary: .jacija, expirationDate: jacija)
        } else {
            let nextZora = tomorrow?.date(for: .zora)
            return ActivePrayerInfo(prayer: .jacija, expirationBoundary: .zora, expirationDate: nextZora)
        }
    }

    /// Izračunava udio (0.0 ... 1.0) proteklog vremena između prethodnog i sljedećeg vakta za progress-traku.
    static func intervalProgress(
        now: Date,
        today: DaySchedule,
        tomorrow: DaySchedule?,
        yesterday: DaySchedule?
    ) -> Double {
        guard let next = nextVakat(now: now, today: today, tomorrow: tomorrow) else {
            return 0.0
        }

        let previousDate: Date
        if next.isTomorrow {
            // Nakon današnje jacije do sutrašnje zore
            previousDate = today.date(for: .jacija) ?? next.targetDate.addingTimeInterval(-8 * 3600)
        } else if next.vakat == .zora {
            // Između ponoći i današnje zore (prethodni vakat je jučerašnja jacija)
            previousDate = yesterday?.date(for: .jacija) ?? next.targetDate.addingTimeInterval(-8 * 3600)
        } else if let prevVakat = VakatType(rawValue: next.vakat.rawValue - 1),
                  let prev = today.date(for: prevVakat) {
            previousDate = prev
        } else {
            previousDate = next.targetDate.addingTimeInterval(-3 * 3600)
        }

        let total = next.targetDate.timeIntervalSince(previousDate)
        guard total > 0 else { return 0.0 }
        let elapsed = now.timeIntervalSince(previousDate)
        return min(1.0, max(0.0, elapsed / total))
    }

    /// Generiše sve buduće alarme za danas i sutra:
    /// 1) Alarmi prije isteka aktivnog namaza (30 min i 15 min) — kada je `includeExpirationAlarms == true`.
    /// 2) Korisnički podsjetnici prije nastupa vakta (npr. 10 min ili 15 min prije svakog od 6 vremena,
    ///    sa posebnim naglaskom na izlazak sunca / kraj sabaha) — bez dupliranja u istoj minuti.
    static func upcomingAlarms(
        now: Date,
        today: DaySchedule,
        tomorrow: DaySchedule?,
        includeExpirationAlarms: Bool,
        prePrayerReminder: PrePrayerReminderOption
    ) -> [PrayerAlarm] {
        var result: [PrayerAlarm] = []
        var scheduledKeys: Set<String> = []
        let days = [today, tomorrow].compactMap { $0 }

        if includeExpirationAlarms {
            for day in days {
                let dayCalendar = day.scheduleCalendar
                for entry in prayerExpirations {
                    guard let boundaryDate = day.date(for: entry.boundary, calendar: dayCalendar) else {
                        continue
                    }
                    let formattedBoundary = day.formattedTime(for: entry.boundary)

                    for offset in expirationAlarmOffsetsMinutes {
                        guard let triggerDate = dayCalendar.date(
                            byAdding: .minute,
                            value: -offset,
                            to: boundaryDate
                        ), triggerDate > now else {
                            continue
                        }

                        let dedupeSlot = "\(day.dateKey)|\(entry.boundary.rawValue)|\(offset)"
                        scheduledKeys.insert(dedupeSlot)

                        let id = "vaktija-\(day.locationKey)-\(day.dateKey)-\(entry.prayer.identifierKey)-\(offset)"
                        result.append(
                            PrayerAlarm(
                                id: id,
                                kind: .expiration(expiringPrayer: entry.prayer, boundaryVakat: entry.boundary),
                                minutesBefore: offset,
                                triggerDate: triggerDate,
                                targetTimeFormatted: formattedBoundary,
                                locationName: day.locationName
                            )
                        )
                    }
                }
            }
        }

        if let preMinutes = prePrayerReminder.minutes {
            for day in days {
                let dayCalendar = day.scheduleCalendar
                for vakat in VakatType.allCases {
                    guard let targetDate = day.date(for: vakat, calendar: dayCalendar) else {
                        continue
                    }
                    let dedupeSlot = "\(day.dateKey)|\(vakat.rawValue)|\(preMinutes)"
                    // Ako je već zakazan alarm isteka za istu granicu i istu minutu, spriječi duplu obavijest
                    if scheduledKeys.contains(dedupeSlot) {
                        continue
                    }

                    guard let triggerDate = dayCalendar.date(
                        byAdding: .minute,
                        value: -preMinutes,
                        to: targetDate
                    ), triggerDate > now else {
                        continue
                    }

                    let formattedTarget = day.formattedTime(for: vakat)
                    let id = "vaktija-pre-\(day.locationKey)-\(day.dateKey)-\(vakat.identifierKey)-\(preMinutes)"
                    result.append(
                        PrayerAlarm(
                            id: id,
                            kind: .prePrayer(vakat: vakat),
                            minutesBefore: preMinutes,
                            triggerDate: triggerDate,
                            targetTimeFormatted: formattedTarget,
                            locationName: day.locationName
                        )
                    )
                }
            }
        }

        return result.sorted { $0.triggerDate < $1.triggerDate }
    }
}
