import MacFanCore
import SwiftUI

public struct SettingsView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Bindable public var settings: AppSettings
    public let engine: FanControlEngine
    public let onContentSizeChange: ((CGSize) -> Void)?

    @State private var showAllTempSources = false

    public init(engine: FanControlEngine, onContentSizeChange: ((CGSize) -> Void)? = nil) {
        self.engine = engine
        self.settings = engine.settings
        self.onContentSizeChange = onContentSizeChange
    }

    public var body: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(CilydeBrand.accentLime)
                .frame(height: 2)

            // Header
            HStack(spacing: 8) {
                Rectangle()
                    .fill(CilydeBrand.accentLime)
                    .frame(width: 7, height: 7)

                MacFanWordmarkView()

                Text("PREFERENCES")
                    .font(CilydeBrand.mono(9, weight: .medium))
                    .tracking(1.1)
                    .foregroundStyle(CilydeBrand.dimText(for: colorScheme))

                Spacer()
            }
            .padding(.horizontal, 16)
            .frame(height: 42)
            .background(CilydeBrand.surface(for: colorScheme))

            InstrumentRule(strong: true)

            VStack(spacing: 0) {
                // Temperature Unit
                settingRow(label: "TEMPERATURE UNIT") {
                    flatSegmented(
                        items: TemperatureUnit.allCases.map { ($0, $0.rawValue) },
                        selection: $settings.temperatureUnit
                    )
                    .frame(width: 96)
                }

                InstrumentRule()

                // Main Temp Source (inline top choices + intentional All drawer)
                mainTempSection

                InstrumentRule()

                // Menu Bar Display
                settingRow(label: "MENU BAR DISPLAY") {
                    Picker("Menu Bar", selection: $settings.menuBarDisplay) {
                        ForEach(MenuBarDisplayMode.allCases) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 140)
                }

                InstrumentRule()

                // Poll Interval
                settingRow(label: "SAMPLE RATE") {
                    flatSegmented(
                        items: [(1.0, "1S"), (2.0, "2S"), (5.0, "5S")],
                        selection: Binding(
                            get: { settings.pollIntervalSeconds },
                            set: { newVal in
                                settings.pollIntervalSeconds = newVal
                                engine.rescheduleTimer()
                            }
                        )
                    )
                    .frame(width: 118)
                }

                InstrumentRule()

                // Toggles
                settingRow(label: "OPEN AT LOGIN") {
                    Toggle("", isOn: $settings.launchAtLogin)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                }

                InstrumentRule()

                settingRow(label: "PREVIEW MODE (FANLESS)") {
                    Toggle("", isOn: Binding(
                        get: { settings.simulateFansIfNone },
                        set: { newVal in
                            settings.simulateFansIfNone = newVal
                            engine.pollNow()
                        }
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
                }
            }
            .background(CilydeBrand.chassis(for: colorScheme))

            InstrumentRule(strong: true)

            // Helper control row
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("FAN CONTROL DAEMON")
                        .font(CilydeBrand.mono(9.5, weight: .bold))
                        .tracking(1.0)
                        .foregroundStyle(CilydeBrand.inkText(for: colorScheme))
                    Text(engine.helper.status.label.uppercased())
                        .font(CilydeBrand.mono(8.5, weight: .medium))
                        .tracking(0.7)
                        .foregroundStyle(
                            engine.helper.status == .connected
                                ? CilydeBrand.activeAccent(for: colorScheme)
                                : CilydeBrand.subText(for: colorScheme)
                        )
                }

                Spacer()

                Button {
                    engine.helper.installHelper()
                } label: {
                    Text(engine.helper.status == .connected ? "REPAIR" : "TURN ON")
                        .font(CilydeBrand.mono(9, weight: .bold))
                        .tracking(1.0)
                        .foregroundStyle(CilydeBrand.ink)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(CilydeBrand.accentLime)
                }
                .buttonStyle(.plain)
                .focusEffectDisabled()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .background(CilydeBrand.surface(for: colorScheme))

            InstrumentRule()

            HStack {
                Spacer()
                CilydeWordmarkView(height: 9.5)
                    .opacity(0.65)
                Spacer()
            }
            .padding(.vertical, 10)
            .background(CilydeBrand.chassis(for: colorScheme))
        }
        .frame(width: 380)
        .fixedSize(horizontal: true, vertical: true)
        .onGeometryChange(for: CGSize.self) { proxy in
            proxy.size
        } action: { newSize in
            onContentSizeChange?(newSize)
        }
        .background(CilydeBrand.chassis(for: colorScheme))
        .tint(CilydeBrand.activeAccent(for: colorScheme))
        .onAppear {
            engine.renderPolicy.setSettingsVisible(true)
            engine.rescheduleTimer()
            engine.pollNow()
        }
        .onDisappear {
            engine.renderPolicy.setSettingsVisible(false)
            engine.rescheduleTimer()
        }
    }

    private func settingRow<Control: View>(
        label: String,
        @ViewBuilder control: () -> Control
    ) -> some View {
        HStack {
            Text(label)
                .font(CilydeBrand.mono(9, weight: .semibold))
                .tracking(0.9)
                .foregroundStyle(CilydeBrand.subText(for: colorScheme))
            Spacer()
            control()
        }
        .padding(.horizontal, 16)
        .frame(height: 44)
    }

    private func flatSegmented<T: Hashable>(
        items: [(T, String)],
        selection: Binding<T>
    ) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.offset) { idx, item in
                let isSelected = selection.wrappedValue == item.0
                if idx > 0 {
                    InstrumentVerticalRule()
                }
                Button {
                    selection.wrappedValue = item.0
                } label: {
                    Text(item.1)
                        .font(CilydeBrand.mono(9, weight: isSelected ? .bold : .medium))
                        .foregroundStyle(
                            isSelected
                                ? (colorScheme == .dark ? CilydeBrand.ink : Color.white)
                                : CilydeBrand.subText(for: colorScheme)
                        )
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(isSelected ? CilydeBrand.activeAccent(for: colorScheme) : Color.clear)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .focusEffectDisabled()
            }
        }
        .frame(height: 24)
        .background(CilydeBrand.bed(for: colorScheme))
        .overlay(Rectangle().strokeBorder(CilydeBrand.rule(for: colorScheme), lineWidth: 1))
    }

    private var mainTempSection: some View {
        let snap = engine.snapshot
        let unit = settings.temperatureUnit
        let selected = settings.mainTempSource
        let topChoices = MainTempSource.availableTopChoices(in: snap)
        let groupedAll = MainTempSource.groupedAllChoices(in: snap)
        let isCustomSelected = !topChoices.contains(selected)

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("MAIN TEMP")
                    .font(CilydeBrand.mono(9, weight: .semibold))
                    .tracking(0.9)
                    .foregroundStyle(CilydeBrand.subText(for: colorScheme))

                if isCustomSelected {
                    let tempStr = selected.resolveTemperature(in: snap).map { unit.format($0) } ?? "N/A"
                    Text("\(selected.displayName(in: snap).uppercased()) · \(tempStr)")
                        .font(CilydeBrand.mono(8.5, weight: .bold))
                        .tracking(0.5)
                        .foregroundStyle(CilydeBrand.activeAccent(for: colorScheme))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }

                Spacer()

                if !groupedAll.isEmpty {
                    Button {
                        showAllTempSources.toggle()
                    } label: {
                        HStack(spacing: 4) {
                            Text(showAllTempSources ? "HIDE ALL" : "ALL SENSORS")
                                .font(CilydeBrand.mono(8.5, weight: .semibold))
                                .tracking(0.7)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 7.5, weight: .bold))
                                .rotationEffect(.degrees(showAllTempSources ? 90 : 0))
                        }
                        .foregroundStyle(
                            showAllTempSources
                                ? CilydeBrand.activeAccent(for: colorScheme)
                                : CilydeBrand.dimText(for: colorScheme)
                        )
                        .padding(.vertical, 2)
                        .padding(.leading, 6)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .focusEffectDisabled()
                }
            }

            // Inline top choices rail
            HStack(spacing: 0) {
                ForEach(Array(topChoices.enumerated()), id: \.element) { idx, choice in
                    let isSelected = selected == choice
                    if idx > 0 {
                        InstrumentVerticalRule()
                    }
                    Button {
                        withAnimation(reduceMotion ? nil : .snappy(duration: 0.18)) {
                            settings.mainTempSource = choice
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text(choice.shortLabel(in: snap).uppercased())
                                .font(CilydeBrand.mono(8.5, weight: isSelected ? .bold : .semibold))
                                .tracking(0.5)
                            if let temp = choice.resolveTemperature(in: snap) {
                                Text(unit.format(temp))
                                    .font(CilydeBrand.mono(8.5, weight: isSelected ? .bold : .medium))
                                    .opacity(isSelected ? 0.92 : 0.72)
                            }
                        }
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)
                        .padding(.horizontal, 4)
                        .foregroundStyle(
                            isSelected
                                ? (colorScheme == .dark ? CilydeBrand.ink : Color.white)
                                : CilydeBrand.subText(for: colorScheme)
                        )
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(isSelected ? CilydeBrand.activeAccent(for: colorScheme) : Color.clear)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .focusEffectDisabled()
                }
            }
            .frame(height: 30)
            .background(CilydeBrand.bed(for: colorScheme))
            .overlay(Rectangle().strokeBorder(CilydeBrand.rule(for: colorScheme), lineWidth: 1))

            // Expanded grouped sensor list (only shown when user asks for all)
            if showAllTempSources && !groupedAll.isEmpty {
                ScrollView(.vertical, showsIndicators: true) {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(groupedAll, id: \.category) { group in
                            if group.category != groupedAll.first?.category {
                                InstrumentRule()
                            }

                            Text(group.category.plainDisplayName.uppercased())
                                .font(CilydeBrand.mono(7.5, weight: .bold))
                                .tracking(1.1)
                                .foregroundStyle(CilydeBrand.dimText(for: colorScheme))
                                .padding(.horizontal, 10)
                                .padding(.top, 8)
                                .padding(.bottom, 4)

                            ForEach(group.choices, id: \.self) { choice in
                                let isSelected = selected == choice
                                Button {
                                    settings.mainTempSource = choice
                                } label: {
                                    HStack(spacing: 8) {
                                        Rectangle()
                                            .fill(isSelected ? CilydeBrand.accentLime : Color.clear)
                                            .frame(width: 6, height: 6)
                                            .overlay(
                                                Rectangle()
                                                    .strokeBorder(
                                                        isSelected
                                                            ? CilydeBrand.accentLime
                                                            : CilydeBrand.ruleStrong(for: colorScheme),
                                                        lineWidth: 1
                                                    )
                                            )

                                        Text(choice.displayName(in: snap))
                                            .font(CilydeBrand.mono(9.5, weight: isSelected ? .bold : .medium))
                                            .foregroundStyle(
                                                isSelected
                                                    ? CilydeBrand.activeAccent(for: colorScheme)
                                                    : CilydeBrand.inkText(for: colorScheme)
                                            )
                                            .lineLimit(1)
                                            .truncationMode(.tail)

                                        Spacer()

                                        if let temp = choice.resolveTemperature(in: snap) {
                                            Text(unit.format(temp))
                                                .font(CilydeBrand.mono(9.5, weight: isSelected ? .bold : .medium))
                                                .foregroundStyle(
                                                    isSelected
                                                        ? CilydeBrand.activeAccent(for: colorScheme)
                                                        : CilydeBrand.subText(for: colorScheme)
                                                )
                                        }
                                    }
                                    .padding(.horizontal, 10)
                                    .frame(height: 26)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(
                                        isSelected
                                            ? CilydeBrand.activeAccent(for: colorScheme).opacity(colorScheme == .dark ? 0.10 : 0.08)
                                            : Color.clear
                                    )
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .focusEffectDisabled()
                            }
                        }
                    }
                    .padding(.bottom, 6)
                }
                .frame(height: 196)
                .background(CilydeBrand.bed(for: colorScheme))
                .overlay(Rectangle().strokeBorder(CilydeBrand.rule(for: colorScheme), lineWidth: 1))
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }
}
