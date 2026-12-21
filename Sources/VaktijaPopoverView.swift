import AppKit
import Combine
import SwiftUI

enum PrayerRowVisualState: Equatable {
    case past
    case active
    case next
    case upcoming
}

struct PrayerRowViewModel: Identifiable, Equatable {
    let id: Int
    let vakat: VakatType
    let primaryName: String
    let secondaryName: String
    let timeString: String
    let symbolName: String
    let state: PrayerRowVisualState
}

@MainActor
final class VaktijaPopoverViewModel: ObservableObject {
    @Published var language: AppLanguage = .bs
    @Published var locationTitle: String = "Sarajevo"
    @Published var isAutoLocationEnabled: Bool = false
    @Published var gregorianDateText: String = ""
    @Published var hijriDateText: String?
    @Published var sourceText: String = ""
    @Published var qiblaCompactText: String?
    @Published var qiblaFullTooltip: String?

    @Published var jumuahText: String?
    @Published var ramadanText: String?
    @Published var offlineBannerText: String?
    @Published var isOfflineMode: Bool = false
    @Published var isRefreshing: Bool = false

    @Published var heroNextLabel: String = ""
    @Published var heroCountdownText: String = "--:--:--"
    @Published var heroProgress: Double = 0.0
    @Published var activePrayerFootnote: String?

    @Published var prayerRows: [PrayerRowViewModel] = []
    @Published var emptyStateMessage: String?
    @Published var cacheStatusText: String = ""

    // Akcije koje povezuje AppDelegate
    var onOpenQiblaFinder: (() -> Void)?
    var onOpenLocationMenu: (() -> Void)?
    var onOpenSettingsMenu: (() -> Void)?
    var onRefresh: (() -> Void)?
    var onQuit: (() -> Void)?

    var isRTL: Bool {
        language == .ar
    }
}

/// Stil dugmeta u donjoj traci sa suptilnim macOS Control Center hover efektom.
private struct HoverPillButtonStyle: ButtonStyle {
    @State private var isHovering: Bool = false
    var isDestructive: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, 9)
            .padding(.vertical, 5.5)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(backgroundColor(isPressed: configuration.isPressed))
            )
            .foregroundColor(foregroundColor)
            .onHover { hovering in
                isHovering = hovering
            }
    }

    private func backgroundColor(isPressed: Bool) -> Color {
        if isPressed {
            return isDestructive ? Color.red.opacity(0.22) : Color.primary.opacity(0.14)
        }
        if isHovering {
            return isDestructive ? Color.red.opacity(0.14) : Color.primary.opacity(0.08)
        }
        return Color.clear
    }

    private var foregroundColor: Color {
        if isDestructive && isHovering {
            return .red
        }
        return .primary
    }
}

/// Klikabilna kapsula za smjer Kible sa suptilnim hover efektom i pointing-hand kursorom.
private struct QiblaCapsuleButtonStyle: ButtonStyle {
    @State private var isHovering: Bool = false
    @State private var didPushCursor: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundColor(isHovering ? .accentColor : .secondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(
                Capsule()
                    .fill(
                        configuration.isPressed
                            ? Color.accentColor.opacity(0.20)
                            : (isHovering ? Color.accentColor.opacity(0.12) : Color.primary.opacity(0.07))
                    )
            )
            .overlay(
                Capsule()
                    .strokeBorder(
                        isHovering ? Color.accentColor.opacity(0.38) : Color.primary.opacity(0.08),
                        lineWidth: 0.75
                    )
            )
            .onHover { hovering in
                isHovering = hovering
                if hovering && !didPushCursor {
                    NSCursor.pointingHand.push()
                    didPushCursor = true
                } else if !hovering && didPushCursor {
                    NSCursor.pop()
                    didPushCursor = false
                }
            }
            .onDisappear {
                if didPushCursor {
                    NSCursor.pop()
                    didPushCursor = false
                }
            }
    }
}

/// Glavni moderni SwiftUI prikaz unutar NSPopover-a (stil macOS Control Centera).
struct VaktijaPopoverView: View {
    @ObservedObject var viewModel: VaktijaPopoverViewModel

