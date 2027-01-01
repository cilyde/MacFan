import MacFanCore
import SwiftUI

public struct PopoverView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @Namespace private var presetNamespace

    public let engine: FanControlEngine
    public let renderPolicy: RenderPolicy
    public let onOpenSettings: () -> Void
    public let onQuit: () -> Void

    @State private var expandedFanID: Int?
    @State private var sensorsExpanded = false
    @State private var expandedSensorCategories: Set<SensorCategory> = []
    @State private var hoveredFooter: String?

    public init(
        engine: FanControlEngine,
        renderPolicy: RenderPolicy,
        onOpenSettings: @escaping () -> Void,
        onQuit: @escaping () -> Void
    ) {
        self.engine = engine
        self.renderPolicy = renderPolicy
        self.onOpenSettings = onOpenSettings
        self.onQuit = onQuit
    }

    public var body: some View {
        ZStack(alignment: .top) {
            CilydeBrand.chassis(for: colorScheme)
                .ignoresSafeArea()

            // Subtle micro top-edge accent bar tying the whole instrument to the current thermal band
            let displayTemp = engine.mainDisplayTemperature ?? 0
            VStack(spacing: 0) {
                Rectangle()
                    .fill(CilydeBrand.thermalColor(for: displayTemp, scheme: colorScheme))
                    .frame(height: 2)
                    .animation(reduceMotion ? nil : .smooth(duration: 0.45), value: Int(displayTemp / 3))

                // 01 — Header Bar
                headerSection
                InstrumentRule(strong: true)

                // Scrollable telemetry decks
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 0) {
                        // 02 — Monumental Hero Thermal Deck
                        heroThermalDeck
                        InstrumentRule()

                        // 03 — Flush Mechanical Preset Rail
                        presetRail
                        InstrumentRule(strong: true)

                        // 04 — Fan Telemetry Channels
                        fansSection
                        InstrumentRule()

                        // 05 — Sensors Drawer
                        sensorsSection
                        InstrumentRule()
                    }
                }

                // 06 — Grounded Brand Footer
                InstrumentRule(strong: true)
                footerSection
            }
        }
        .frame(width: 380, height: 470)
        .tint(CilydeBrand.activeAccent(for: colorScheme))
    }

    // MARK: - 01 Header

    private var headerSection: some View {
        HStack(alignment: .center, spacing: 8) {
            // Signature Cilyde geometric notch mark
            Rectangle()
                .fill(CilydeBrand.accentLime)
                .frame(width: 7, height: 7)

            MacFanWordmarkView()

            Text("COOLING")
                .font(CilydeBrand.mono(9, weight: .medium))
                .tracking(1.1)
                .foregroundStyle(CilydeBrand.dimText(for: colorScheme))

            Spacer()

            helperStatusBadge
        }
        .padding(.horizontal, 16)
        .frame(height: 42)
        .background(CilydeBrand.surface(for: colorScheme))
    }

    @ViewBuilder
    private var helperStatusBadge: some View {
        let status = engine.helper.status
        let isErrorOrMissing = status == .notInstalled || (status != .connected && status != .checking && status != .installing)
        let dotColor: Color = switch status {
        case .connected: CilydeBrand.accentLime
        case .checking, .installing: CilydeBrand.thermalAmber
        case .notInstalled, .error: CilydeBrand.glitchPink
        }

        if isErrorOrMissing {
            Button {
                engine.helper.installHelper()
            } label: {
                HStack(spacing: 6) {
                    Rectangle().fill(CilydeBrand.ink).frame(width: 5, height: 5)
                    Text("TURN ON")
                        .font(CilydeBrand.mono(9, weight: .bold))
                        .tracking(0.8)
                        .foregroundStyle(CilydeBrand.ink)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(CilydeBrand.accentLime)
            }
            .buttonStyle(.plain)
            .focusEffectDisabled()
            .help("Turn on fan control (asks for your Mac password once)")
        } else {
            HStack(spacing: 6) {
                Rectangle()
                    .fill(dotColor)
                    .frame(width: 5, height: 5)
                Text((engine.isUsingSimulatedFans ? "PREVIEW" : status.label).uppercased())
                    .font(CilydeBrand.mono(9, weight: .semibold))
                    .tracking(0.9)
                    .foregroundStyle(CilydeBrand.subText(for: colorScheme))
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .overlay(
                Rectangle()
                    .strokeBorder(CilydeBrand.rule(for: colorScheme), lineWidth: 1)
            )
        }
    }

    // MARK: - 02 Monumental Hero Thermal Deck

    private var heroThermalDeck: some View {
        let snap = engine.snapshot
        let unit = engine.settings.temperatureUnit
        let mainSource = engine.settings.mainTempSource
        let resolvedTemp = mainSource.resolveTemperature(in: snap)
        let displayTemp = resolvedTemp ?? 0
        let tempValue = displayTemp > 0 ? String(format: "%.0f", unit.convert(displayTemp)) : "--"
        let unitGlyph = unit == .celsius ? "C" : "F"
        let isUnavailable = (resolvedTemp == nil && !snap.sensors.isEmpty)
        let accent = isUnavailable ? CilydeBrand.subText(for: colorScheme) : CilydeBrand.thermalColor(for: displayTemp, scheme: colorScheme)
        let stateLabel = isUnavailable ? "N/A" : CilydeBrand.thermalState(for: displayTemp)
        let sourceLabel = mainSource.shortLabel(in: snap).uppercased()

        let avgRPM: Int? = snap.fans.isEmpty
            ? nil
            : Int((snap.fans.reduce(0.0) { $0 + $1.actualRPM } / Double(snap.fans.count)).rounded())

        let subReadings: [(MainTempSource, String, String)] = {
            var items: [(MainTempSource, String, String)] = []
            if let soc = snap.socTemp { items.append((.chip, "CHIP", unit.format(soc))) }
            if let cpu = snap.cpuAvgTemp { items.append((.cpu, "CPU", unit.format(cpu))) }
            if let gpu = snap.gpuTemp { items.append((.gpu, "GPU", unit.format(gpu))) }
            if items.count < 2, let avgRPM {
                items.append((.hottest, "AVG RPM", formattedRPM(avgRPM)))
            }
            return Array(items.prefix(3))
        }()

        let primaryHistory: [Double] = {
            if case .sensor(let id, _) = mainSource, let hist = engine.sensorHistory[id], hist.count >= 2 {
                return hist
            }
            if let first = snap.sensors.first, let hist = engine.sensorHistory[first.id], hist.count >= 2 {
                return hist
            }
            return engine.sensorHistory.values.first(where: { $0.count >= 2 }) ?? []
        }()

        return VStack(spacing: 14) {
            HStack(alignment: .center, spacing: 0) {
                // Left: Massive monumental temperature readout
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        AnimatedNumber(
                            tempValue,
                            font: .system(size: 56, weight: .bold, design: .default).monospacedDigit(),
                            color: CilydeBrand.inkText(for: colorScheme)
                        )
                        .tracking(-2.8)

                        VStack(alignment: .leading, spacing: 1) {
                            Text("°")
                                .font(CilydeBrand.display(22, weight: .semibold))
                                .foregroundStyle(accent)
                            Text(unitGlyph)
                                .font(CilydeBrand.mono(10, weight: .bold))
                                .foregroundStyle(CilydeBrand.dimText(for: colorScheme))
                        }
                        .offset(y: -12)
                    }

                    HStack(spacing: 6) {
                        Rectangle()
                            .fill(accent)
                            .frame(width: 6, height: 6)
                        Text(stateLabel)
                            .font(CilydeBrand.mono(9.5, weight: .bold))
                            .tracking(1.4)
                            .foregroundStyle(accent)
                        Text("· \(sourceLabel)")
                            .font(CilydeBrand.mono(8.5, weight: .medium))
                            .tracking(0.8)
                            .foregroundStyle(CilydeBrand.dimText(for: colorScheme))
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }
                .frame(minWidth: 148, alignment: .leading)

                InstrumentVerticalRule()
                    .frame(height: 76)
                    .padding(.horizontal, 14)

                // Right: Precision sub-readings & live thermal trace
                VStack(alignment: .leading, spacing: 10) {
                    if !subReadings.isEmpty {
                        VStack(alignment: .leading, spacing: 5) {
                            ForEach(subReadings, id: \.1) { source, label, value in
                                let isActive = label != "AVG RPM" && mainSource == source
                                HStack {
                                    Text(label)
                                        .font(CilydeBrand.mono(8.5, weight: isActive ? .bold : .medium))
                                        .tracking(1.0)
                                        .foregroundStyle(
                                            isActive
                                                ? CilydeBrand.activeAccent(for: colorScheme)
                                                : CilydeBrand.dimText(for: colorScheme)
                                        )
                                    Spacer()
                                    Text(value)
                                        .font(CilydeBrand.mono(11, weight: .semibold))
                                        .foregroundStyle(
                                            isActive
                                                ? CilydeBrand.activeAccent(for: colorScheme)
                                                : CilydeBrand.inkText(for: colorScheme)
                                        )
                                }
                            }
                        }
                    } else {
                        Text(engine.settings.activePreset.subtitle)
                            .font(CilydeBrand.mono(10))
                            .foregroundStyle(CilydeBrand.subText(for: colorScheme))
                    }

                    // Live waveform trace
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text("RECENT")
                                .font(CilydeBrand.mono(7.5, weight: .medium))
                                .tracking(1.0)
                                .foregroundStyle(CilydeBrand.dimText(for: colorScheme))
                            Spacer()
                            Text(engine.settings.activePreset.displayName.uppercased())
                                .font(CilydeBrand.mono(7.5, weight: .bold))
                                .tracking(0.8)
                                .foregroundStyle(CilydeBrand.activeAccent(for: colorScheme))
                        }
                        SparklineView(
                            samples: primaryHistory,
                            color: accent,
                            width: 170,
                            height: 20,
                            showFill: true
                        )
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            // Linear 38-tick thermal horizon bar
            VStack(spacing: 4) {
                ThermalHorizonBar(temperatureCelsius: displayTemp, minTemp: 30, maxTemp: 95, tickCount: 38)
                HStack {
                    Text(unit.format(30))
                    Spacer()
                    Text(unit.format(60))
                    Spacer()
                    Text(unit.format(95))
                }
                .font(CilydeBrand.mono(8, weight: .medium))
                .foregroundStyle(CilydeBrand.dimText(for: colorScheme))
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 16)
        .background(CilydeBrand.chassis(for: colorScheme))
    }

    // MARK: - 03 Mechanical Preset Rail

    private var presetRail: some View {
        HStack(spacing: 0) {
            ForEach(Array(FanPreset.allCases.enumerated()), id: \.element.id) { idx, preset in
                let isSelected = engine.settings.activePreset == preset
                if idx > 0 {
                    InstrumentVerticalRule()
                }
                Button {
                    withAnimation(reduceMotion ? nil : .snappy(duration: 0.22)) {
                        engine.applyPreset(preset)
                    }
                } label: {
                    Text(preset.displayName.uppercased())
                        .font(CilydeBrand.mono(9.5, weight: isSelected ? .bold : .medium))
                        .tracking(0.9)
                        .foregroundStyle(
                            isSelected
                                ? (colorScheme == .dark ? CilydeBrand.ink : Color.white)
                                : CilydeBrand.subText(for: colorScheme)
                        )
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .contentShape(Rectangle())
                        .background {
                            if isSelected {
                                Rectangle()
                                    .fill(CilydeBrand.activeAccent(for: colorScheme))
                                    .matchedGeometryEffect(id: "presetBlock", in: presetNamespace)
                            }
                        }
                }
                .buttonStyle(.plain)
                .focusEffectDisabled()
                .help(preset.subtitle)
            }
        }
        .frame(height: 36)
        .background(CilydeBrand.surface(for: colorScheme))
    }

    // MARK: - 04 Fan Telemetry Channels

    @ViewBuilder
    private var fansSection: some View {
        if engine.snapshot.fans.isEmpty {
            HStack(spacing: 12) {
                Text("00")
                    .font(CilydeBrand.mono(10, weight: .bold))
                    .foregroundStyle(CilydeBrand.dimText(for: colorScheme))
                    .frame(width: 24, height: 24)
                    .overlay(Rectangle().strokeBorder(CilydeBrand.rule(for: colorScheme), lineWidth: 1))

                VStack(alignment: .leading, spacing: 2) {
                    Text("PASSIVE COOLING")
                        .font(CilydeBrand.mono(10.5, weight: .bold))
                        .tracking(1.0)
                        .foregroundStyle(CilydeBrand.inkText(for: colorScheme))
                    Text("No active fan hardware detected.")
                        .font(CilydeBrand.mono(9.5))
                        .foregroundStyle(CilydeBrand.subText(for: colorScheme))
                }
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 16)
            .background(CilydeBrand.surface(for: colorScheme))
        } else {
            VStack(spacing: 0) {
                ForEach(Array(engine.snapshot.fans.enumerated()), id: \.element.id) { idx, fan in
                    let isExpanded = expandedFanID == fan.index
                    if idx > 0 {
                        InstrumentRule()
                    }
                    FanChannelView(
                        fan: fan,
                        shortCode: shortFanLabel(for: fan),
                        mode: engine.mode(forFan: fan.index, minRPM: fan.minRPM, maxRPM: fan.maxRPM),
                        snapshot: engine.snapshot,
                        unit: engine.settings.temperatureUnit,
                        shouldAnimate: renderPolicy.shouldAnimate,
                        isExpanded: isExpanded,
                        onToggleExpand: {
                            withAnimation(reduceMotion ? nil : .snappy(duration: 0.24)) {
                                expandedFanID = isExpanded ? nil : fan.index
                            }
                        },
                        onModeChange: { newMode in
                            engine.setMode(newMode, forFan: fan.index)
                        }
                    )
                }
            }
        }
    }

    // MARK: - 05 Sensors Matrix Drawer

    private var uniqueSensors: [ThermalSensor] {
        var seen = Set<String>()
        return engine.snapshot.sensors.filter { seen.insert($0.id).inserted }
    }

    private var sensorsSection: some View {
        let sensors = uniqueSensors
        let hottestTemp = sensors.map(\.temperatureCelsius).max()
        let unit = engine.settings.temperatureUnit

        return VStack(spacing: 0) {
            Button {
                withAnimation(reduceMotion ? nil : .snappy(duration: 0.24)) {
                    sensorsExpanded.toggle()
                }
            } label: {
                HStack(spacing: 8) {
                    Text("SENSORS")
                        .font(CilydeBrand.mono(9.5, weight: .bold))
                        .tracking(1.2)
                        .foregroundStyle(CilydeBrand.inkText(for: colorScheme))

                    if !sensors.isEmpty {
                        Text(String(format: "%02d", sensors.count))
                            .font(CilydeBrand.mono(9, weight: .semibold))
                            .foregroundStyle(CilydeBrand.activeAccent(for: colorScheme))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .overlay(
                                Rectangle()
                                    .strokeBorder(CilydeBrand.activeAccent(for: colorScheme).opacity(0.45), lineWidth: 1)
                            )
                    }

                    Spacer()

                    if let hottestTemp {
                        Text("PEAK \(unit.format(hottestTemp))")
                            .font(CilydeBrand.mono(9, weight: .medium))
                            .foregroundStyle(CilydeBrand.subText(for: colorScheme))
                    }

                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(CilydeBrand.dimText(for: colorScheme))
                        .rotationEffect(.degrees(sensorsExpanded ? 90 : 0))
                }
                .padding(.horizontal, 16)
                .frame(height: 38)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .focusEffectDisabled()
            .background(CilydeBrand.surface(for: colorScheme))

            if sensorsExpanded {
                InstrumentRule()

                if sensors.isEmpty {
                    Text("SAMPLING SENSORS…")
                        .font(CilydeBrand.mono(9.5))
                        .foregroundStyle(CilydeBrand.dimText(for: colorScheme))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .background(CilydeBrand.bed(for: colorScheme))
                } else {
                    let groups = groupedSensors(from: sensors)
                    LazyVStack(spacing: 0) {
                        ForEach(Array(groups.enumerated()), id: \.element.category) { idx, group in
                            let isExpanded = expandedSensorCategories.contains(group.category)
                            if idx > 0 {
                                InstrumentRule()
                                    .opacity(0.7)
                            }
                            SensorCategoryGroupRow(
                                group: group,
                                unit: unit,
                                isExpanded: isExpanded,
                                onToggleExpand: {
                                    withAnimation(reduceMotion ? nil : .snappy(duration: 0.22)) {
                                        if isExpanded {
                                            expandedSensorCategories.remove(group.category)
                                        } else {
                                            expandedSensorCategories.insert(group.category)
                                        }
                                    }
                                }
                            )

                            if isExpanded {
                                ForEach(Array(group.sensors.enumerated()), id: \.element.id) { sIdx, sensor in
                                    InstrumentRule()
                                        .opacity(sIdx == 0 ? 0.55 : 0.35)
                                    SensorMatrixRow(
                                        sensor: sensor,
                                        history: engine.sensorHistory[sensor.id] ?? [],
                                        unit: unit,
                                        indented: true
                                    )
                                }
                            }
                        }
                    }
                    .background(CilydeBrand.bed(for: colorScheme))
                }
            }
        }
    }

    // MARK: - 06 Footer

    private var footerSection: some View {
        HStack {
            footerAction(id: "settings", title: "SETTINGS") {
                onOpenSettings()
            }

            Spacer()

            CilydeWordmarkView(height: 10.5)
                .opacity(colorScheme == .dark ? 0.85 : 0.72)

            Spacer()

            footerAction(id: "quit", title: "QUIT") {
                onQuit()
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 36)
        .background(CilydeBrand.surface(for: colorScheme))
    }

    private func footerAction(id: String, title: String, action: @escaping () -> Void) -> some View {
        let isHovered = hoveredFooter == id
        return Button(action: action) {
            Text(title)
                .font(CilydeBrand.mono(9, weight: isHovered ? .bold : .medium))
                .tracking(1.1)
                .foregroundStyle(
                    isHovered
                        ? CilydeBrand.activeAccent(for: colorScheme)
                        : CilydeBrand.subText(for: colorScheme)
                )
                .padding(.vertical, 4)
                .padding(.horizontal, 2)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .onHover { hovering in
            hoveredFooter = hovering ? id : nil
        }
    }

    private func groupedSensors(from sensors: [ThermalSensor]) -> [SensorCategoryGroup] {
        let orderedCategories: [SensorCategory] = [.soc, .cpu, .gpu, .storage, .battery, .other]
        return orderedCategories.compactMap { category in
            let items = sensors
                .filter { $0.category == category }
                .sorted { lhs, rhs in
                    if lhs.temperatureCelsius != rhs.temperatureCelsius {
                        return lhs.temperatureCelsius > rhs.temperatureCelsius
                    }
                    return lhs.name < rhs.name
                }
            guard !items.isEmpty else { return nil }
            let avg = items.map(\.temperatureCelsius).reduce(0, +) / Double(items.count)
            let histories = items.compactMap { engine.sensorHistory[$0.id] }.filter { !$0.isEmpty }
            let avgHistory = Self.averageSeries(histories)
            return SensorCategoryGroup(
                category: category,
                sensors: items,
                averageTemp: avg,
                averageHistory: avgHistory
            )
        }
    }

    private static func averageSeries(_ seriesList: [[Double]]) -> [Double] {
        guard let maxLen = seriesList.map(\.count).max(), maxLen > 0 else { return [] }
        return (0..<maxLen).map { idx in
            let offsetFromEnd = maxLen - 1 - idx
            var sum = 0.0
            var count = 0
            for series in seriesList {
                let sIdx = series.count - 1 - offsetFromEnd
                if sIdx >= 0 {
                    sum += series[sIdx]
                    count += 1
                }
            }
            return count > 0 ? sum / Double(count) : 0.0
        }
    }

    private func shortFanLabel(for fan: FanInfo) -> String {
        let lower = fan.name.lowercased()
        if lower.contains("left") { return "L" }
        if lower.contains("right") { return "R" }
        return "F\(fan.index + 1)"
    }

    private static let rpmFormatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        return formatter
    }()

    private func formattedRPM(_ value: Int) -> String {
        Self.rpmFormatter.string(from: NSNumber(value: value)) ?? "\(value)"
    }
}

// MARK: - Fan Channel Row

private struct FanChannelView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @Namespace private var modeNamespace
    @State private var showMoreOptions = false

    let fan: FanInfo
    let shortCode: String
    let mode: FanControlMode
    let snapshot: ThermalSnapshot
    let unit: TemperatureUnit
    let shouldAnimate: Bool
    let isExpanded: Bool
    let onToggleExpand: () -> Void
    let onModeChange: (FanControlMode) -> Void

    private var modeTag: Int {
        switch mode {
        case .auto: return 0
        case .constant: return 1
        case .sensorCurve: return 2
        }
    }

    private var modeBadge: String {
        switch mode {
        case .auto: return "AUTO"
        case .constant(let rpm): return "FIXED · \(Int(rpm.rounded()))"
        case .sensorCurve(let config): return "SMART · \(unit.format(config.startTemp))"
        }
    }

    private var loadPercent: Int {
        Int((fan.normalizedLoad * 100.0).rounded())
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: onToggleExpand) {
                VStack(spacing: 9) {
                    HStack(alignment: .center, spacing: 10) {
                        // Crisp square channel badge
                        Text(shortCode)
                            .font(CilydeBrand.mono(10.5, weight: .bold))
                            .foregroundStyle(isExpanded ? CilydeBrand.ink : CilydeBrand.inkText(for: colorScheme))
                            .frame(width: 24, height: 24)
                            .background(isExpanded ? CilydeBrand.accentLime : CilydeBrand.bed(for: colorScheme))
                            .overlay(
                                Rectangle()
                                    .strokeBorder(
                                        isExpanded ? CilydeBrand.accentLime : CilydeBrand.ruleStrong(for: colorScheme),
                                        lineWidth: 1
                                    )
                            )

                        VStack(alignment: .leading, spacing: 2) {
                            Text(fan.name.uppercased())
                                .font(CilydeBrand.display(11.5, weight: .bold))
                                .tracking(0.8)
                                .foregroundStyle(CilydeBrand.inkText(for: colorScheme))
                            Text(modeBadge)
                                .font(CilydeBrand.mono(8.5, weight: .medium))
                                .tracking(0.8)
                                .foregroundStyle(
                                    modeTag == 0
                                        ? CilydeBrand.subText(for: colorScheme)
                                        : CilydeBrand.activeAccent(for: colorScheme)
                                )
                        }

                        Spacer()

                        VStack(alignment: .trailing, spacing: 1) {
                            HStack(alignment: .firstTextBaseline, spacing: 3) {
                                Text("\(Int(fan.actualRPM.rounded()))")
                                    .font(CilydeBrand.mono(17, weight: .bold))
                                    .foregroundStyle(CilydeBrand.inkText(for: colorScheme))
                                    .monospacedDigit()
                                Text("RPM")
                                    .font(CilydeBrand.mono(8, weight: .medium))
                                    .foregroundStyle(CilydeBrand.dimText(for: colorScheme))
                            }
                            Text("\(loadPercent)% LOAD")
                                .font(CilydeBrand.mono(8, weight: .semibold))
                                .tracking(0.6)
                                .foregroundStyle(CilydeBrand.spectrumColor(at: fan.normalizedLoad, scheme: colorScheme))
                        }

                        Image(systemName: "chevron.right")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(CilydeBrand.dimText(for: colorScheme))
                            .rotationEffect(.degrees(isExpanded ? 90 : 0))
                            .padding(.leading, 2)
                    }

                    // Full-width segmented LED tachometer bar
                    SegmentedTachometerBar(load: fan.normalizedLoad, segmentCount: 34)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 13)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .focusEffectDisabled()
            .background(isExpanded ? CilydeBrand.chassis(for: colorScheme) : CilydeBrand.surface(for: colorScheme))

            if isExpanded {
                VStack(alignment: .leading, spacing: 12) {
                    InstrumentRule()
                    modePicker
                    modeControls
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 14)
                .background(CilydeBrand.chassis(for: colorScheme))
            }
        }
    }

    private var modePicker: some View {
        let items: [(Int, String)] = [(0, "AUTO"), (1, "FIXED"), (2, "CURVE")]
        return HStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.0) { idx, item in
                let isSelected = modeTag == item.0
                if idx > 0 {
                    InstrumentVerticalRule()
                }
                Button {
                    withAnimation(reduceMotion ? nil : .snappy(duration: 0.2)) {
                        switch item.0 {
                        case 0:
                            onModeChange(.auto)
                        case 1:
                            onModeChange(.constant(rpm: max(fan.minRPM, fan.actualRPM)))
                        default:
                            let span = max(0, fan.maxRPM - fan.minRPM)
                            onModeChange(.sensorCurve(FanCurveConfig(
                                sensorID: FanCurveConfig.aggregateMaxSensorID,
                                startTemp: 45,
                                maxTemp: 75,
                                minRPMFloor: fan.minRPM + span * 0.25,
                                maxRPMCap: fan.maxRPM
                            )))
                        }
                    }
                } label: {
                    Text(item.1)
                        .font(CilydeBrand.mono(9, weight: isSelected ? .bold : .medium))
                        .tracking(1.0)
                        .foregroundStyle(
                            isSelected
                                ? (colorScheme == .dark ? CilydeBrand.ink : Color.white)
                                : CilydeBrand.subText(for: colorScheme)
                        )
                        .frame(maxWidth: .infinity)
                        .frame(height: 26)
                        .contentShape(Rectangle())
                        .background {
                            if isSelected {
                                Rectangle()
                                    .fill(CilydeBrand.activeAccent(for: colorScheme))
                                    .matchedGeometryEffect(id: "modeBlock", in: modeNamespace)
                            }
                        }
                }
                .buttonStyle(.plain)
                .focusEffectDisabled()
            }
        }
        .background(CilydeBrand.bed(for: colorScheme))
        .overlay(Rectangle().strokeBorder(CilydeBrand.rule(for: colorScheme), lineWidth: 1))
    }

    @ViewBuilder
    private var modeControls: some View {
        switch mode {
        case .auto:
            Text("SYSTEM FIRMWARE REGULATES THIS CHANNEL AUTOMATICALLY.")
                .font(CilydeBrand.mono(9))
                .tracking(0.4)
                .foregroundStyle(CilydeBrand.dimText(for: colorScheme))

        case .constant(let rpm):
            VStack(spacing: 6) {
                HStack {
                    Text("TARGET SPEED")
                        .font(CilydeBrand.mono(8.5, weight: .semibold))
                        .tracking(0.9)
                        .foregroundStyle(CilydeBrand.subText(for: colorScheme))
                    Spacer()
                    AnimatedNumber(
                        "\(Int(rpm.rounded())) RPM",
                        font: CilydeBrand.mono(10.5, weight: .bold),
                        color: CilydeBrand.activeAccent(for: colorScheme)
                    )
                }
                TactileSlider(
                    value: Binding(
                        get: { rpm },
                        set: { onModeChange(.constant(rpm: $0)) }
                    ),
                    in: fan.minRPM...max(fan.minRPM + 100, fan.maxRPM),
                    step: 50,
                    accent: colorScheme == .dark ? CilydeBrand.accentLime : Color(red: 0x4D / 255.0, green: 0x7C / 255.0, blue: 0x0F / 255.0)
                )
            }

        case .sensorCurve(let config):
            let currentTemp = FanPresetFactory.resolveTemperature(for: config.sensorID, in: snapshot)
            VStack(alignment: .leading, spacing: 10) {
                CurveGraphView(
                    config: config,
                    minRPM: fan.minRPM,
                    maxRPM: fan.maxRPM,
                    currentTemp: currentTemp,
                    shouldAnimate: shouldAnimate,
                    onUpdateConfig: { updated in
                        onModeChange(.sensorCurve(updated))
                    }
                )

                VStack(spacing: 4) {
                    HStack {
                        Text("MIN FLOOR")
                            .font(CilydeBrand.mono(8.5, weight: .semibold))
                            .tracking(0.9)
                            .foregroundStyle(CilydeBrand.subText(for: colorScheme))
                        Spacer()
                        AnimatedNumber(
                            "\(Int(config.minRPMFloor.rounded())) RPM",
                            font: CilydeBrand.mono(10, weight: .bold),
                            color: CilydeBrand.inkText(for: colorScheme)
                        )
                    }
                    TactileSlider(
                        value: Binding(
                            get: { config.minRPMFloor },
                            set: { val in
                                var updated = config
                                updated.minRPMFloor = min(updated.maxRPMCap - 200, val)
                                onModeChange(.sensorCurve(updated))
                            }
                        ),
                        in: fan.minRPM...max(fan.minRPM + 100, fan.maxRPM - 200),
                        step: 50,
                        accent: CilydeBrand.glitchCyan
                    )
                }

                Button {
                    withAnimation(reduceMotion ? nil : .snappy(duration: 0.2)) {
                        showMoreOptions.toggle()
                    }
                } label: {
                    HStack(spacing: 5) {
                        Text("PARAMETERS")
                            .font(CilydeBrand.mono(8.5, weight: .semibold))
                            .tracking(0.9)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 8, weight: .bold))
                            .rotationEffect(.degrees(showMoreOptions ? 90 : 0))
                    }
                    .foregroundStyle(CilydeBrand.subText(for: colorScheme))
                    .padding(.vertical, 2)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .focusEffectDisabled()

                if showMoreOptions {
                    VStack(spacing: 8) {
                        HStack {
                            Text("SOURCE")
                                .font(CilydeBrand.mono(8.5, weight: .semibold))
                                .tracking(0.9)
                                .foregroundStyle(CilydeBrand.subText(for: colorScheme))
                            Spacer()
                            Picker("Follow", selection: Binding(
                                get: { config.sensorID },
                                set: { newID in
                                    var updated = config
                                    updated.sensorID = newID
                                    onModeChange(.sensorCurve(updated))
                                }
                            )) {
                                Text("Chip").tag(FanCurveConfig.aggregateMaxSensorID)
                                Text("Processor").tag(FanCurveConfig.aggregateCPUAvgSensorID)
                                Text("Graphics").tag(FanCurveConfig.aggregateGPUMaxSensorID)
                            }
                            .labelsHidden()
                            .frame(maxWidth: 140)
                        }

                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("START \(unit.format(config.startTemp))")
                                    .font(CilydeBrand.mono(8.5, weight: .semibold))
                                    .foregroundStyle(CilydeBrand.spectrumColor(at: 0.0, scheme: colorScheme))
                                TactileSlider(
                                    value: Binding(
                                        get: { config.startTemp },
                                        set: { val in
                                            var updated = config
                                            updated.startTemp = min(updated.maxTemp - 5, val)
                                            onModeChange(.sensorCurve(updated))
                                        }
                                    ),
                                    in: 35...70,
                                    step: 1,
                                    accent: CilydeBrand.glitchCyan
                                )
                            }

                            VStack(alignment: .leading, spacing: 3) {
                                Text("PEAK \(unit.format(config.maxTemp))")
                                    .font(CilydeBrand.mono(8.5, weight: .semibold))
                                    .foregroundStyle(CilydeBrand.spectrumColor(at: 1.0, scheme: colorScheme))
                                TactileSlider(
                                    value: Binding(
                                        get: { config.maxTemp },
                                        set: { val in
                                            var updated = config
                                            updated.maxTemp = max(updated.startTemp + 5, val)
                                            onModeChange(.sensorCurve(updated))
                                        }
                                    ),
                                    in: 60...95,
                                    step: 1,
                                    accent: CilydeBrand.glitchPink
                                )
                            }
                        }
                    }
                    .padding(.top, 2)
                }
            }
        }
    }
}

