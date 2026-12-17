import AppKit
import SwiftUI

struct ControlCenterView: View {
    @ObservedObject var model: AppModel

    private let canvas = Color(red: 0.11, green: 0.12, blue: 0.16)

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header
                if !model.banner.isEmpty {
                    banner
                }
                toggles
                presets
                scenes
                sliders
                timeOfDay
                weather
                wallpapers
                toys
                license
                footer
            }
            .padding(16)
        }
        .frame(width: 372, height: 640)
        .background(canvas)
        .preferredColorScheme(.dark)
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: "snowflake")
                .font(.system(size: 22, weight: .semibold))
                .foregroundColor(Color(red: 0.75, green: 0.88, blue: 1))
            VStack(alignment: .leading, spacing: 2) {
                Text("CozyDesktop")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(Color.white)
                Text("Weather, snow, and a softer desktop")
                    .font(.system(size: 11))
                    .foregroundColor(Color.white.opacity(0.55))
            }
            Spacer()
        }
    }

    private var banner: some View {
        Text(model.banner)
            .font(.system(size: 12))
            .foregroundColor(Color.white)
            .fixedSize(horizontal: false, vertical: true)
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.white.opacity(0.08))
            .cornerRadius(8)
    }

    private var toggles: some View {
        VStack(alignment: .leading, spacing: 8) {
            CozySwitch(title: "CozyDesktop", subtitle: "Show the desktop overlay", isOn: Binding(
                get: { model.enabled },
                set: { model.setEnabled($0) }
            ))
            CozySwitch(title: "Battery Saver", subtitle: "15 fps and fewer particles", isOn: Binding(
                get: { model.batterySaver },
                set: { model.setBatterySaver($0) }
            ))
            CozySwitch(title: "Auto-pause in Fullscreen", subtitle: "Rest while a fullscreen app is frontmost", isOn: Binding(
                get: { model.pauseInFullscreen },
                set: { model.setPauseInFullscreen($0) }
            ))
            CozySwitch(title: "Sound", subtitle: "Fireplace crackle and snowman chime", isOn: Binding(
                get: { model.soundEnabled },
                set: { model.setSound($0) }
            ))
        }
        .padding(10)
        .background(Color.white.opacity(0.04))
        .cornerRadius(12)
    }

    private var presets: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle("Presets")
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                ForEach(CozyPreset.allCases) { preset in
                    CozyActionButton(title: preset.title, systemImage: preset.symbol) {
                        model.applyPreset(preset)
                    }
                }
            }
        }
    }

    private var scenes: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle("Scenes")
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                ForEach(WeatherScene.allCases) { scene in
                    Button(action: { model.setScene(scene) }) {
                        HStack(spacing: 6) {
                            Image(systemName: scene.symbol)
                            Text(scene.title)
                                .lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(Color.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 7)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: 8)
                                .fill(model.scene == scene ? Color(red: 0.32, green: 0.5, blue: 0.86) : Color.white.opacity(0.06))
                        )
                    }
                    .buttonStyle(PlainButtonStyle())
                }
            }
        }
    }

    private var sliders: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Intensity")
                    .foregroundColor(Color.white)
                Spacer()
                Text("\(Int(model.intensity * 100))%")
                    .foregroundColor(Color.white.opacity(0.6))
                    .monospacedDigit()
            }
            .font(.system(size: 12, weight: .semibold))
            Slider(value: Binding(get: { model.intensity }, set: { model.setIntensity($0) }), in: 0...1)
            HStack {
                Text("Wind")
                    .foregroundColor(Color.white)
                Spacer()
                Text(windLabel)
                    .foregroundColor(Color.white.opacity(0.6))
                    .monospacedDigit()
            }
            .font(.system(size: 12, weight: .semibold))
            Slider(value: Binding(get: { model.wind }, set: { model.setWind($0) }), in: -1...1)
        }
        .padding(10)
        .background(Color.white.opacity(0.04))
        .cornerRadius(12)
    }

    private var timeOfDay: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle("Time of Day")
            Text(model.timeChoice == .auto ? "Live clock · \(model.phaseLabel)" : "Preview · \(model.phaseLabel)")
                .font(.system(size: 12))
                .foregroundColor(Color.white.opacity(0.7))
            Picker("Time", selection: Binding(get: { model.timeChoice }, set: { model.setTimeChoice($0) })) {
                ForEach(TimeOfDayChoice.allCases) { choice in
                    Text(choice.title).tag(choice)
                }
            }
            .pickerStyle(SegmentedPickerStyle())
            CozySwitch(
                title: "Dynamic Time Wallpaper",
                subtitle: "Restyle the selected bundled wallpaper for the hour",
                isOn: Binding(get: { model.dynamicWallpaper }, set: { model.setDynamicWallpaper($0) })
            )
            CozySwitch(
                title: "Small City & Walkers",
                subtitle: "Skyline, streetlamps, and people along the snowbank",
                isOn: Binding(get: { model.walkersOn }, set: { model.setWalkers($0) })
            )
            if model.walkersOn {
                Picker("Crowd", selection: Binding(get: { model.walkerDensity }, set: { model.setWalkerDensity($0) })) {
                    ForEach(WalkerDensity.allCases) { density in
                        Text(density.title).tag(density)
                    }
                }
                .pickerStyle(SegmentedPickerStyle())
            }
        }
    }

    private var weather: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle("Live City Weather")
            Text(model.weatherDetail)
                .font(.system(size: 12))
                .foregroundColor(Color.white.opacity(0.78))
                .fixedSize(horizontal: false, vertical: true)
            if !model.updatedLabel.isEmpty {
                Text(model.updatedLabel)
                    .font(.system(size: 11))
                    .foregroundColor(Color.white.opacity(0.45))
            }
            HStack(spacing: 8) {
                TextField("Paris, Tokyo, Montreal…", text: $model.cityQuery)
                    .textFieldStyle(PlainTextFieldStyle())
                    .padding(8)
                    .background(Color.white.opacity(0.08))
                    .cornerRadius(8)
                    .foregroundColor(Color.white)
                    .onSubmit { model.searchCity() }
                CozyActionButton(title: model.weatherBusy ? "…" : "Search", systemImage: nil) {
                    model.searchCity()
                }
                .frame(width: 96)
            }
            CozySwitch(title: "Match local weather", subtitle: "Map the forecast onto a scene", isOn: $model.matchWeather)
            ForEach(model.searchResults) { city in
                Button(action: { model.select(city: city) }) {
                    HStack {
                        Text(city.placeLine)
                            .foregroundColor(Color.white)
                            .lineLimit(1)
                        Spacer()
                    }
                    .font(.system(size: 12))
                    .padding(.vertical, 4)
                }
                .buttonStyle(PlainButtonStyle())
            }
        }
    }

    private var wallpapers: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle("Wallpapers")
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                ForEach(WallpaperManager.catalog) { spec in
                    wallpaperButton(spec)
                }
            }
            CozyActionButton(title: "Restore Original Wallpaper", systemImage: "arrow.uturn.backward") {
                model.restoreWallpaper()
            }
        }
    }

    private var toys: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle("Toys")
            Text("Hold the Option key and drag to roll a snowball. Release to drop it. Stack three to build a snowman with a hat, scarf, and carrot nose.")
                .font(.system(size: 11))
                .foregroundColor(Color.white.opacity(0.55))
                .fixedSize(horizontal: false, vertical: true)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                CozyActionButton(title: "Bury Desktop", systemImage: "snowflake") { model.buryDesktop() }
                CozyActionButton(title: "Send Snowplough", systemImage: "arrow.right") { model.sendPlough() }
            }
            CozySwitch(title: "Freeze Screen", subtitle: "Scrape with the pointer. Double-click to thaw.", isOn: Binding(
                get: { model.freezeOn },
                set: { model.setFreeze($0) }
            ))
            CozySwitch(title: "Light Fireplace", subtitle: "Flames, embers, crackle, and melting snow", isOn: Binding(
                get: { model.fireplaceOn },
                set: { model.setFireplace($0) }
            ))
            CozySwitch(title: "Fairy Lights", subtitle: "Strung along open window tops", isOn: Binding(
                get: { model.fairyLightsOn },
                set: { model.setFairy($0) }
            ))
            if model.fairyLightsOn {
                Picker("Lights", selection: Binding(get: { model.fairyMode }, set: { model.setFairyMode($0) })) {
                    ForEach(FairyMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(SegmentedPickerStyle())
            }
            HStack(spacing: 8) {
                CozyActionButton(title: "Clear Snowmen", systemImage: "trash") { model.clearSnowmen() }
                CozyActionButton(title: "Reset Snow", systemImage: "arrow.counterclockwise") { model.resetSnow() }
            }
            Text("Shake the pointer quickly for a snow-globe swirl. A fast window shake spills its snowdrift.")
                .font(.system(size: 11))
                .foregroundColor(Color.white.opacity(0.45))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var license: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle("License")
            if LicenseManager.testingUnlocked {
                Text("This build is unlocked for local testing. Set LicenseManager.testingUnlocked to false before a paid release.")
                    .font(.system(size: 11))
                    .foregroundColor(Color.white.opacity(0.55))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(model.licenseMessage)
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(Color.white.opacity(0.85))
                .fixedSize(horizontal: false, vertical: true)
            TextField("Lemon Squeezy license key", text: $model.licenseKey)
                .textFieldStyle(PlainTextFieldStyle())
                .padding(8)
                .background(Color.white.opacity(0.08))
                .cornerRadius(8)
                .foregroundColor(Color.white)
            CozyActionButton(title: model.licenseBusy ? "Activating…" : "Activate", systemImage: "key") {
                model.activateLicense()
            }
            .disabled(model.licenseBusy)
            .opacity(model.licenseBusy ? 0.6 : 1.0)
        }
    }

    private var footer: some View {
        VStack(spacing: 8) {
            Text("CozyDesktop \(model.version)")
                .font(.system(size: 11))
                .foregroundColor(Color.white.opacity(0.35))
            CozyActionButton(title: "Quit CozyDesktop", systemImage: "power") {
                model.quit()
            }
        }
    }

    private var windLabel: String {
        if abs(model.wind) < 0.05 { return "Calm" }
        let direction = model.wind > 0 ? "Right" : "Left"
        return "\(direction) \(Int(abs(model.wind) * 100))"
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.system(size: 11, weight: .bold))
            .foregroundColor(Color.white.opacity(0.42))
    }

    private func wallpaperButton(_ spec: WallpaperSpec) -> some View {
        let selected = model.appliedWallpaperID == spec.id
        let image = model.thumbs.first { $0.id == spec.id }?.image
        return Button(action: { model.applyWallpaper(spec) }) {
            VStack(alignment: .leading, spacing: 4) {
                ZStack {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color.white.opacity(0.06))
                    if let image = image {
                        Image(nsImage: image)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                    }
                }
                .frame(height: 52)
                .clipped()
                .cornerRadius(6)
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(selected ? Color.white : Color.clear, lineWidth: 2)
                )
                Text(spec.title)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(Color.white.opacity(0.8))
                    .lineLimit(1)
            }
        }
        .buttonStyle(PlainButtonStyle())
    }
}

