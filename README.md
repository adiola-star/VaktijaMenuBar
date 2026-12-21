# VaktijaMenuBar (macOS Menu Bar aplikacija)

Lagana nativna **macOS Menu Bar** aplikacija napisana u **Swiftu** (`AppKit` + `UserNotifications`) koja prikazuje odbrojavanje do sljedećeg vakta sa zvaničnog API-ja [api.vaktija.ba](https://api.vaktija.ba/), radi tiho u pozadini bez ikone u Docku i šalje zvučne sistemske notifikacije **30 minuta** i **15 minuta** prije isteka svakog namaskog vremena.

## Glavne funkcionalnosti

- **Prikaz u gornjoj sistemskoj traci (Menu Bar):**
  - Nativna jednobojna macOS template ikonica (`SF Symbol: moon.stars.fill`, `isTemplate = true`) koja se automatski prilagođava Light i Dark modu.
  - Podmeni **`Prikaz u traci`** (prilagođen MacBook Airu s notchom):
    - **Ikonica + kratko odbrojavanje** *(podrazumijevano)* — npr. samo ikonica + `1h 24m`
    - **Samo ikonica** — najkompaktnije, nikada se ne sakriva iza notcha
    - **Ikonica + puni naziv i odbrojavanje** — za eksterne monitore
  - Hover (*tooltip*) uvijek prikazuje puni naziv grada, sljedećeg vakta i preostalo vrijeme.
  - Bez ikone u Docku (`LSUIElement = true` + `NSApplication.ActivationPolicy.accessory`).
- **Moderni SwiftUI `NSPopover` interfejs (stil macOS Control Centera):**
  - Otvara se klikom na ikonicu u traci sa zamućenom macOS pozadinom (`.ultraThinMaterial`), zaobljenim karticama, RTL podrškom za arapski i zatvaranjem klikom vani ili tipkom `Esc`.
  - **Hero kartica:** grad, lokalizirani gregorijanski i hidžretski datum, klikabilna kapsula za smjer **Kible** (`135° JI` → otvara [Qibla Finder](https://qiblafinder.withgoogle.com)), Džuma i Ramazan statusi, veliko živo odbrojavanje (`HH:MM:SS`) i progress-traka između prethodnog i sljedećeg vakta.
  - **Lista 6 namaza:** svaki red sa SF Symbol ikonicom, primarnim + arapskim + transkripcijskim nazivom i monospaced vremenom; sljedeći namaz istaknut akcentnom karticom, a protekli suptilno prigušeni.
  - **Donja kontrolna traka:** brza dugmad za **Lokaciju** (`Automatska lokacija` → BiH/Vaktija.ba → Svijet/AlAdhan → ručni unos), **Postavke** (`Prikaz u traci`, `Jezik`, objedinjeni podmeni `Obavijesti i zvuk` i `Pokreni pri prijavi` jednim klikom putem `SMAppService`), **Osvježi** i **Izađi**.
  - **Zaštita od duple instance:** sprječava pokretanje dvije instance aplikacije u gornjoj traci.
  - Odabir lokacije:
    - **Bosna i Hercegovina i regija (Vaktija.ba):** svih 116 zvaničnih lokacija sa `vaktija.ba` (default: **Sarajevo, ID 77**) radi tačnosti Takvima IZ BiH.
    - **Cijeli svijet (AlAdhan API):** popularni gradovi grupisani po regijama + unos **bilo kojeg grada i države na svijetu**, uz odabir metode proračuna (`Automatski po državi`, `MWL`, `Diyanet`, `ISNA`, `Umm Al-Qura`, `Egipat`, `Karachi`, `UOIF`), automatsku vremensku zonu lokacije i mjesečni offline keš.
  - **Višejezična podrška (`Jezik / Language`):**
    - Podrazumijevano **Automatski (po lokaciji)**: BiH/HR/RS/ME (`Vaktija.ba`) → **Bosanski**, DE/AT/CH → **Deutsch**, TR → **Türkçe**, FR/BE → **Français**, arapske zemlje → **العربية**, ostale države → **English**.
    - Ručno zaključavanje jezika u meniju (čuva se u `UserDefaults`), uz trenutno prilagođavanje menija, odbrojavanja u traci, naziva namaza, dijaloga i notifikacija.
  - **Hidžretski datum, Džuma, Ramazan i Kibla:**
    - Prikazuje tačan, lokalizovan hidžretski datum odmah ispod gregorijanskog datuma (iz AlAdhan API-ja ili Umm Al-Qura konverzije i za `vaktija.ba` lokacije).
    - Petkom prikazuje kratku naznaku za Džumu, a tokom Ramazana vrijeme i odbrojavanje za **Sehur (Zora)** i **Iftar (Akšam)**.
    - Prikazuje tačan smjer **Kible** (ugao i stranu svijeta, npr. `🧭 Kibla: 135° JI`) ka Kabi u Mekki.
  - **Podsjetnik prije namaza i izbor zvuka:**
    - Podmeni `Podsjetnik prije namaza` (`Isključeno`, `5`, `10`, `15`, `30 min prije`) sa posebnim naglaskom na izlazak sunca / kraj sabaha.
    - Podmeni `Zvuk obavijesti` (`Sistemski zvuk`, `Blagi ton`, `Zvono (Glass)`, `Tihi režim`).
  - Ručno osvježavanje (`⌘R`), uključivanje/isključivanje alarma i slanje testne obavijesti.
- **Zvučne macOS notifikacije bez dupliranja:**
  - Zakazuje sistemske zvučne obavijesti (`UNUserNotificationCenter`) tačno **30 min** i **15 min** prije isteka aktivnog namaskog vremena:
    - **Sabah** → granica je **Izlazak sunca**
    - **Podne** → granica je **Ikindija**
    - **Ikindija** → granica je **Akšam**
    - **Akšam** → granica je **Jacija**
    - **Jacija** → granica je **Zora (Sabah)** narednog dana
  - Svaki alarm ima stabilan jedinstveni ID (`vaktija-<grad>-<YYYY-MM-DD>-<vakat>-<min>`) i evidentira se u `UserDefaults` čim se okine, čime je spriječeno bilo kakvo dupliranje pri restartu, ponoćnom prelazu ili ručnom osvježavanju.
- **Offline rad i automatsko osvježavanje u ponoć:**
  - Automatski preuzima i kešira kompletan mjesečni raspored u `~/Library/Application Support/VaktijaMenuBar/cache/` (a od 25. dana u mjesecu unaprijed kešira i naredni mjesec), pa aplikacija radi potpuno pouzdano i bez internet konekcije.
  - Automatski povlači podatke za novi dan u ponoć (`00:00:05`), kao i pri buđenju računara iz *sleep* režima (`NSWorkspace.didWakeNotification`).
  - Minimalna potrošnja resursa (nativni binarni fajl, tajmer sa tolerancijom za macOS App Nap).

---

## Struktura projekta

```text
VaktijaMenuBar/
├── Sources/
│   ├── main.swift                   # Pokretanje kao pozadinska accessory aplikacija
│   ├── AppDelegate.swift            # Menu Bar status item, NSPopover, tajmeri i sinhronizacija
│   ├── VaktijaPopoverView.swift     # Moderni SwiftUI NSPopover UI (Control Center stil)
│   ├── Models.swift                 # Modeli (VakatType, DaySchedule, MonthCache, City)
│   ├── IslamicUtilities.swift       # Hidžretski kalendar, Ramazan/Džuma i proračun Kible
│   ├── LocalizationManager.swift    # Automatska i ručna lokalizacija (bs, en, de, tr, fr, ar)
│   ├── VaktijaAPIService.swift      # Klijent za api.vaktija.ba/vaktija/v1 (BiH i regija)
│   ├── AlAdhanAPIService.swift      # Klijent za api.aladhan.com/v1 (cijeli svijet)
│   ├── AutoLocationService.swift    # Automatska detekcija grada i države (IP geolokacija + BiH matching)
│   ├── CacheManager.swift           # Lokalni mjesečni keš i evidencija poslanih alarma
│   ├── PrayerScheduleEngine.swift   # Logika odbrojavanja, aktivnog vakta i alarma
│   └── NotificationManager.swift    # macOS UNUserNotificationCenter zvučne notifikacije
├── Info.plist                       # Metadata .app paketa (LSUIElement = true)
├── build_app.sh                     # Skripta za kompajliranje i pakovanje u .app
├── launchagent/
│   └── ba.vaktija.menubar.plist     # LaunchAgent konfiguracija za autostart
├── install_launchagent.sh           # Instalacija LaunchAgenta
└── uninstall_launchagent.sh         # Uklanjanje LaunchAgenta
```

---

## 1. Preduslovi

Aplikacija nema nikakvih eksternih biblioteka (koristi samo ugrađene Apple sistemske okvire). Potreban je samo **Xcode Command Line Tools** (`swiftc`):

```bash
xcode-select --install
```

*(Ako je već instaliran, ovaj korak možete preskočiti.)*

---

## 2. Pakovanje u samostalnu `.app` aplikaciju i instalacija

Otvorite Terminal u folderu projekta:

```bash
cd /Users/adnan/.gemini/antigravity/scratch/VaktijaMenuBar
```

### Kompajliranje i kopiranje u `/Applications`

```bash
./build_app.sh --install
```

Skripta će:
1. Kompajlirati **Universal Binary** (`arm64` Apple Silicon + `x86_64` Intel preko `lipo`) sa optimizacijom (`-O`),
2. Napraviti kompletan `build/VaktijaMenuBar.app` paket sa `Info.plist` (`LSUIElement = true`) i ugrađenim zvukovima obavijesti,
3. Ad-hoc potpisati paket (`codesign`) kako bi macOS Notification Center uredno isporučivao obavijesti,
4. Kreirati `build/VaktijaMenuBar.zip` spreman za dijeljenje putem `ditto`,
5. Kopirati aplikaciju u `/Applications/VaktijaMenuBar.app` (kada je proslijeđen `--install`).

### Prvo pokretanje i dozvola za notifikacije

```bash
open /Applications/VaktijaMenuBar.app
```

Pri prvom pokretanju macOS će zatražiti dozvolu za prikaz obavijesti — kliknite **Allow / Dozvoli**.
Zatim u meniju aplikacije kliknite **Pošalji testnu zvučnu obavijest** da odmah provjerite zvuk i prikaz banera.

*(Po potrebi možete podesiti stil banera u **System Settings → Notifications → Vaktija** na **Alerts** da obavijest ostane vidljiva dok je ne zatvorite.)*

---

## 3. Automatsko pokretanje pri paljenju računara (`LaunchAgent`)

### Automatska instalacija (preporučeno)

```bash
./install_launchagent.sh
```

Ova skripta generiše `~/Library/LaunchAgents/ba.vaktija.menubar.plist` sa vašom stvarnom `$HOME` putanjom, registruje ga putem `launchctl bootstrap` i odmah pokreće aplikaciju.

### Ručna instalacija (alternativa)

Ako želite ručno postaviti `LaunchAgent`:

```bash
sed "s|__HOME__|${HOME}|g" launchagent/ba.vaktija.menubar.plist > ~/Library/LaunchAgents/ba.vaktija.menubar.plist
launchctl bootstrap "gui/$(id -u)" ~/Library/LaunchAgents/ba.vaktija.menubar.plist
launchctl enable "gui/$(id -u)/ba.vaktija.menubar"
```

### Uklanjanje automatskog pokretanja

```bash
./uninstall_launchagent.sh
```

---

## Lokacije podataka i logova

- **Mjesečni offline keš:** `~/Library/Application Support/VaktijaMenuBar/cache/`
- **Keširana lista lokacija:** `~/Library/Application Support/VaktijaMenuBar/locations.json`
- **Logovi (kada radi kroz LaunchAgent):**
  - `~/Library/Logs/VaktijaMenuBar.out.log`
  - `~/Library/Logs/VaktijaMenuBar.err.log`