// MARK: - Sensor Category Group Row

private struct SensorCategoryGroup {
    let category: SensorCategory
    let sensors: [ThermalSensor]
    let averageTemp: Double
    let averageHistory: [Double]
}

private struct SensorCategoryGroupRow: View {
    @Environment(\.colorScheme) private var colorScheme
    let group: SensorCategoryGroup
    let unit: TemperatureUnit
    let isExpanded: Bool
    let onToggleExpand: () -> Void

    private var badgeColor: Color {
        CilydeBrand.thermalColor(for: group.averageTemp, scheme: colorScheme)
    }

    var body: some View {
        Button(action: onToggleExpand) {
            HStack(spacing: 10) {
                Rectangle()
                    .fill(badgeColor)
                    .frame(width: 5, height: 5)

                HStack(spacing: 6) {
                    Text(group.category.rawValue.uppercased())
                        .font(CilydeBrand.mono(10, weight: .bold))
                        .tracking(0.8)
                        .foregroundStyle(CilydeBrand.inkText(for: colorScheme))

                    Text("\(group.sensors.count)")
                        .font(CilydeBrand.mono(8.5, weight: .semibold))
                        .foregroundStyle(CilydeBrand.subText(for: colorScheme))
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .overlay(
                            Rectangle()
                                .strokeBorder(CilydeBrand.rule(for: colorScheme), lineWidth: 1)
                        )
                }

                Spacer()

                SparklineView(samples: group.averageHistory, color: badgeColor, width: 48, height: 14, showFill: false)

                Text(unit.format(group.averageTemp, decimals: 1))
                    .font(CilydeBrand.mono(10, weight: .bold))
                    .foregroundStyle(badgeColor)
                    .frame(width: 48, alignment: .trailing)

                Image(systemName: "chevron.right")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(CilydeBrand.dimText(for: colorScheme))
                    .rotationEffect(.degrees(isExpanded ? 90 : 0))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .background(isExpanded ? CilydeBrand.surface(for: colorScheme).opacity(0.6) : Color.clear)
    }
}

// MARK: - Sensor Matrix Row

private struct SensorMatrixRow: View {
    @Environment(\.colorScheme) private var colorScheme
    let sensor: ThermalSensor
    let history: [Double]
    let unit: TemperatureUnit
    var indented: Bool = false

    private var badgeColor: Color {
        CilydeBrand.thermalColor(for: sensor.temperatureCelsius, scheme: colorScheme)
    }

    var body: some View {
        HStack(spacing: 10) {
            Rectangle()
                .fill(badgeColor)
                .frame(width: 4, height: 4)

            Text(sensor.name)
                .font(CilydeBrand.mono(10))
                .foregroundStyle(CilydeBrand.inkText(for: colorScheme))
                .lineLimit(1)
                .truncationMode(.tail)

            Spacer()

            SparklineView(samples: history, color: badgeColor, width: 48, height: 14, showFill: false)

            Text(unit.format(sensor.temperatureCelsius, decimals: 1))
                .font(CilydeBrand.mono(10, weight: .semibold))
                .foregroundStyle(badgeColor)
                .frame(width: 48, alignment: .trailing)
        }
        .padding(.leading, indented ? 28 : 16)
        .padding(.trailing, indented ? 30 : 16)
        .padding(.vertical, 6)
    }
}
