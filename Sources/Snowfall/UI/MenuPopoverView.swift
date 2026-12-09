import SwiftUI
import ServiceManagement
import SnowfallCore

struct MenuPopoverView: View {
    @ObservedObject var settings: SnowSettings
    let snowmanCount: Int
    let onAddSnowman: () -> Void
    let onSendPlow: () -> Void
    let onTriggerGust: () -> Void
    let onMeltSnow: () -> Void
    let onClearSnowmen: () -> Void
    let onClose: () -> Void
    let onQuit: () -> Void

    @State private var launchAtLogin: Bool = (SMAppService.mainApp.status == .enabled)

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            // Header
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [Color(red: 0.16, green: 0.45, blue: 0.85), Color(red: 0.08, green: 0.24, blue: 0.52)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 32, height: 32)
                    Image(systemName: "snowflake")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white)
                }

                VStack(alignment: .leading, spacing: 1) {
                    Text("Snowfall")
                        .font(.headline)
                    Text(statusSubtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Toggle("", isOn: $settings.isSnowing)
                    .toggleStyle(.switch)
                    .labelsHidden()

                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 22, height: 22)
                        .background(Color.primary.opacity(0.08), in: Circle())
                }
                .buttonStyle(.plain)
                .help("Close panel")
            }

            // Direct interaction hint card
            HStack(alignment: .top, spacing: 8) {
                Text("⛄")
                    .font(.system(size: 16))
                Text("Grab snow directly from the bottom or windows and drag to roll snowballs. Stack 3 to build a Snowman — right-click a Snowman to dress it up.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 9, style: .continuous))

            Divider()

            // Layer Mode
            VStack(alignment: .leading, spacing: 5) {
                Text("Display Layer")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                Picker("Layer", selection: $settings.layerMode) {
                    ForEach(LayerMode.allCases) { mode in
                        Text(mode == .overWindows ? "Over Everything" : "Behind Windows").tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                Text(settings.layerMode.subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            // Sliders
            VStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Label("Snowfall Intensity", systemImage: "cloud.snow")
                            .font(.caption.weight(.medium))
                        Spacer()
                        Text(intensityLabel)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Slider(value: $settings.intensity, in: 0.25...1.6)
                }

                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Label("Winter Wind", systemImage: "wind")
                            .font(.caption.weight(.medium))
                        Spacer()
                        Text(windLabel)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Slider(value: $settings.windStrength, in: -0.9...0.9)
                }
            }

            Divider()

            // Features Grid
            VStack(spacing: 5) {
                toggleRow("Window-Top Snow", systemImage: "macwindow", isOn: $settings.accumulateOnWindows)
                    .disabled(settings.layerMode == .behindWindows)
                toggleRow("Hanging Icicles", systemImage: "sparkles", isOn: $settings.showIcicles)
                    .disabled(settings.layerMode == .behindWindows || !settings.accumulateOnWindows)
                toggleRow("Ground Snowbank", systemImage: "mountain.2", isOn: $settings.accumulateOnGround)
                toggleRow("Cursor Swirl & Eye Tracking", systemImage: "cursorarrow.motionlines", isOn: $settings.cursorInteraction)
                toggleRow("Natural Wind Gusts", systemImage: "wind.snow", isOn: $settings.autoGusts)
                toggleRow("Keep Snow Above Dock", systemImage: "dock.rectangle", isOn: $settings.respectDock)
                toggleRow(
                    "Snow in Full Screen",
                    systemImage: "arrow.up.left.and.arrow.down.right",
                    isOn: Binding(
                        get: { !settings.bottomOnlyInFullScreen },
                        set: { settings.bottomOnlyInFullScreen = !$0 }
                    )
                )
                .help("Turn on so snow keeps falling even when an app is in full screen")
                toggleRow("Snowplow Truck", systemImage: "car.side", isOn: $settings.enableBulldozer)
                if settings.enableBulldozer {
                    toggleRow("Auto-Plow at Snow Limit", systemImage: "repeat", isOn: $settings.autoPlowSnow)
                    if settings.autoPlowSnow {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack {
                                Label("Snow Height Limit", systemImage: "ruler")
                                    .font(.caption)
                                Spacer()
                                Text("\(Int(settings.plowHeightLimit)) pt")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Slider(value: $settings.plowHeightLimit, in: 18...58, step: 2)
                        }
                    }
                }
            }

            // Refresh & Launch at Login
            HStack {
                Text("Frame Rate")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Picker("FPS", selection: $settings.fpsMode) {
                    ForEach(FPSMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                .labelsHidden()
                .frame(width: 128)
            }

            Toggle(isOn: Binding(
                get: { launchAtLogin },
                set: { newValue in
                    setLaunchAtLogin(newValue)
                }
            )) {
                Label("Launch at Login", systemImage: "power")
                    .font(.caption)
            }
            .toggleStyle(.checkbox)

            Divider()

            // Quick Actions Footer
            HStack(spacing: 6) {
                Button(action: onAddSnowman) {
                    Text("⛄ Add")
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(.bordered)
                .help("Drop a Snowman (⌥⌘S)")

                Button(action: onSendPlow) {
                    Text("🚜 Plow")
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(.bordered)
                .help("Send Snowplow Across Screen (⌥⌘P)")

                Button(action: onTriggerGust) {
                    Label("Gust", systemImage: "wind")
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(.bordered)
                .help("Trigger Wind Gust (⌥⌘G)")

                Button(action: onMeltSnow) {
                    Label("Melt", systemImage: "sun.max")
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(.bordered)

                if snowmanCount > 0 {
                    Button(action: onClearSnowmen) {
                        Image(systemName: "trash")
                            .font(.caption)
                    }
                    .buttonStyle(.bordered)
                    .help("Clear all snowmen")
                }

                Spacer()

                Button("Quit", action: onQuit)
                    .buttonStyle(.borderless)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .frame(width: 316)
    }

    private func toggleRow(_ title: String, systemImage: String, isOn: Binding<Bool>) -> some View {
        HStack(spacing: 8) {
            Label(title, systemImage: systemImage)
                .font(.caption)
            Spacer()
            Toggle("", isOn: isOn)
                .toggleStyle(.switch)
                .controlSize(.mini)
                .labelsHidden()
        }
    }

    private var statusSubtitle: String {
        if !settings.isSnowing { return "Paused" }
        return snowmanCount == 0
            ? "Active across your Mac"
            : "\(snowmanCount) snowman\(snowmanCount == 1 ? "" : "s") on screen"
    }

    private var intensityLabel: String {
        switch settings.intensity {
        case ..<0.55: return "Light Flurries"
        case ..<1.05: return "Cozy"
        case ..<1.35: return "Heavy"
        default: return "Blizzard"
        }
    }

    private var windLabel: String {
        if abs(settings.windStrength) < 0.12 { return "Calm" }
        return settings.windStrength > 0 ? "Eastward" : "Westward"
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            launchAtLogin = (SMAppService.mainApp.status == .enabled)
        } catch {
            launchAtLogin = false
        }
    }
}