    var body: some View {
        VStack(spacing: 12) {
            heroSection
            prayerListSection
            Divider()
                .opacity(0.55)
            bottomControlBar
        }
        .padding(14)
        .frame(width: 356)
        .background(.ultraThinMaterial)
        .environment(\.layoutDirection, viewModel.isRTL ? .rightToLeft : .leftToRight)
    }

    // MARK: - 1. Gornja kartica (Hero sekcija)

    private var heroSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Grad + datumi + klikabilni Kibla bedž
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Text(viewModel.locationTitle)
                            .font(.system(size: 15.5, weight: .bold))
                            .foregroundColor(.primary)
                            .lineLimit(1)

                        if viewModel.isAutoLocationEnabled {
                            Image(systemName: "location.fill")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundColor(.accentColor)
                        }
                    }

                    if !viewModel.gregorianDateText.isEmpty {
                        Text(viewModel.gregorianDateText)
                            .font(.system(size: 11.5, weight: .regular))
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }

                    if let hijri = viewModel.hijriDateText, !hijri.isEmpty {
                        Text(hijri)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 4)

                if let qiblaCompact = viewModel.qiblaCompactText {
                    Button {
                        viewModel.onOpenQiblaFinder?()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "safari")
                                .font(.system(size: 11, weight: .semibold))
                            Text(qiblaCompact)
                                .font(.system(size: 11, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                        }
                    }
                    .buttonStyle(QiblaCapsuleButtonStyle())
                    .help(viewModel.qiblaFullTooltip ?? qiblaCompact)
                }
            }

            // Kontekstualni bedževi (Džuma, Ramazan, Offline)
            if viewModel.jumuahText != nil || viewModel.ramadanText != nil || viewModel.offlineBannerText != nil {
                VStack(alignment: .leading, spacing: 5) {
                    if let jumuah = viewModel.jumuahText {
                        statusPill(
                            symbol: "sparkles",
                            text: jumuah,
                            tint: .accentColor
                        )
                    }
                    if let ramadan = viewModel.ramadanText {
                        statusPill(
                            symbol: "moon.stars.fill",
                            text: ramadan,
                            tint: .indigo
                        )
                    }
                    if let offline = viewModel.offlineBannerText {
                        statusPill(
                            symbol: "wifi.slash",
                            text: offline,
                            tint: .orange
                        )
                    }
                }
            }

            // Veliko odbrojavanje + progress-traka
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    Text(viewModel.heroNextLabel)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(.secondary)
                        .lineLimit(1)

                    Spacer(minLength: 4)

                    if viewModel.isRefreshing {
                        ProgressView()
                            .controlSize(.small)
                            .scaleEffect(0.65)
                    }
                }

                Text(viewModel.heroCountdownText)
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundColor(.primary)
                    .frame(maxWidth: .infinity, alignment: .leading)

                // Progress-traka između prethodnog i sljedećeg vakta
                GeometryReader { geo in
                    let clamped = min(1.0, max(0.0, viewModel.heroProgress))
                    let fillWidth = max(clamped > 0 ? 4 : 0, geo.size.width * clamped)
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Color.primary.opacity(0.10))
                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: [Color.accentColor.opacity(0.85), Color.accentColor],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: fillWidth)
                    }
                }
                .frame(height: 5)

                if let footnote = viewModel.activePrayerFootnote ?? (!viewModel.sourceText.isEmpty ? viewModel.sourceText : nil) {
                    Text(footnote)
                        .font(.system(size: 10.5, weight: .regular))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(Color.primary.opacity(0.045))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
            )
        }
    }

    private func statusPill(symbol: String, text: String, tint: Color) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundColor(tint)
            Text(text)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(.primary)
                .lineLimit(2)
        }
        .padding(.horizontal, 8.5)
        .padding(.vertical, 4.5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(tint.opacity(0.12))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(tint.opacity(0.24), lineWidth: 0.75)
        )
    }

    // MARK: - 2. Središnja kartica (Lista 6 namaza)

    private var prayerListSection: some View {
        Group {
            if !viewModel.prayerRows.isEmpty {
                VStack(spacing: 4) {
                    ForEach(viewModel.prayerRows) { row in
                        prayerRowView(row)
                    }
                }
                .padding(6)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.primary.opacity(0.035))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.75)
                )
            } else {
                VStack(spacing: 6) {
                    Image(systemName: viewModel.isOfflineMode ? "wifi.slash" : "clock")
                        .font(.system(size: 20, weight: .regular))
                        .foregroundColor(.secondary)
                    Text(viewModel.emptyStateMessage ?? LocalizationManager.noDataHint(in: viewModel.language))
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
                .padding(.horizontal, 12)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.primary.opacity(0.035))
                )
            }
        }
    }

    private func prayerRowView(_ row: PrayerRowViewModel) -> some View {
        let isNext = (row.state == .next)
        let isActive = (row.state == .active)
        let isPast = (row.state == .past)

        return HStack(spacing: 10) {
            // Ikona u zaobljenom bedžu
            ZStack {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(
                        isNext
                            ? Color.accentColor.opacity(0.18)
                            : (isActive ? Color.primary.opacity(0.09) : Color.primary.opacity(0.05))
                    )
                    .frame(width: 28, height: 28)

                Image(systemName: row.symbolName)
                    .font(.system(size: 13, weight: (isNext || isActive) ? .semibold : .regular))
                    .foregroundColor(isNext ? .accentColor : .primary)
            }

            // Naziv namaza (primarni + arapski i transkripcija)
            VStack(alignment: .leading, spacing: 1.5) {
                HStack(spacing: 5) {
                    if isActive {
                        Circle()
                            .fill(Color.primary)
                            .frame(width: 5, height: 5)
                    }

                    Text(row.primaryName)
                        .font(.system(size: 12.5, weight: (isNext || isActive) ? .semibold : .medium))
                        .foregroundColor(.primary)
                        .lineLimit(1)

                    if isNext {
                        Text(LocalizationManager.nextBadgeLabel(in: viewModel.language))
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundColor(.accentColor)
                            .padding(.horizontal, 5.5)
                            .padding(.vertical, 1.5)
                            .background(
                                Capsule()
                                    .fill(Color.accentColor.opacity(0.16))
                            )
                    }
                }

                Text(row.secondaryName)
                    .font(.system(size: 10.5, weight: .regular))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 6)

            // Vrijeme desno u monospaced fontu
            Text(row.timeString)
                .font(.system(size: 14, weight: isNext ? .bold : (isActive ? .semibold : .medium), design: .rounded))
                .monospacedDigit()
                .foregroundColor(isNext ? .accentColor : .primary)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 6.5)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(
                    isNext
                        ? Color.accentColor.opacity(0.13)
                        : (isActive ? Color.primary.opacity(0.055) : Color.clear)
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(
                    isNext ? Color.accentColor.opacity(0.38) : Color.clear,
                    lineWidth: 1
                )
        )
        .opacity(isPast ? 0.46 : 1.0)
    }

    // MARK: - 3. Donja traka sa brzim kontrolama

    private var bottomControlBar: some View {
        HStack(spacing: 4) {
            Button {
                viewModel.onOpenLocationMenu?()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "mappin.and.ellipse")
                        .font(.system(size: 12, weight: .medium))
                    Text(LocalizationManager.bottomLocationButton(in: viewModel.language))
                        .font(.system(size: 12, weight: .medium))
                }
            }
            .buttonStyle(HoverPillButtonStyle())
            .help(LocalizationManager.locationMenuTitle(viewModel.locationTitle, in: viewModel.language))

            Button {
                viewModel.onOpenSettingsMenu?()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "gearshape")
                        .font(.system(size: 12, weight: .medium))
                    Text(LocalizationManager.bottomSettingsButton(in: viewModel.language))
                        .font(.system(size: 12, weight: .medium))
                }
            }
            .buttonStyle(HoverPillButtonStyle())

            Spacer(minLength: 4)

            Button {
                viewModel.onRefresh?()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 12.5, weight: .medium))
            }
            .buttonStyle(HoverPillButtonStyle())
            .disabled(viewModel.isRefreshing)
            .opacity(viewModel.isRefreshing ? 0.45 : 1.0)
            .help(LocalizationManager.refreshNowTitle(isRefreshing: viewModel.isRefreshing, in: viewModel.language))

            Button {
                viewModel.onQuit?()
            } label: {
                Image(systemName: "power")
                    .font(.system(size: 12.5, weight: .medium))
            }
            .buttonStyle(HoverPillButtonStyle(isDestructive: true))
            .help(LocalizationManager.quitTitle(in: viewModel.language))
        }
    }
}