struct CozySwitch: View {
    let title: String
    var subtitle: String?
    @Binding var isOn: Bool

    var body: some View {
        Button(action: { isOn.toggle() }) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(Color.white)
                    if let subtitle = subtitle {
                        Text(subtitle)
                            .font(.system(size: 11))
                            .foregroundColor(Color.white.opacity(0.5))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 8)
                ZStack(alignment: isOn ? .trailing : .leading) {
                    Capsule()
                        .fill(isOn ? Color(red: 0.36, green: 0.62, blue: 0.98) : Color.white.opacity(0.18))
                        .frame(width: 40, height: 24)
                    Circle()
                        .fill(Color.white)
                        .frame(width: 18, height: 18)
                        .padding(3)
                }
                .frame(width: 40, height: 24)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PlainButtonStyle())
        .accessibilityLabel(Text(title))
    }
}

struct CozyActionButton: View {
    let title: String
    var systemImage: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let systemImage = systemImage {
                    Image(systemName: systemImage)
                }
                Text(title)
                    .lineLimit(1)
            }
            .font(.system(size: 12, weight: .semibold))
            .foregroundColor(Color.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .padding(.horizontal, 6)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color.white.opacity(0.08))
            )
        }
        .buttonStyle(PlainButtonStyle())
    }
}
