import AppKit
import Foundation
import ServiceManagement
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private var statusItem: NSStatusItem?
    private let popover = NSPopover()
    private let popoverViewModel = VaktijaPopoverViewModel()
    private var hostingController: NSHostingController<VaktijaPopoverView>?

    private let vaktijaAPI = VaktijaAPIService()
    private let alAdhanAPI = AlAdhanAPIService()
    private let autoLocationService = AutoLocationService()
    private let cache = CacheManager()
    private lazy var notifications = NotificationManager(cacheManager: cache)

    private var vaktijaCities: [City] = []
    private var yesterdaySchedule: DaySchedule?
    private var todaySchedule: DaySchedule?
    private var tomorrowSchedule: DaySchedule?
    private var activeTimeZoneIdentifier: String?
    private var lastLoadedDateKey: String = ""

    private var isRefreshing: Bool = false
    private var isOfflineMode: Bool = false
    private var lastSyncDate: Date?
    private var lastErrorMessage: String?

    private var tickTimer: Timer?
    private var popoverTickTimer: Timer?
    private var midnightTimer: Timer?
    private var refreshTask: Task<Void, Never>?
    private var autoLocationTask: Task<Void, Never>?

    private var workspaceObservers: [NSObjectProtocol] = []
    private var defaultCenterObservers: [NSObjectProtocol] = []
    private var globalClickMonitor: Any?
    private var localKeyMonitor: Any?
    private var isPresentingContextMenu: Bool = false
    private var lastPopoverCloseTime: Date = .distantPast

    private let bosnianLocale = Locale(identifier: "bs_BA")

    // MARK: - Životni ciklus aplikacije

    func applicationDidFinishLaunching(_ notification: Notification) {
        vaktijaCities = cache.loadLocations()

        setupPopover()
        setupStatusItem()
        registerSystemObservers()

        let now = Date()
        loadFromCache(for: now)
        lastLoadedDateKey = dateKey(for: now, calendar: activeLocationCalendar())
        updateUI(now: now)
        rescheduleNotifications(now: now)

        startTickTimer()
        scheduleMidnightTimer()

        if cache.autoLocationEnabled {
            detectAndApplyAutoLocation(forceRefreshData: false, alertOnFailure: false)
        } else {
            refreshData(forceNetwork: false)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        tickTimer?.invalidate()
        popoverTickTimer?.invalidate()
        midnightTimer?.invalidate()
        refreshTask?.cancel()
        autoLocationTask?.cancel()
        removePopoverEventMonitors()
        for observer in workspaceObservers {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
        workspaceObservers.removeAll()
        for observer in defaultCenterObservers {
            NotificationCenter.default.removeObserver(observer)
        }
        defaultCenterObservers.removeAll()
    }

    // MARK: - Podešavanje NSPopover-a i gornje sistemske trake

    private func setupPopover() {
        popoverViewModel.onOpenQiblaFinder = { [weak self] in
            self?.openQiblaFinder()
        }
        popoverViewModel.onOpenLocationMenu = { [weak self] in
            self?.presentLocationMenuFromPopover()
        }
        popoverViewModel.onOpenSettingsMenu = { [weak self] in
            self?.presentSettingsMenuFromPopover()
        }
        popoverViewModel.onRefresh = { [weak self] in
            self?.manualRefresh()
        }
        popoverViewModel.onQuit = { [weak self] in
            self?.quitApp()
        }

        let controller = NSHostingController(rootView: VaktijaPopoverView(viewModel: popoverViewModel))
        if #available(macOS 13.0, *) {
            controller.sizingOptions = .preferredContentSize
        }
        hostingController = controller

        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self
        popover.contentViewController = controller
    }

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem = item
        if let button = item.button {
            button.image = makeStatusBarIcon()
            button.imagePosition = .imageLeading
            button.imageHugsTitle = true
            button.font = NSFont.monospacedDigitSystemFont(ofSize: 12.5, weight: .medium)
            button.title = cache.menuBarDisplayMode == .iconOnly
                ? ""
                : " \(LocalizationManager.loadingTitle(in: activeLanguage()))"
            button.action = #selector(handleStatusBarClick(_:))
            button.target = self
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
    }

    @objc private func handleStatusBarClick(_ sender: Any?) {
        if let event = NSApp.currentEvent, event.type == .rightMouseUp {
            if popover.isShown {
                closePopover()
            }
            if let button = statusItem?.button {
                let menu = buildSettingsMenu(now: Date(), includeQuitAndRefresh: true)
                menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.height + 4), in: button)
            }
            return
        }

        togglePopover()
    }

    private func togglePopover() {
        if popover.isShown {
            closePopover()
        } else if Date().timeIntervalSince(lastPopoverCloseTime) > 0.2 {
            openPopover()
        }
    }

    private func openPopover() {
        guard let button = statusItem?.button else { return }

        let now = Date()
        updateUI(now: now)
        updatePopoverSize()

        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()

        startPopoverTickTimer()
        installPopoverEventMonitors()
    }

    private func closePopover() {
        popover.performClose(nil)
    }

    private func updatePopoverSize() {
        guard let controller = hostingController else { return }
        let fitting = controller.view.fittingSize
        if fitting.width > 0 && fitting.height > 0 {
            popover.contentSize = NSSize(width: 356, height: fitting.height)
        }
    }

    // MARK: - NSPopoverDelegate & zatvaranje na klik vani / Esc

    func popoverDidClose(_ notification: Notification) {
        lastPopoverCloseTime = Date()
        popoverTickTimer?.invalidate()
        popoverTickTimer = nil
        removePopoverEventMonitors()
    }

    private func installPopoverEventMonitors() {
        removePopoverEventMonitors()

        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown]
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self = self, self.popover.isShown, !self.isPresentingContextMenu else {
                    return
                }
                self.closePopover()
            }
        }

        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            // Esc (keyCode 53) zatvara popover
            if event.keyCode == 53, let self = self, self.popover.isShown {
                self.closePopover()
                return nil
            }
            return event
        }
    }

    private func removePopoverEventMonitors() {
        if let monitor = globalClickMonitor {
            NSEvent.removeMonitor(monitor)
            globalClickMonitor = nil
        }
        if let monitor = localKeyMonitor {
            NSEvent.removeMonitor(monitor)
            localKeyMonitor = nil
        }
    }

    private func presentLocationMenuFromPopover() {
        guard let contentView = popover.contentViewController?.view else { return }
        let menu = buildLocationSubmenu(current: currentLocation(), language: activeLanguage())
        popUpContextMenu(menu, in: contentView)
    }

    private func presentSettingsMenuFromPopover() {
        guard let contentView = popover.contentViewController?.view else { return }
        let menu = buildSettingsMenu(now: Date(), includeQuitAndRefresh: false)
        popUpContextMenu(menu, in: contentView)
    }

    private func popUpContextMenu(_ menu: NSMenu, in view: NSView) {
        isPresentingContextMenu = true
        defer { isPresentingContextMenu = false }

        let pointInView: NSPoint
        if let window = view.window {
            let screenPoint = NSEvent.mouseLocation
            let windowPoint = window.convertPoint(fromScreen: screenPoint)
            pointInView = view.convert(windowPoint, from: nil)
        } else {
            pointInView = NSPoint(x: 16, y: 24)
        }

        menu.popUp(positioning: nil, at: pointInView, in: view)
    }

    // MARK: - Nativne SF Symbols ikonice

    private func makeStatusBarIcon() -> NSImage? {
        let config = NSImage.SymbolConfiguration(pointSize: 13.5, weight: .medium)
        let image = NSImage(systemSymbolName: "moon.stars.fill", accessibilityDescription: "Vaktija")?
            .withSymbolConfiguration(config)
            ?? NSImage(systemSymbolName: "moon.fill", accessibilityDescription: "Vaktija")?
                .withSymbolConfiguration(config)
        image?.isTemplate = true
        return image
    }

    private func makeMenuSymbol(
        _ symbolName: String,
        pointSize: CGFloat = 13.0,
        weight: NSFont.Weight = .regular
    ) -> NSImage? {
        let config = NSImage.SymbolConfiguration(pointSize: pointSize, weight: weight)
        let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)?
            .withSymbolConfiguration(config)
        image?.isTemplate = true
        return image
    }

    private func vakatSymbolName(for vakat: VakatType, filled: Bool) -> String {
        switch vakat {
        case .zora: return filled ? "moon.stars.fill" : "moon.stars"
        case .izlazakSunca: return filled ? "sunrise.fill" : "sunrise"
        case .podne: return filled ? "sun.max.fill" : "sun.max"
        case .ikindija: return filled ? "sun.min.fill" : "sun.min"
        case .aksam: return filled ? "sunset.fill" : "sunset"
        case .jacija: return filled ? "moon.fill" : "moon"
        }
    }

    // MARK: - Sistemski posmatrači (buđenje računara, promjena dana i vremenske zone)

    private func registerSystemObservers() {
        let wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleSystemWake()
            }
        }
        workspaceObservers.append(wakeObserver)

        let dayObserver = NotificationCenter.default.addObserver(
            forName: .NSCalendarDayChanged,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleNewDay()
            }
        }
        defaultCenterObservers.append(dayObserver)

        let tzObserver = NotificationCenter.default.addObserver(
            forName: .NSSystemTimeZoneDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleSystemTimeZoneChange()
            }
        }
        defaultCenterObservers.append(tzObserver)
    }

    private func handleSystemTimeZoneChange() {
        let now = Date()
        loadFromCache(for: now)
        lastLoadedDateKey = dateKey(for: now, calendar: activeLocationCalendar())
        updateUI(now: now)
        rescheduleNotifications(now: now)
        scheduleMidnightTimer()

        if cache.autoLocationEnabled {
            detectAndApplyAutoLocation(forceRefreshData: false, alertOnFailure: false)
        }
    }

    private func handleSystemWake() {
        let now = Date()
        let currentKey = dateKey(for: now, calendar: activeLocationCalendar())
        if currentKey != lastLoadedDateKey {
            handleNewDay()
        } else {
            notifications.checkAndMarkPassedAlarms(now: now)
            updateUI(now: now)
            rescheduleNotifications(now: now)
            if isOfflineMode || todaySchedule == nil {
                refreshData(forceNetwork: false)
            }
        }
    }

    private func handleNewDay() {
        let now = Date()
        loadFromCache(for: now)
        lastLoadedDateKey = dateKey(for: now, calendar: activeLocationCalendar())
        updateUI(now: now)
        rescheduleNotifications(now: now)
        scheduleMidnightTimer()

        refreshData(forceNetwork: true)
    }

    // MARK: - Tajmeri (minimalna potrošnja CPU-a u pozadini, 1s samo dok je popover otvoren)

    private func startTickTimer() {
        tickTimer?.invalidate()
        let timer = Timer(timeInterval: 15.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleTick()
            }
        }
        timer.tolerance = 2.0
        RunLoop.main.add(timer, forMode: .common)
        tickTimer = timer
    }

    private func startPopoverTickTimer() {
        popoverTickTimer?.invalidate()
        let timer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self = self, self.popover.isShown else { return }
                let now = Date()
                let currentKey = self.dateKey(for: now, calendar: self.activeLocationCalendar())
                if currentKey != self.lastLoadedDateKey {
                    self.handleNewDay()
                    return
                }
                self.updateUI(now: now)
            }
        }
        timer.tolerance = 0.1
        RunLoop.main.add(timer, forMode: .common)
        popoverTickTimer = timer
    }

    private func handleTick() {
        let now = Date()
        let currentKey = dateKey(for: now, calendar: activeLocationCalendar())
        if currentKey != lastLoadedDateKey {
            handleNewDay()
            return
        }

        notifications.checkAndMarkPassedAlarms(now: now)
        updateStatusBarTitle(now: now)
        if popover.isShown {
            syncPopoverViewModel(now: now)
        }
    }

    private func scheduleMidnightTimer() {
        midnightTimer?.invalidate()

        let calendar = activeLocationCalendar()
        let now = Date()
        let startOfToday = calendar.startOfDay(for: now)
        guard let nextMidnight = calendar.date(byAdding: .day, value: 1, to: startOfToday) else {
            return
        }
        let fireDate = nextMidnight.addingTimeInterval(5)
        let interval = max(10, fireDate.timeIntervalSince(now))

        let timer = Timer(timeInterval: interval, repeats: false) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleNewDay()
            }
        }
        timer.tolerance = 2.0
        RunLoop.main.add(timer, forMode: .common)
        midnightTimer = timer
    }

    // MARK: - Trenutna lokacija, jezik i kalendar

    private func currentLocation() -> LocationSelection {
        let saved = cache.selectedLocation
        if case .vaktija(let cityId, _) = saved {
            let resolvedName = vaktijaCities.first(where: { $0.id == cityId })?.name
                ?? City.defaultCities.first(where: { $0.id == cityId })?.name
                ?? "Sarajevo"
            return .vaktija(cityId: cityId, cityName: resolvedName)
        }
        return saved
    }

    private func activeLanguage() -> AppLanguage {
        LocalizationManager.resolveLanguage(
            preference: cache.languagePreference,
            for: currentLocation()
        )
    }

    private func currentLocationKey() -> String {
        currentLocation().cacheKey(alAdhanMethod: cache.alAdhanMethod)
    }

    private func activeLocationCalendar() -> Calendar {
        var cal = Calendar(identifier: .gregorian)
        if let tzId = activeTimeZoneIdentifier ?? todaySchedule?.timeZoneIdentifier,
           let tz = TimeZone(identifier: tzId) {
            cal.timeZone = tz
        } else if currentLocation().isVaktija, let sarajevoTZ = TimeZone(identifier: "Europe/Sarajevo") {
            cal.timeZone = sarajevoTZ
        } else {
            cal.timeZone = TimeZone.current
        }
        return cal
    }

    // MARK: - Učitavanje keša i sinhronizacija sa API-jem

    private func loadFromCache(for now: Date) {
        let locationKey = currentLocationKey()
        var calendar = activeLocationCalendar()

        let probeComps = calendar.dateComponents([.year, .month], from: now)
        if let pYear = probeComps.year, let pMonth = probeComps.month,
           let probeCache = cache.loadMonth(locationKey: locationKey, year: pYear, month: pMonth) {
            if let tzId = probeCache.timeZoneIdentifier, let tz = TimeZone(identifier: tzId) {
                activeTimeZoneIdentifier = tzId
                calendar.timeZone = tz
            }
            lastSyncDate = probeCache.fetchedAt
        }

        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now) {
            yesterdaySchedule = cache.daySchedule(for: yesterday, locationKey: locationKey, calendar: calendar)
        } else {
            yesterdaySchedule = nil
        }

        todaySchedule = cache.daySchedule(for: now, locationKey: locationKey, calendar: calendar)

        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now) {
            tomorrowSchedule = cache.daySchedule(for: tomorrow, locationKey: locationKey, calendar: calendar)
        } else {
            tomorrowSchedule = nil
        }

        if let tzId = todaySchedule?.timeZoneIdentifier {
            activeTimeZoneIdentifier = tzId
        }
    }

    private func refreshData(forceNetwork: Bool, alertOnFailure: Bool = false) {
        refreshTask?.cancel()

        let location = currentLocation()
        let method = cache.alAdhanMethod
        let locationKey = location.cacheKey(alAdhanMethod: method)

        let now = Date()
        let calendar = activeLocationCalendar()
        let todayComps = calendar.dateComponents([.year, .month, .day], from: now)
        guard let year = todayComps.year, let month = todayComps.month, let day = todayComps.day else {
            return
        }

        let tomorrow = calendar.date(byAdding: .day, value: 1, to: now) ?? now
        let tomorrowComps = calendar.dateComponents([.year, .month, .day], from: tomorrow)
        let nextMonthDate = calendar.date(byAdding: .month, value: 1, to: now)
        let nextMonthComps = nextMonthDate.map { calendar.dateComponents([.year, .month], from: $0) }

        let shouldPrefetchNextMonth = (day >= 25) || (tomorrowComps.month != month)
        let hasCurrentMonth = cache.hasCompleteMonth(locationKey: locationKey, year: year, month: month)
        let hasNextMonth: Bool = {
            guard shouldPrefetchNextMonth,
                  let nmYear = nextMonthComps?.year,
                  let nmMonth = nextMonthComps?.month else {
                return true
            }
            return cache.hasCompleteMonth(locationKey: locationKey, year: nmYear, month: nmMonth)
        }()

        if !forceNetwork && hasCurrentMonth && hasNextMonth {
            isOfflineMode = false
            lastErrorMessage = nil
            loadFromCache(for: now)
            updateUI(now: now)
            rescheduleNotifications(now: now)
            return
        }

        isRefreshing = true
        updateUI(now: now)

        refreshTask = Task { [weak self] in
            guard let self = self else { return }
            defer {
                self.isRefreshing = false
                self.updateUI(now: Date())
            }

            do {
                switch location {
                case .vaktija(let cityId, let cityName):
                    try await self.syncVaktijaLocation(
                        cityId: cityId,
                        cityName: cityName,
                        year: year,
                        month: month,
                        day: day,
                        shouldPrefetchNextMonth: shouldPrefetchNextMonth,
                        nextMonthYear: nextMonthComps?.year,
                        nextMonthMonth: nextMonthComps?.month
                    )

                case .world(let city, let country):
                    try await self.syncWorldLocation(
                        city: city,
                        country: country,
                        method: method,
                        year: year,
                        month: month,
                        shouldPrefetchNextMonth: shouldPrefetchNextMonth,
                        nextMonthYear: nextMonthComps?.year,
                        nextMonthMonth: nextMonthComps?.month
                    )
                }

                self.cache.pruneOldMonthCaches()

                let updatedNow = Date()
                self.isOfflineMode = false
                self.lastErrorMessage = nil
                self.lastSyncDate = updatedNow
                self.loadFromCache(for: updatedNow)
                self.lastLoadedDateKey = self.dateKey(for: updatedNow, calendar: self.activeLocationCalendar())
                self.scheduleMidnightTimer()
                self.updateUI(now: updatedNow)
                self.rescheduleNotifications(now: updatedNow)
            } catch is CancellationError {
                return
            } catch {
                let updatedNow = Date()
                let lang = self.activeLanguage()
                let localizedErr = LocalizationManager.localizedAPIError(error, in: lang)
                self.isOfflineMode = true
                self.lastErrorMessage = localizedErr
                self.loadFromCache(for: updatedNow)
                self.updateUI(now: updatedNow)
                self.rescheduleNotifications(now: updatedNow)

                if alertOnFailure {
                    self.presentErrorAlert(
                        title: LocalizationManager.loadLocationErrorTitle(in: lang),
                        message: localizedErr
                    )
                }
            }
        }
    }

    private func syncVaktijaLocation(
        cityId: Int,
        cityName: String,
        year: Int,
        month: Int,
        day: Int,
        shouldPrefetchNextMonth: Bool,
        nextMonthYear: Int?,
        nextMonthMonth: Int?
    ) async throws {
        if todaySchedule == nil {
            let quickToday = try await vaktijaAPI.fetchDay(
                locationId: cityId,
                year: year,
                month: month,
                day: day,
                fallbackLocationName: cityName
            )
            cache.upsertDay(quickToday)
            todaySchedule = quickToday
            activeTimeZoneIdentifier = quickToday.timeZoneIdentifier
            updateUI(now: Date())
        }

        let currentMonthCache = try await vaktijaAPI.fetchMonth(
            locationId: cityId,
            year: year,
            month: month,
            fallbackLocationName: cityName
        )
        cache.saveMonth(currentMonthCache)
        activeTimeZoneIdentifier = currentMonthCache.timeZoneIdentifier

        if shouldPrefetchNextMonth, let nmYear = nextMonthYear, let nmMonth = nextMonthMonth {
            if let nextCache = try? await vaktijaAPI.fetchMonth(
                locationId: cityId,
                year: nmYear,
                month: nmMonth,
                fallbackLocationName: cityName
            ) {
                cache.saveMonth(nextCache)
            }
        }

        if let remoteCities = try? await vaktijaAPI.fetchLocations(), !remoteCities.isEmpty {
            vaktijaCities = remoteCities
            cache.saveLocations(remoteCities)
        }
    }

    private func syncWorldLocation(
        city: String,
        country: String,
        method: AlAdhanMethod,
        year: Int,
        month: Int,
        shouldPrefetchNextMonth: Bool,
        nextMonthYear: Int?,
        nextMonthMonth: Int?
    ) async throws {
        let currentMonthCache = try await alAdhanAPI.fetchMonth(
            city: city,
            country: country,
            year: year,
            month: month,
            method: method
        )
        cache.saveMonth(currentMonthCache)
        activeTimeZoneIdentifier = currentMonthCache.timeZoneIdentifier

        if let tzId = currentMonthCache.timeZoneIdentifier, let tz = TimeZone(identifier: tzId) {
            var remoteCal = Calendar(identifier: .gregorian)
            remoteCal.timeZone = tz
            let remoteNowComps = remoteCal.dateComponents([.year, .month, .day], from: Date())
            if let rYear = remoteNowComps.year, let rMonth = remoteNowComps.month,
               (rYear != year || rMonth != month) {
                if let remoteCurrentCache = try? await alAdhanAPI.fetchMonth(
                    city: city,
                    country: country,
                    year: rYear,
                    month: rMonth,
                    method: method
                ) {
                    cache.saveMonth(remoteCurrentCache)
                }
            }
        }

        if shouldPrefetchNextMonth, let nmYear = nextMonthYear, let nmMonth = nextMonthMonth {
            if let nextCache = try? await alAdhanAPI.fetchMonth(
                city: city,
                country: country,
                year: nmYear,
                month: nmMonth,
                method: method
            ) {
                cache.saveMonth(nextCache)
            }
        }
    }

    private func rescheduleNotifications(now: Date) {
        guard let today = todaySchedule else {
            return
        }
        let alarms = PrayerScheduleEngine.upcomingAlarms(
            now: now,
            today: today,
            tomorrow: tomorrowSchedule,
            includeExpirationAlarms: cache.notificationsEnabled,
            prePrayerReminder: cache.prePrayerReminder
        )
        notifications.scheduleAlarms(alarms, language: activeLanguage())
    }

    // MARK: - Ažuriranje korisničkog interfejsa (Menu Bar + SwiftUI Popover)

    private func updateUI(now: Date) {
        updateStatusBarTitle(now: now)
        syncPopoverViewModel(now: now)
        if popover.isShown {
            updatePopoverSize()
        }
    }

    private func updateStatusBarTitle(now: Date) {
        guard let button = statusItem?.button else { return }
        let lang = activeLanguage()
        let mode = cache.menuBarDisplayMode
        let location = currentLocation()

        button.image = makeStatusBarIcon()

        guard let today = todaySchedule else {
            let statusText = isRefreshing
                ? LocalizationManager.loadingTitle(in: lang)
                : LocalizationManager.offlineTitle(in: lang)
            if mode == .iconOnly {
                button.imagePosition = .imageOnly
                button.title = ""
            } else {
                button.imagePosition = .imageLeading
                button.title = " \(statusText)"
            }
            button.toolTip = "\(location.displayName) — \(statusText)"
            return
        }

        if let next = PrayerScheduleEngine.nextVakat(
            now: now,
            today: today,
            tomorrow: tomorrowSchedule
        ) {
            if mode == .iconOnly {
                button.imagePosition = .imageOnly
                button.title = ""
            } else {
                button.imagePosition = .imageLeading
                button.title = next.menuBarTitle(mode: mode, in: lang)
            }
            button.toolTip = "\(today.locationName) • \(next.fullTooltipDescription(in: lang))"
        } else {
            if mode == .iconOnly {
                button.imagePosition = .imageOnly
                button.title = ""
            } else {
                button.imagePosition = .imageLeading
                button.title = " \(location.shortDisplayName)"
            }
            button.toolTip = today.locationName
        }
    }

    private func syncPopoverViewModel(now: Date) {
        let location = currentLocation()
        let lang = activeLanguage()

        popoverViewModel.language = lang
        popoverViewModel.locationTitle = todaySchedule?.locationName ?? location.displayName
        popoverViewModel.isAutoLocationEnabled = cache.autoLocationEnabled
        popoverViewModel.isRefreshing = isRefreshing
        popoverViewModel.isOfflineMode = isOfflineMode

        // Datumi (gregorijanski + lokalizirani hidžretski)
        if let today = todaySchedule {
            popoverViewModel.gregorianDateText = formatScheduleDate(
                year: today.year,
                month: today.month,
                day: today.day,
                in: lang
            )
        } else {
            popoverViewModel.gregorianDateText = formatFallbackDate(now, in: lang)
        }

        let hijriComps: HijriDateComponents? = {
            if let today = todaySchedule {
                return today.resolvedHijriComponents
            }
            let cal = activeLocationCalendar()
            let comps = cal.dateComponents([.year, .month, .day], from: now)
            guard let y = comps.year, let m = comps.month, let d = comps.day else { return nil }
            return HijriCalendarHelper.hijriDate(year: y, month: m, day: d, timeZoneIdentifier: cal.timeZone.identifier)
        }()
        popoverViewModel.hijriDateText = hijriComps.map { HijriCalendarHelper.formatted($0, in: lang) }

        // Izvor
        switch location {
        case .vaktija:
            popoverViewModel.sourceText = LocalizationManager.sourceVaktija(in: lang)
        case .world:
            let methodText = todaySchedule?.methodName
                ?? LocalizationManager.methodDisplayName(cache.alAdhanMethod, in: lang)
            let tzId = todaySchedule?.timeZoneIdentifier ?? activeTimeZoneIdentifier
            popoverViewModel.sourceText = LocalizationManager.sourceAlAdhan(method: methodText, timeZone: tzId, in: lang)
        }

        // Kibla (klikabilna kapsula sa tooltipom za Qibla Finder)
        if let qibla = resolveQiblaInfo(for: location) {
            popoverViewModel.qiblaCompactText = LocalizationManager.qiblaBadgeCompact(qibla, in: lang)
            popoverViewModel.qiblaFullTooltip = LocalizationManager.qiblaOpenFinderTooltip(qibla, in: lang)
        } else {
            popoverViewModel.qiblaCompactText = nil
            popoverViewModel.qiblaFullTooltip = nil
        }

        // Džuma & Ramazan & Offline
        if let today = todaySchedule, today.isFriday {
            popoverViewModel.jumuahText = LocalizationManager.jumuahBanner(
                dhuhrTime: today.formattedTime(for: .podne),
                in: lang
            )
        } else {
            popoverViewModel.jumuahText = nil
        }

        if let today = todaySchedule, hijriComps?.isRamadan == true {
            popoverViewModel.ramadanText = buildRamadanLine(
                now: now,
                today: today,
                tomorrow: tomorrowSchedule,
                in: lang
            )
        } else {
            popoverViewModel.ramadanText = nil
        }

        if isOfflineMode {
            if todaySchedule != nil {
                popoverViewModel.offlineBannerText = LocalizationManager.offlineCacheBanner(in: lang)
            } else if let err = lastErrorMessage {
                popoverViewModel.offlineBannerText = err
            } else {
                popoverViewModel.offlineBannerText = LocalizationManager.noInternetNoCacheBanner(in: lang)
            }
        } else {
            popoverViewModel.offlineBannerText = nil
        }

        // Hero odbrojavanje + progress-traka + lista 6 namaza
        if let today = todaySchedule {
            let nextInfo = PrayerScheduleEngine.nextVakat(now: now, today: today, tomorrow: tomorrowSchedule)
            let activeInfo = PrayerScheduleEngine.activePrayer(now: now, today: today, tomorrow: tomorrowSchedule)

            if let next = nextInfo {
                let targetTimeStr = next.isTomorrow
                    ? tomorrowSchedule?.formattedTime(for: .zora)
                    : today.formattedTime(for: next.vakat)
                popoverViewModel.heroNextLabel = LocalizationManager.heroNextPrayerLabel(
                    vakat: next.vakat,
                    timeString: targetTimeStr,
                    in: lang
                )
                popoverViewModel.heroCountdownText = next.formattedHHMMSS
                popoverViewModel.heroProgress = PrayerScheduleEngine.intervalProgress(
                    now: now,
                    today: today,
                    tomorrow: tomorrowSchedule,
                    yesterday: yesterdaySchedule
                )
            } else {
                popoverViewModel.heroNextLabel = today.locationName
                popoverViewModel.heroCountdownText = "--:--:--"
                popoverViewModel.heroProgress = 0.0
            }

            if let active = activeInfo, let expDate = active.expirationDate {
                popoverViewModel.activePrayerFootnote = LocalizationManager.activePrayerStatus(
                    prayer: active.prayer,
                    remainingSeconds: expDate.timeIntervalSince(now),
                    in: lang
                )
            } else {
                popoverViewModel.activePrayerFootnote = nil
            }

            let nextTodayVakat: VakatType? = (nextInfo?.isTomorrow == false) ? nextInfo?.vakat : nil
            let activeTodayVakat: VakatType? = activeInfo?.prayer

            popoverViewModel.prayerRows = VakatType.allCases.map { vakat in
                let timeStr = today.formattedTime(for: vakat)
                let vakatDate = today.date(for: vakat)

                let rowState: PrayerRowVisualState
                if nextTodayVakat == vakat {
                    rowState = .next
                } else if activeTodayVakat == vakat, let vd = vakatDate, vd <= now {
                    rowState = .active
                } else if let vd = vakatDate, vd <= now {
                    rowState = .past
                } else {
                    rowState = .upcoming
                }

                let filled = (rowState == .next || rowState == .active)
                return PrayerRowViewModel(
                    id: vakat.rawValue,
                    vakat: vakat,
                    primaryName: LocalizationManager.primaryVakatName(vakat, in: lang),
                    secondaryName: LocalizationManager.secondaryVakatSubtitle(vakat, in: lang),
                    timeString: timeStr,
                    symbolName: vakatSymbolName(for: vakat, filled: filled),
                    state: rowState
                )
            }
            popoverViewModel.emptyStateMessage = nil
        } else {
            let sourceName = location.isVaktija ? "api.vaktija.ba" : "api.aladhan.com"
            popoverViewModel.heroNextLabel = isRefreshing
                ? LocalizationManager.fetchingFrom(source: sourceName, in: lang)
                : LocalizationManager.offlineTitle(in: lang)
            popoverViewModel.heroCountdownText = "--:--:--"
            popoverViewModel.heroProgress = 0.0
            popoverViewModel.activePrayerFootnote = nil
            popoverViewModel.prayerRows = []
            popoverViewModel.emptyStateMessage = isRefreshing
                ? LocalizationManager.fetchingFrom(source: sourceName, in: lang)
                : LocalizationManager.noDataHint(in: lang)
        }

        popoverViewModel.cacheStatusText = cacheStatusLine(now: now, in: lang)
    }

    // MARK: - Kontekstni meniji za dugmad Lokacija i Postavke u donjoj traci

    private func buildSettingsMenu(now: Date, includeQuitAndRefresh: Bool) -> NSMenu {
        let menu = NSMenu()
        let location = currentLocation()
        let lang = activeLanguage()

        // 1. Prikaz u gornjoj traci
        let displayModeItem = NSMenuItem(
            title: LocalizationManager.menuBarDisplayMenuTitle(
                mode: cache.menuBarDisplayMode,
                in: lang
            ),
            action: nil,
            keyEquivalent: ""
        )
        displayModeItem.image = makeMenuSymbol("menubar.rectangle")
        displayModeItem.submenu = buildMenuBarDisplaySubmenu(language: lang)
        menu.addItem(displayModeItem)

        // 2. Jezik / Language
        let languageMenuItem = NSMenuItem(
            title: LocalizationManager.languageMenuTitle(
                preference: cache.languagePreference,
                activeLanguage: lang
            ),
            action: nil,
            keyEquivalent: ""
        )
        languageMenuItem.image = makeMenuSymbol("globe")
        languageMenuItem.submenu = buildLanguageSubmenu(
            currentLocation: location,
            activeLanguage: lang
        )
        menu.addItem(languageMenuItem)

        // 3. Objedinjeni podmeni: Obavijesti i zvuk (alarmi + podsjetnik + zvuk + test)
        let notificationsItem = NSMenuItem(
            title: LocalizationManager.notificationsAndSoundMenuTitle(in: lang),
            action: nil,
            keyEquivalent: ""
        )
        notificationsItem.image = makeMenuSymbol(
            cache.notificationSound == .silent ? "bell.slash" : "bell.badge"
        )
        notificationsItem.submenu = buildNotificationsAndSoundSubmenu(language: lang)
        menu.addItem(notificationsItem)

        // 4. Pokreni pri prijavi (Launch at Login — SMAppService, macOS 13+)
        if #available(macOS 13.0, *) {
            let loginItem = NSMenuItem(
                title: LocalizationManager.launchAtLoginTitle(in: lang),
                action: #selector(toggleLaunchAtLogin),
                keyEquivalent: ""
            )
            loginItem.target = self
            loginItem.image = makeMenuSymbol("play.circle")
            loginItem.state = (SMAppService.mainApp.status == .enabled) ? .on : .off
            menu.addItem(loginItem)
        }

        menu.addItem(.separator())

        let sourceLine: String
        switch location {
        case .vaktija:
            sourceLine = LocalizationManager.sourceVaktija(in: lang)
        case .world:
            let methodText = todaySchedule?.methodName
                ?? LocalizationManager.methodDisplayName(cache.alAdhanMethod, in: lang)
            let tzId = todaySchedule?.timeZoneIdentifier ?? activeTimeZoneIdentifier
            sourceLine = LocalizationManager.sourceAlAdhan(method: methodText, timeZone: tzId, in: lang)
        }
        menu.addItem(makeInfoItem(sourceLine, bold: false, secondary: true, symbolName: "info.circle"))
        menu.addItem(makeInfoItem(cacheStatusLine(now: now, in: lang), bold: false, secondary: true, symbolName: "externaldrive"))

        if includeQuitAndRefresh {
            menu.addItem(.separator())

            let refreshItem = NSMenuItem(
                title: LocalizationManager.refreshNowTitle(isRefreshing: isRefreshing, in: lang),
                action: isRefreshing ? nil : #selector(manualRefresh),
                keyEquivalent: "r"
            )
            refreshItem.target = self
            refreshItem.image = makeMenuSymbol("arrow.clockwise")
            refreshItem.isEnabled = !isRefreshing
            menu.addItem(refreshItem)

            let quitItem = NSMenuItem(
                title: LocalizationManager.quitTitle(in: lang),
                action: #selector(quitApp),
                keyEquivalent: "q"
            )
            quitItem.target = self
            quitItem.image = makeMenuSymbol("power")
            menu.addItem(quitItem)
        }

        return menu
    }

    private func buildNotificationsAndSoundSubmenu(language: AppLanguage) -> NSMenu {
        let menu = NSMenu()

        let notifToggle = NSMenuItem(
            title: LocalizationManager.alarmsToggleTitle(in: language),
            action: #selector(toggleNotifications),
            keyEquivalent: ""
        )
        notifToggle.target = self
        notifToggle.image = makeMenuSymbol("bell.badge")
        notifToggle.state = cache.notificationsEnabled ? .on : .off
        menu.addItem(notifToggle)

        let preReminderItem = NSMenuItem(
            title: LocalizationManager.prePrayerReminderMenuTitle(
                option: cache.prePrayerReminder,
                in: language
            ),
            action: nil,
            keyEquivalent: ""
        )
        preReminderItem.image = makeMenuSymbol("timer")
        preReminderItem.submenu = buildPrePrayerReminderSubmenu(language: language)
        menu.addItem(preReminderItem)

        menu.addItem(.separator())

        let soundMenuItem = NSMenuItem(
            title: LocalizationManager.notificationSoundMenuTitle(
                option: cache.notificationSound,
                in: language
            ),
            action: nil,
            keyEquivalent: ""
        )
        soundMenuItem.image = makeMenuSymbol(cache.notificationSound == .silent ? "speaker.slash" : "speaker.wave.2")
        soundMenuItem.submenu = buildNotificationSoundSubmenu(language: language)
        menu.addItem(soundMenuItem)

        menu.addItem(.separator())

        let testNotifItem = NSMenuItem(
            title: LocalizationManager.sendTestNotificationTitle(in: language),
            action: #selector(sendTestNotification),
            keyEquivalent: ""
        )
        testNotifItem.target = self
        testNotifItem.image = makeMenuSymbol("paperplane")
        menu.addItem(testNotifItem)

        return menu
    }

    private func buildMenuBarDisplaySubmenu(language: AppLanguage) -> NSMenu {
        let menu = NSMenu()
        let activeMode = cache.menuBarDisplayMode
        for mode in MenuBarDisplayMode.allCases {
            let item = NSMenuItem(
                title: LocalizationManager.menuBarDisplayOptionLabel(mode, in: language),
                action: #selector(selectMenuBarDisplayMode(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = mode.rawValue
            item.state = (mode == activeMode) ? .on : .off
            menu.addItem(item)
        }
        return menu
    }

    private func buildLanguageSubmenu(
        currentLocation: LocationSelection,
        activeLanguage: AppLanguage
    ) -> NSMenu {
        let menu = NSMenu()
        let currentPref = cache.languagePreference
        let autoDetected = LocalizationManager.autoDetectLanguage(for: currentLocation)

        let autoItem = NSMenuItem(
            title: LocalizationManager.autoLanguageOptionTitle(detected: autoDetected, in: activeLanguage),
            action: #selector(selectLanguagePreference(_:)),
            keyEquivalent: ""
        )
        autoItem.target = self
        autoItem.representedObject = LanguagePreference.auto.rawValue
        autoItem.state = (currentPref == .auto) ? .on : .off
        menu.addItem(autoItem)

        menu.addItem(.separator())

        for lang in AppLanguage.allCases {
            let pref = LanguagePreference(language: lang)
            let item = NSMenuItem(
                title: lang.nativeName,
                action: #selector(selectLanguagePreference(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = pref.rawValue
            item.state = (currentPref == pref) ? .on : .off
            menu.addItem(item)
        }

        return menu
    }

    private func buildLocationSubmenu(current: LocationSelection, language: AppLanguage) -> NSMenu {
        let menu = NSMenu()
        let isAuto = cache.autoLocationEnabled

        // 1. Automatska lokacija (uvijek na vrhu)
        let autoItem = NSMenuItem(
            title: LocalizationManager.autoLocationMenuTitle(
                isEnabled: isAuto,
                currentName: current.shortDisplayName,
                in: language
            ),
            action: #selector(selectAutomaticLocation),
            keyEquivalent: ""
        )
        autoItem.target = self
        autoItem.image = makeMenuSymbol(isAuto ? "location.fill" : "location")
        autoItem.state = isAuto ? .on : .off
        menu.addItem(autoItem)

        menu.addItem(.separator())

        // 2. BiH i regija (Vaktija.ba — zvanični Takvim)
        let vaktijaRoot = NSMenuItem(
            title: LocalizationManager.vaktijaRegionSubmenuTitle(in: language),
            action: nil,
            keyEquivalent: ""
        )
        vaktijaRoot.image = makeMenuSymbol("map")
        let selectedVaktijaId: Int? = {
            if !isAuto, case .vaktija(let id, _) = current { return id }
            return nil
        }()
        vaktijaRoot.submenu = buildVaktijaCitiesSubmenu(selectedCityId: selectedVaktijaId, language: language)
        menu.addItem(vaktijaRoot)

        // 3. Svijet (AlAdhan)
        let worldRoot = NSMenuItem(
            title: LocalizationManager.worldPresetsSubmenuTitle(in: language),
            action: nil,
            keyEquivalent: ""
        )
        worldRoot.image = makeMenuSymbol("globe")
        worldRoot.submenu = buildWorldPresetsSubmenu(current: isAuto ? nil : current, language: language)
        menu.addItem(worldRoot)

        // Samo ručno uneseni gradovi koji nisu već u listi popularnih preseta (nula duplikata)
        let customRecents = cache.nonPresetRecentWorldLocations()
        if !customRecents.isEmpty {
            menu.addItem(.separator())
            menu.addItem(makeInfoItem(LocalizationManager.recentWorldLocationsHeader(in: language), bold: true, secondary: true))
            for entry in customRecents {
                let item = NSMenuItem(
                    title: entry.displayName,
                    action: #selector(selectWorldPreset(_:)),
                    keyEquivalent: ""
                )
                item.target = self
                item.representedObject = entry
                if !isAuto, case .world(let c, let co) = current,
                   c.caseInsensitiveCompare(entry.city) == .orderedSame,
                   co.caseInsensitiveCompare(entry.country) == .orderedSame {
                    item.state = .on
                }
                menu.addItem(item)
            }
        }

        // 4. Unos bilo kojeg grada i države
        let customItem = NSMenuItem(
            title: LocalizationManager.enterCustomLocationMenuItem(in: language),
            action: #selector(openCustomWorldLocationDialog),
            keyEquivalent: ""
        )
        customItem.target = self
        customItem.image = makeMenuSymbol("magnifyingglass")
        menu.addItem(customItem)

        menu.addItem(.separator())

        // 5. Metoda proračuna (za svjetske AlAdhan lokacije)
        let methodShort = LocalizationManager.methodShortLabel(cache.alAdhanMethod, in: language)
        let methodItem = NSMenuItem(
            title: LocalizationManager.calculationMethodMenuTitle(methodShort, in: language),
            action: nil,
            keyEquivalent: ""
        )
        methodItem.image = makeMenuSymbol("slider.horizontal.3")
        methodItem.submenu = buildAlAdhanMethodSubmenu(language: language)
        menu.addItem(methodItem)

        return menu
    }

    private func buildVaktijaCitiesSubmenu(selectedCityId: Int?, language: AppLanguage) -> NSMenu {
        let submenu = NSMenu()
        let availableCities = vaktijaCities.isEmpty ? City.defaultCities : vaktijaCities

        submenu.addItem(makeInfoItem(LocalizationManager.popularBiHCitiesHeader(in: language), bold: true, secondary: true))
        for popularId in City.popularCityIds {
            if let city = availableCities.first(where: { $0.id == popularId }) {
                submenu.addItem(makeVaktijaCityMenuItem(city: city, isSelected: city.id == selectedCityId))
            }
        }

        submenu.addItem(.separator())

        let sortedAll = availableCities.sorted {
            $0.name.compare($1.name, locale: bosnianLocale) == .orderedAscending
        }

        let groups: [(range: String, prefixes: Set<String>)] = [
            ("A – Č", ["A", "B", "C", "Č", "Ć"]),
            ("D – K", ["D", "Đ", "E", "F", "G", "H", "I", "J", "K"]),
            ("L – P", ["L", "M", "N", "O", "P"]),
            ("R – Ž", ["Q", "R", "S", "Š", "T", "U", "V", "W", "X", "Y", "Z", "Ž"])
        ]

        for group in groups {
            let groupCities = sortedAll.filter { city in
                let upper = city.name.uppercased(with: bosnianLocale)
                guard let firstChar = upper.first else { return false }
                return group.prefixes.contains(String(firstChar))
            }
            guard !groupCities.isEmpty else { continue }

            let groupItem = NSMenuItem(
                title: LocalizationManager.allCitiesGroupTitle(range: group.range, in: language),
                action: nil,
                keyEquivalent: ""
            )
            let groupMenu = NSMenu()
            for city in groupCities {
                groupMenu.addItem(makeVaktijaCityMenuItem(city: city, isSelected: city.id == selectedCityId))
            }
            groupItem.submenu = groupMenu
            submenu.addItem(groupItem)
        }

        return submenu
    }

    private func makeVaktijaCityMenuItem(city: City, isSelected: Bool) -> NSMenuItem {
        let item = NSMenuItem(
            title: "\(city.name) (ID \(city.id))",
            action: #selector(selectVaktijaCity(_:)),
            keyEquivalent: ""
        )
        item.target = self
        item.representedObject = city.id
        item.state = isSelected ? .on : .off
        return item
    }

    private func buildWorldPresetsSubmenu(current: LocationSelection?, language: AppLanguage) -> NSMenu {
        let submenu = NSMenu()
        for region in WorldCityPreset.regions {
            let regionTitle = LocalizationManager.worldRegionTitle(region.key, in: language)
            let regionItem = NSMenuItem(title: regionTitle, action: nil, keyEquivalent: "")
            let regionMenu = NSMenu()
            for preset in region.presets {
                let item = NSMenuItem(
                    title: preset.displayTitle,
                    action: #selector(selectWorldPreset(_:)),
                    keyEquivalent: ""
                )
                item.target = self
                item.representedObject = WorldLocation(city: preset.apiCity, country: preset.apiCountry)
                if let current = current,
                   case .world(let c, let co) = current,
                   c.caseInsensitiveCompare(preset.apiCity) == .orderedSame,
                   co.caseInsensitiveCompare(preset.apiCountry) == .orderedSame {
                    item.state = .on
                }
                regionMenu.addItem(item)
            }
            regionItem.submenu = regionMenu
            submenu.addItem(regionItem)
        }
        return submenu
    }

    private func buildAlAdhanMethodSubmenu(language: AppLanguage) -> NSMenu {
        let submenu = NSMenu()
        let activeMethod = cache.alAdhanMethod
        for method in AlAdhanMethod.allCases {
            let item = NSMenuItem(
                title: LocalizationManager.methodDisplayName(method, in: language),
                action: #selector(selectAlAdhanMethod(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = method.rawValue
            item.state = (method == activeMethod) ? .on : .off
            submenu.addItem(item)
        }
        return submenu
    }

    private func buildPrePrayerReminderSubmenu(language: AppLanguage) -> NSMenu {
        let menu = NSMenu()
        let activeOption = cache.prePrayerReminder
        for option in PrePrayerReminderOption.allCases {
            let item = NSMenuItem(
                title: LocalizationManager.prePrayerOptionLabel(option, in: language),
                action: #selector(selectPrePrayerReminder(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = option.rawValue
            item.state = (option == activeOption) ? .on : .off
            menu.addItem(item)
        }
        return menu
    }

    private func buildNotificationSoundSubmenu(language: AppLanguage) -> NSMenu {
        let menu = NSMenu()
        let activeSound = cache.notificationSound
        for option in NotificationSoundOption.allCases {
            let item = NSMenuItem(
                title: LocalizationManager.notificationSoundLabel(option, in: language),
                action: #selector(selectNotificationSound(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = option.rawValue
            item.state = (option == activeSound) ? .on : .off
            menu.addItem(item)
        }
        return menu
    }

    private func makeInfoItem(
        _ text: String,
        bold: Bool,
        secondary: Bool = false,
        symbolName: String? = nil
    ) -> NSMenuItem {
        let item = NSMenuItem()
        item.isEnabled = false
        if let symbolName = symbolName {
            item.image = makeMenuSymbol(
                symbolName,
                pointSize: secondary ? 12.0 : 13.0,
                weight: bold ? .medium : .regular
            )
        }
        let font = NSFont.systemFont(ofSize: secondary ? 11.5 : 12.5, weight: bold ? .semibold : .regular)
        let color: NSColor = secondary ? .secondaryLabelColor : .labelColor
        item.attributedTitle = NSAttributedString(
            string: text,
            attributes: [.font: font, .foregroundColor: color]
        )
        return item
    }

    // MARK: - Kibla i Ramazan (Sehur / Iftar)

    private func resolveQiblaInfo(for location: LocationSelection) -> QiblaInfo? {
        if let lat = todaySchedule?.latitude, let lon = todaySchedule?.longitude {
            return QiblaCalculator.calculate(latitude: lat, longitude: lon)
        }
        if case .vaktija(let cityId, _) = location {
            let coords = QiblaCalculator.vaktijaCoordinates(forLocationId: cityId)
            return QiblaCalculator.calculate(latitude: coords.latitude, longitude: coords.longitude)
        }
        return nil
    }

    private func buildRamadanLine(
        now: Date,
        today: DaySchedule,
        tomorrow: DaySchedule?,
        in language: AppLanguage
    ) -> String? {
        guard let zoraDate = today.date(for: .zora),
              let aksamDate = today.date(for: .aksam) else {
            return nil
        }
        let suhoorStr = today.formattedTime(for: .zora)
        let iftarStr = today.formattedTime(for: .aksam)

        if now < zoraDate {
            return LocalizationManager.ramadanBeforeSuhoor(
                suhoorTime: suhoorStr,
                remainingSeconds: zoraDate.timeIntervalSince(now),
                iftarTime: iftarStr,
                in: language
            )
        } else if now < aksamDate {
            return LocalizationManager.ramadanBeforeIftar(
                iftarTime: iftarStr,
                remainingSeconds: aksamDate.timeIntervalSince(now),
                suhoorTime: suhoorStr,
                in: language
            )
        } else {
            let nextSuhoorDate = tomorrow?.date(for: .zora)
            let nextSuhoorStr = tomorrow?.formattedTime(for: .zora)
            let remaining = nextSuhoorDate.map { $0.timeIntervalSince(now) }
            return LocalizationManager.ramadanAfterIftar(
                nextSuhoorTime: nextSuhoorStr,
                remainingSeconds: remaining,
                todayIftarTime: iftarStr,
                in: language
            )
        }
    }

    // MARK: - Akcije korisnika

    private func openQiblaFinder() {
        closePopover()
        if let url = URL(string: "https://qiblafinder.withgoogle.com") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func selectAutomaticLocation() {
        cache.autoLocationEnabled = true
        updateUI(now: Date())
        detectAndApplyAutoLocation(forceRefreshData: false, alertOnFailure: true)
    }

    private func detectAndApplyAutoLocation(forceRefreshData: Bool, alertOnFailure: Bool) {
        autoLocationTask?.cancel()
        isRefreshing = true
        updateUI(now: Date())

        let availableCities = vaktijaCities.isEmpty ? City.defaultCities : vaktijaCities

        autoLocationTask = Task { [weak self] in
            guard let self = self else { return }
            do {
                let detected = try await self.autoLocationService.detectCurrentLocation()
                guard self.cache.autoLocationEnabled else { return }

                let resolved = AutoLocationService.resolveSelection(
                    from: detected,
                    availableVaktijaCities: availableCities
                )
                let changed = (resolved != self.cache.selectedLocation)

                if changed {
                    self.applyLocationChange(resolved, isManualSelection: false, alertOnFailure: alertOnFailure)
                } else {
                    self.isRefreshing = false
                    self.refreshData(forceNetwork: forceRefreshData, alertOnFailure: alertOnFailure)
                }
            } catch is CancellationError {
                return
            } catch {
                self.isRefreshing = false
                // Offline fallback: zadrži zadnju detektovanu/keširanu lokaciju
                self.refreshData(forceNetwork: forceRefreshData, alertOnFailure: false)
                if alertOnFailure {
                    let lang = self.activeLanguage()
                    self.presentErrorAlert(
                        title: LocalizationManager.loadLocationErrorTitle(in: lang),
                        message: LocalizationManager.autoLocationErrorMessage(in: lang)
                    )
                }
            }
        }
    }

    @available(macOS 13.0, *)
    @objc private func toggleLaunchAtLogin() {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled {
                try service.unregister()
            } else {
                try service.register()
            }
        } catch {
            NSLog("[VaktijaMenuBar] Greška pri promjeni Launch at Login: %@", error.localizedDescription)
            let lang = activeLanguage()
            presentErrorAlert(
                title: LocalizationManager.launchAtLoginErrorTitle(in: lang),
                message: LocalizationManager.launchAtLoginErrorMessage(in: lang)
            )
        }
    }

    @objc private func selectMenuBarDisplayMode(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let newMode = MenuBarDisplayMode(rawValue: raw),
              newMode != cache.menuBarDisplayMode else {
            return
        }

        cache.menuBarDisplayMode = newMode
        updateUI(now: Date())
    }

    @objc private func selectLanguagePreference(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let newPref = LanguagePreference(rawValue: raw),
              newPref != cache.languagePreference else {
            return
        }

        cache.languagePreference = newPref
        let now = Date()
        updateUI(now: now)
        rescheduleNotifications(now: now)
    }

    @objc private func selectVaktijaCity(_ sender: NSMenuItem) {
        guard let newId = sender.representedObject as? Int else { return }
        let cityName = vaktijaCities.first(where: { $0.id == newId })?.name
            ?? City.defaultCities.first(where: { $0.id == newId })?.name
            ?? "Sarajevo"
        let newSelection: LocationSelection = .vaktija(cityId: newId, cityName: cityName)
        applyLocationChange(newSelection, isManualSelection: true, alertOnFailure: false)
    }

    @objc private func selectWorldPreset(_ sender: NSMenuItem) {
        guard let world = sender.representedObject as? WorldLocation else { return }
        cache.recordRecentWorldLocation(city: world.city, country: world.country)
        let newSelection: LocationSelection = .world(city: world.city, country: world.country)
        applyLocationChange(newSelection, isManualSelection: true, alertOnFailure: true)
    }

    @objc private func openCustomWorldLocationDialog() {
        closePopover()
        NSApp.activate(ignoringOtherApps: true)
        let lang = activeLanguage()

        let alert = NSAlert()
        alert.messageText = LocalizationManager.customDialogTitle(in: lang)
        alert.informativeText = LocalizationManager.customDialogInfo(in: lang)
        alert.alertStyle = .informational
        alert.addButton(withTitle: LocalizationManager.saveAndLoadButton(in: lang))
        alert.addButton(withTitle: LocalizationManager.cancelButton(in: lang))

        let container = NSView(frame: NSRect(x: 0, y: 0, width: 350, height: 118))

        let cityLabel = NSTextField(labelWithString: LocalizationManager.cityFieldLabel(in: lang))
        cityLabel.frame = NSRect(x: 0, y: 92, width: 110, height: 20)
        let cityField = NSTextField(frame: NSRect(x: 115, y: 90, width: 235, height: 24))
        cityField.placeholderString = LocalizationManager.cityPlaceholder(in: lang)

        let countryLabel = NSTextField(labelWithString: LocalizationManager.countryFieldLabel(in: lang))
        countryLabel.frame = NSRect(x: 0, y: 56, width: 110, height: 20)
        let countryField = NSTextField(frame: NSRect(x: 115, y: 54, width: 235, height: 24))
        countryField.placeholderString = LocalizationManager.countryPlaceholder(in: lang)

        let methodLabel = NSTextField(labelWithString: LocalizationManager.methodFieldLabel(in: lang))
        methodLabel.frame = NSRect(x: 0, y: 18, width: 110, height: 20)
        let methodPopup = NSPopUpButton(frame: NSRect(x: 112, y: 14, width: 240, height: 26), pullsDown: false)
        for method in AlAdhanMethod.allCases {
            methodPopup.addItem(withTitle: LocalizationManager.methodDisplayName(method, in: lang))
            methodPopup.lastItem?.representedObject = method.rawValue
        }
        if let idx = AlAdhanMethod.allCases.firstIndex(of: cache.alAdhanMethod) {
            methodPopup.selectItem(at: idx)
        }

        if case .world(let existingCity, let existingCountry) = currentLocation() {
            cityField.stringValue = existingCity
            countryField.stringValue = existingCountry
        }

        cityField.nextKeyView = countryField
        countryField.nextKeyView = methodPopup

        container.addSubview(cityLabel)
        container.addSubview(cityField)
        container.addSubview(countryLabel)
        container.addSubview(countryField)
        container.addSubview(methodLabel)
        container.addSubview(methodPopup)

        alert.accessoryView = container
        alert.window.initialFirstResponder = cityField

        let response = alert.runModal()
        guard response == .alertFirstButtonReturn else { return }

        let city = cityField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let country = countryField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !city.isEmpty, !country.isEmpty else {
            presentErrorAlert(
                title: LocalizationManager.missingInputTitle(in: lang),
                message: LocalizationManager.missingInputMessage(in: lang)
            )
            return
        }

        if let methodRaw = methodPopup.selectedItem?.representedObject as? Int,
           let chosenMethod = AlAdhanMethod(rawValue: methodRaw) {
            cache.alAdhanMethod = chosenMethod
        }

        let lowerCountry = country.lowercased()
        let isBiH = lowerCountry.contains("bosn") || lowerCountry == "bih" || lowerCountry == "ba"
        if isBiH, let matchedVaktija = findMatchingVaktijaCity(named: city) {
            applyLocationChange(.vaktija(cityId: matchedVaktija.id, cityName: matchedVaktija.name), isManualSelection: true, alertOnFailure: false)
            return
        }

        cache.recordRecentWorldLocation(city: city, country: country)
        applyLocationChange(.world(city: city, country: country), isManualSelection: true, alertOnFailure: true)
    }

    @objc private func selectAlAdhanMethod(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? Int,
              let method = AlAdhanMethod(rawValue: raw),
              method != cache.alAdhanMethod else {
            return
        }

        cache.alAdhanMethod = method

        if !currentLocation().isVaktija {
            cache.clearFiredAlarmsForLocationChange()
            notifications.clearAllScheduledAlarms()
            let now = Date()
            yesterdaySchedule = nil
            todaySchedule = nil
            tomorrowSchedule = nil
            loadFromCache(for: now)
            updateUI(now: now)
            rescheduleNotifications(now: now)
            refreshData(forceNetwork: false)
        } else {
            updateUI(now: Date())
        }
    }

    private func applyLocationChange(
        _ newSelection: LocationSelection,
        isManualSelection: Bool,
        alertOnFailure: Bool
    ) {
        if isManualSelection {
            autoLocationTask?.cancel()
            cache.autoLocationEnabled = false
        }

        let sameLocation = (newSelection == cache.selectedLocation)
        cache.selectedLocation = newSelection
        cache.clearFiredAlarmsForLocationChange()
        notifications.clearAllScheduledAlarms()

        let now = Date()
        yesterdaySchedule = nil
        todaySchedule = nil
        tomorrowSchedule = nil
        activeTimeZoneIdentifier = newSelection.isVaktija ? "Europe/Sarajevo" : nil
        lastErrorMessage = nil

        loadFromCache(for: now)
        lastLoadedDateKey = dateKey(for: now, calendar: activeLocationCalendar())
        scheduleMidnightTimer()
        updateUI(now: now)
        rescheduleNotifications(now: now)
        refreshData(forceNetwork: sameLocation, alertOnFailure: alertOnFailure)
    }

    private func findMatchingVaktijaCity(named query: String) -> City? {
        let available = vaktijaCities.isEmpty ? City.defaultCities : vaktijaCities
        let normalizedQuery = query.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: bosnianLocale)
        return available.first {
            $0.name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: bosnianLocale) == normalizedQuery
        }
    }

    private func presentErrorAlert(title: String, message: String) {
        closePopover()
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.alertStyle = .warning
        alert.addButton(withTitle: LocalizationManager.okButton(in: activeLanguage()))
        alert.runModal()
    }

    @objc private func toggleNotifications() {
        let newValue = !cache.notificationsEnabled
        cache.notificationsEnabled = newValue

        if newValue || cache.prePrayerReminder != .off {
            notifications.requestAuthorization()
            rescheduleNotifications(now: Date())
        } else {
            notifications.clearAllScheduledAlarms()
        }
        updateUI(now: Date())
    }

    @objc private func selectPrePrayerReminder(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? Int,
              let option = PrePrayerReminderOption(rawValue: raw),
              option != cache.prePrayerReminder else {
            return
        }

        cache.prePrayerReminder = option
        if option != .off {
            notifications.requestAuthorization()
        }
        rescheduleNotifications(now: Date())
        updateUI(now: Date())
    }

    @objc private func selectNotificationSound(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let option = NotificationSoundOption(rawValue: raw),
              option != cache.notificationSound else {
            return
        }

        cache.notificationSound = option
        rescheduleNotifications(now: Date())
        updateUI(now: Date())
    }

    @objc private func sendTestNotification() {
        notifications.requestAuthorization()
        notifications.sendTestNotification(
            cityName: currentLocation().displayName,
            language: activeLanguage()
        )
    }

    @objc private func manualRefresh() {
        if cache.autoLocationEnabled {
            detectAndApplyAutoLocation(forceRefreshData: true, alertOnFailure: false)
        } else {
            refreshData(forceNetwork: true)
        }
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }

    // MARK: - Formatiranje pomoćnih stringova

    private func dateKey(for date: Date, calendar: Calendar) -> String {
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", comps.year ?? 0, comps.month ?? 0, comps.day ?? 0)
    }

    private func formatScheduleDate(year: Int, month: Int, day: Int, in language: AppLanguage) -> String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = activeLocationCalendar().timeZone
        var comps = DateComponents()
        comps.year = year
        comps.month = month
        comps.day = day
        comps.hour = 12
        guard let date = cal.date(from: comps) else {
            return String(format: "%02d.%02d.%04d", day, month, year)
        }
        return formatFallbackDate(date, in: language)
    }

    private func formatFallbackDate(_ date: Date, in language: AppLanguage) -> String {
        let formatter = DateFormatter()
        formatter.locale = language.locale
        formatter.timeZone = activeLocationCalendar().timeZone
        formatter.dateStyle = .full
        formatter.timeStyle = .none
        return formatter.string(from: date)
    }

    private func cacheStatusLine(now: Date, in language: AppLanguage) -> String {
        let calendar = activeLocationCalendar()
        let comps = calendar.dateComponents([.year, .month], from: now)
        let key = currentLocationKey()
        guard let year = comps.year, let month = comps.month,
              let monthCache = cache.loadMonth(locationKey: key, year: year, month: month) else {
            return LocalizationManager.cacheNotLoadedLine(in: language)
        }

        let timeFmt = DateFormatter()
        timeFmt.dateFormat = "HH:mm"
        let syncStr = timeFmt.string(from: lastSyncDate ?? monthCache.fetchedAt)
        return LocalizationManager.cacheStatusLine(
            month: month,
            year: year,
            daysCount: monthCache.days.count,
            syncTime: syncStr,
            in: language
        )
    }
}
