import AppKit
import Combine

enum WeatherScene: String, CaseIterable, Identifiable {
    case snow
    case rain
    case storm
    case leaves
    case petals
    case fireflies
    case meteors
    case mist
    case clouds
    case clear

    var id: String { rawValue }

    var title: String {
        switch self {
        case .snow: return "Snow"
        case .rain: return "Rain"
        case .storm: return "Storm"
        case .leaves: return "Autumn Leaves"
        case .petals: return "Cherry Petals"
        case .fireflies: return "Fireflies"
        case .meteors: return "Meteors"
        case .mist: return "Mist"
        case .clouds: return "Clouds"
        case .clear: return "Clear"
        }
    }

    var symbol: String {
        switch self {
        case .snow: return "snowflake"
        case .rain: return "cloud.rain"
        case .storm: return "cloud.bolt.rain"
        case .leaves: return "leaf"
        case .petals: return "sparkles"
        case .fireflies: return "sparkle"
        case .meteors: return "star.fill"
        case .mist: return "cloud.fog"
        case .clouds: return "cloud"
        case .clear: return "sun.max"
        }
    }
}

enum FairyMode: String, CaseIterable, Identifiable {
    case warmWhite
    case festive
    case twinkle

    var id: String { rawValue }

    var title: String {
        switch self {
        case .warmWhite: return "Warm White"
        case .festive: return "Festive"
        case .twinkle: return "Twinkle"
        }
    }
}

enum CozyPreset: String, CaseIterable, Identifiable {
    case cozyNight
    case snowDay
    case quietRain
    case springPetals
    case clear

    var id: String { rawValue }

    var title: String {
        switch self {
        case .cozyNight: return "Cozy Night"
        case .snowDay: return "Snow Day"
        case .quietRain: return "Quiet Rain"
        case .springPetals: return "Spring Petals"
        case .clear: return "Clear"
        }
    }

    var symbol: String {
        switch self {
        case .cozyNight: return "moon.stars"
        case .snowDay: return "snowflake"
        case .quietRain: return "cloud.drizzle"
        case .springPetals: return "leaf"
        case .clear: return "sun.max"
        }
    }
}

final class AppModel: ObservableObject {
    @Published var enabled = true
    @Published var batterySaver = false
    @Published var pauseInFullscreen = true
    @Published var soundEnabled = true
    @Published var scene: WeatherScene = .snow
    @Published var intensity: Double = 0.65
    @Published var wind: Double = 0.15
    @Published var fairyLightsOn = false
    @Published var fairyMode: FairyMode = .warmWhite
    @Published var fireplaceOn = false
    @Published var freezeOn = false
    @Published var walkersOn = true
    @Published var walkerDensity: WalkerDensity = .normal
    @Published var timeChoice: TimeOfDayChoice = .auto
    @Published var dynamicWallpaper = true
    @Published var phaseLabel = "Day"
    @Published var matchWeather = false
    @Published var cityQuery = ""
    @Published var searchResults: [GeoCity] = []
    @Published var weatherBusy = false
    @Published var weatherDetail = "Search a city to sync the scene with local weather."
    @Published var updatedLabel = ""
    @Published var temperatureText = ""
    @Published var banner = ""
    @Published var licenseKey = ""
    @Published var licenseMessage = ""
    @Published var licenseBusy = false
    @Published var licenseActivated = false
    @Published var appliedWallpaperID = ""
    @Published var thumbs: [WallpaperThumb] = []

    weak var controller: DesktopController?

    var selectedLat: Double?
    var selectedLon: Double?
    var selectedCityName = ""

    private var bannerUntil: Date?
    private var ready = false
    private var wallpaperToken = 0
    private var appliedPhase: TimeOfDayPhase?
    private var cancellables = Set<AnyCancellable>()
    private let weatherClient = WeatherClient()

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.timeStyle = .short
        formatter.dateStyle = .none
        return formatter
    }()

    var version: String {
        let value = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        return value ?? "1.0.0"
    }

    var featuresUnlocked: Bool {
        LicenseManager.testingUnlocked || licenseActivated
    }

    var effectivelyEnabled: Bool {
        enabled && featuresUnlocked
    }

    var resolvedPhase: TimeOfDayPhase {
        timeChoice.resolve()
    }

    init() {
        load()
        if LicenseManager.testingUnlocked {
            licenseMessage = "Unlocked for local testing."
        } else if licenseActivated {
            licenseMessage = "License active."
        } else {
            licenseMessage = "Enter a Lemon Squeezy license key."
        }
        ready = true
        objectWillChange
            .debounce(for: .milliseconds(250), scheduler: RunLoop.main)
            .sink { [weak self] _ in
                self?.save()
            }
            .store(in: &cancellables)
    }

    func attach(_ controller: DesktopController) {
        self.controller = controller
    }

    func setEnabled(_ on: Bool) {
        if on && !featuresUnlocked {
            enabled = false
            setBanner("Activate a CozyDesktop license to turn the overlay on.")
            controller?.runtimeChanged()
            return
        }
        enabled = on
        controller?.runtimeChanged()
    }

    func setBatterySaver(_ on: Bool) {
        batterySaver = on
        controller?.runtimeChanged()
    }

    func setPauseInFullscreen(_ on: Bool) {
        pauseInFullscreen = on
        controller?.runtimeChanged()
    }

    func setSound(_ on: Bool) {
        soundEnabled = on
        controller?.runtimeChanged()
    }

    func setFireplace(_ on: Bool) {
        fireplaceOn = on
        controller?.runtimeChanged()
    }

    func setFairy(_ on: Bool) {
        fairyLightsOn = on
    }

    func setFairyMode(_ mode: FairyMode) {
        fairyMode = mode
    }

    func setFreeze(_ on: Bool) {
        freezeOn = on
    }

    func setWalkers(_ on: Bool) {
        walkersOn = on
    }

    func setWalkerDensity(_ density: WalkerDensity) {
        walkerDensity = density
    }

    func setTimeChoice(_ choice: TimeOfDayChoice) {
        timeChoice = choice
        refreshTimeOfDay(forceWallpaper: true)
    }

    func setDynamicWallpaper(_ on: Bool) {
        dynamicWallpaper = on
        if on {
            refreshTimeOfDay(forceWallpaper: true)
        }
    }

    func refreshTimeOfDay(forceWallpaper: Bool = false) {
        let phase = resolvedPhase
        phaseLabel = phase.title
        guard dynamicWallpaper, !appliedWallpaperID.isEmpty else { return }
        guard let spec = WallpaperManager.catalog.first(where: { $0.id == appliedWallpaperID }) else { return }
        if !forceWallpaper && appliedPhase == phase { return }
        appliedPhase = phase
        wallpaperToken += 1
        let token = wallpaperToken
        DispatchQueue.global(qos: .utility).async {
            let url = TimeWallpaper.cachedFile(for: spec, phase: phase)
            DispatchQueue.main.async { [weak self] in
                guard let self = self, token == self.wallpaperToken, let url = url else { return }
                do {
                    try WallpaperManager.setDesktop(url)
                } catch {
                    self.setBanner(error.localizedDescription)
                }
            }
        }
    }

    func setIntensity(_ value: Double) {
        intensity = cozyClampDouble(value, 0, 1)
        matchWeather = false
    }

    func setWind(_ value: Double) {
        wind = cozyClampDouble(value, -1, 1)
        matchWeather = false
    }

    func setScene(_ next: WeatherScene) {
        scene = next
        matchWeather = false
        controller?.configurationChanged(sceneDidChange: true)
    }

    func applyPreset(_ preset: CozyPreset) {
        matchWeather = false
        switch preset {
        case .cozyNight:
            scene = .snow
            intensity = 0.62
            wind = 0.08
            fairyLightsOn = true
            fairyMode = .warmWhite
            fireplaceOn = true
            freezeOn = false
            walkersOn = true
        case .snowDay:
            scene = .snow
            intensity = 0.9
            wind = 0.55
            fairyLightsOn = false
            fireplaceOn = false
            freezeOn = false
            walkersOn = true
        case .quietRain:
            scene = .rain
            intensity = 0.42
            wind = 0.12
            fairyLightsOn = false
            fireplaceOn = false
            freezeOn = false
            walkersOn = false
        case .springPetals:
            scene = .petals
            intensity = 0.64
            wind = 0.22
            fairyLightsOn = false
            fireplaceOn = false
            freezeOn = false
            walkersOn = false
        case .clear:
            scene = .clear
            intensity = 0
            wind = 0
            fairyLightsOn = false
            fireplaceOn = false
            freezeOn = false
            walkersOn = false
            controller?.resetSnow()
        }
        controller?.configurationChanged(sceneDidChange: true)
    }

    func buryDesktop() {
        scene = .snow
        intensity = max(intensity, 0.92)
        matchWeather = false
        controller?.configurationChanged(sceneDidChange: true)
        controller?.bury()
        setBanner("Heavy snow is burying the desktop.")
    }

    func sendPlough() {
        controller?.sendPlough()
        setBanner("The snowplough is clearing the dock.")
    }

    func clearSnowmen() {
        controller?.clearSnowmen()
    }

    func resetSnow() {
        controller?.resetSnow()
        setBanner("Snow has been reset.")
    }

    func searchCity() {
        let query = cityQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        weatherBusy = true
        weatherClient.search(query: String(query.prefix(80))) { [weak self] result in
            guard let self = self else { return }
            self.weatherBusy = false
            switch result {
            case .success(let cities):
                self.searchResults = cities
                if cities.isEmpty {
                    self.setBanner("No matching city.")
                }
            case .failure(let error):
                self.searchResults = []
                self.setBanner(error.localizedDescription)
            }
        }
    }

    func select(city: GeoCity) {
        selectedCityName = city.placeLine
        selectedLat = city.latitude
        selectedLon = city.longitude
        matchWeather = true
        cityQuery = city.name
        searchResults = []
        fetchForecast(latitude: city.latitude, longitude: city.longitude, city: city.placeLine)
    }

    func refreshForecastIfNeeded() {
        guard let latitude = selectedLat, let longitude = selectedLon else { return }
        let city = selectedCityName.isEmpty ? "Local weather" : selectedCityName
        fetchForecast(latitude: latitude, longitude: longitude, city: city)
    }

    func applyWallpaper(_ spec: WallpaperSpec) {
        appliedWallpaperID = spec.id
        if dynamicWallpaper {
            appliedPhase = nil
            refreshTimeOfDay(forceWallpaper: true)
            setBanner("\(spec.title) is following \(resolvedPhase.title.lowercased()) light.")
        } else {
            do {
                try WallpaperManager.apply(spec)
                setBanner("Wallpaper set to \(spec.title).")
            } catch {
                setBanner(error.localizedDescription)
            }
        }
    }

    func restoreWallpaper() {
        dynamicWallpaper = false
        appliedPhase = nil
        wallpaperToken += 1
        do {
            try WallpaperManager.restoreOriginals()
            appliedWallpaperID = ""
            setBanner("Original wallpaper restored.")
        } catch {
            setBanner(error.localizedDescription)
        }
    }

    func loadThumbs() {
        var loaded: [WallpaperThumb] = []
        for spec in WallpaperManager.catalog {
            loaded.append(WallpaperThumb(id: spec.id, title: spec.title, image: WallpaperManager.thumbnail(for: spec, width: 280)))
        }
        thumbs = loaded
    }

    func activateLicense() {
        let key = licenseKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else {
            setBanner("Enter a license key.")
            return
        }
        licenseBusy = true
        LicenseManager.activate(key: key) { [weak self] result in
            guard let self = self else { return }
            self.licenseBusy = false
            switch result {
            case .success(let message):
                self.licenseActivated = true
                self.licenseMessage = message
                self.setBanner(message)
                self.controller?.runtimeChanged()
            case .failure(let error):
                self.licenseMessage = error.localizedDescription
                self.setBanner(error.localizedDescription)
            }
        }
    }

    func validateLicenseIfNeeded() {
        if LicenseManager.testingUnlocked { return }
        guard !licenseKey.isEmpty else { return }
        LicenseManager.validateStoredKey { [weak self] result in
            guard let self = self else { return }
            switch result {
            case .success(let valid):
                self.licenseActivated = valid
                self.licenseMessage = valid ? "License active." : "License is not active."
                if !valid {
                    self.setBanner("License is not active.")
                }
                self.controller?.runtimeChanged()
            case .failure(let error):
                self.setBanner(error.localizedDescription)
            }
        }
    }

    func setBanner(_ text: String) {
        banner = text
        bannerUntil = Date().addingTimeInterval(7)
    }

    func expireBanner() {
        guard !banner.isEmpty, let until = bannerUntil, Date() > until else { return }
        banner = ""
        bannerUntil = nil
    }

    func quit() {
        NSApp.terminate(nil)
    }

    private func fetchForecast(latitude: Double, longitude: Double, city: String) {
        weatherBusy = true
        weatherClient.forecast(latitude: latitude, longitude: longitude) { [weak self] result in
            guard let self = self else { return }
            self.weatherBusy = false
            switch result {
            case .success(let forecast):
                let rounded = Int(forecast.temperature.rounded())
                self.temperatureText = " \(rounded)°"
                self.weatherDetail = "\(city) · \(rounded)° · \(forecast.scene.title) · \(Int(forecast.windSpeed.rounded())) km/h"
                self.updatedLabel = "Updated \(Self.timeFormatter.string(from: Date()))"
                if self.matchWeather {
                    let previous = self.scene
                    self.scene = forecast.scene
                    self.intensity = forecast.intensity
                    self.wind = forecast.wind
                    self.controller?.configurationChanged(sceneDidChange: previous != forecast.scene)
                }
            case .failure(let error):
                self.setBanner(error.localizedDescription)
            }
        }
    }

    private func load() {
        let defaults = UserDefaults.standard
        if defaults.object(forKey: DefaultsKey.enabled) != nil {
            enabled = defaults.bool(forKey: DefaultsKey.enabled)
        }
        if defaults.object(forKey: DefaultsKey.battery) != nil {
            batterySaver = defaults.bool(forKey: DefaultsKey.battery)
        }
        if defaults.object(forKey: DefaultsKey.pauseFullscreen) != nil {
            pauseInFullscreen = defaults.bool(forKey: DefaultsKey.pauseFullscreen)
        }
        if defaults.object(forKey: DefaultsKey.sound) != nil {
            soundEnabled = defaults.bool(forKey: DefaultsKey.sound)
        }
        if let raw = defaults.string(forKey: DefaultsKey.scene), let stored = WeatherScene(rawValue: raw) {
            scene = stored
        }
        if defaults.object(forKey: DefaultsKey.intensity) != nil {
            intensity = cozyClampDouble(defaults.double(forKey: DefaultsKey.intensity), 0, 1)
        }
        if defaults.object(forKey: DefaultsKey.wind) != nil {
            wind = cozyClampDouble(defaults.double(forKey: DefaultsKey.wind), -1, 1)
        }
        if defaults.object(forKey: DefaultsKey.fairy) != nil {
            fairyLightsOn = defaults.bool(forKey: DefaultsKey.fairy)
        }
        if let raw = defaults.string(forKey: DefaultsKey.fairyMode), let stored = FairyMode(rawValue: raw) {
            fairyMode = stored
        }
        if defaults.object(forKey: DefaultsKey.fire) != nil {
            fireplaceOn = defaults.bool(forKey: DefaultsKey.fire)
        }
        if defaults.object(forKey: DefaultsKey.matchWeather) != nil {
            matchWeather = defaults.bool(forKey: DefaultsKey.matchWeather)
        }
        if defaults.object(forKey: DefaultsKey.walkers) != nil {
            walkersOn = defaults.bool(forKey: DefaultsKey.walkers)
        }
        if let raw = defaults.string(forKey: DefaultsKey.walkerDensity), let stored = WalkerDensity(rawValue: raw) {
            walkerDensity = stored
        }
        if let raw = defaults.string(forKey: DefaultsKey.timeChoice), let stored = TimeOfDayChoice(rawValue: raw) {
            timeChoice = stored
        }
        if defaults.object(forKey: DefaultsKey.dynamicWallpaper) != nil {
            dynamicWallpaper = defaults.bool(forKey: DefaultsKey.dynamicWallpaper)
        }
        phaseLabel = resolvedPhase.title
        if let name = defaults.string(forKey: DefaultsKey.cityName), defaults.object(forKey: DefaultsKey.cityLat) != nil {
            selectedCityName = name
            selectedLat = defaults.double(forKey: DefaultsKey.cityLat)
            selectedLon = defaults.double(forKey: DefaultsKey.cityLon)
            cityQuery = name
        }
        appliedWallpaperID = defaults.string(forKey: DefaultsKey.wallpaper) ?? ""
        licenseKey = defaults.string(forKey: DefaultsKey.licenseKey) ?? ""
        licenseActivated = defaults.bool(forKey: DefaultsKey.licenseActive)
    }

    private func save() {
        guard ready else { return }
        let defaults = UserDefaults.standard
        defaults.set(enabled, forKey: DefaultsKey.enabled)
        defaults.set(batterySaver, forKey: DefaultsKey.battery)
        defaults.set(pauseInFullscreen, forKey: DefaultsKey.pauseFullscreen)
        defaults.set(soundEnabled, forKey: DefaultsKey.sound)
        defaults.set(scene.rawValue, forKey: DefaultsKey.scene)
        defaults.set(intensity, forKey: DefaultsKey.intensity)
        defaults.set(wind, forKey: DefaultsKey.wind)
        defaults.set(fairyLightsOn, forKey: DefaultsKey.fairy)
        defaults.set(fairyMode.rawValue, forKey: DefaultsKey.fairyMode)
        defaults.set(fireplaceOn, forKey: DefaultsKey.fire)
        defaults.set(matchWeather, forKey: DefaultsKey.matchWeather)
        defaults.set(walkersOn, forKey: DefaultsKey.walkers)
        defaults.set(walkerDensity.rawValue, forKey: DefaultsKey.walkerDensity)
        defaults.set(timeChoice.rawValue, forKey: DefaultsKey.timeChoice)
        defaults.set(dynamicWallpaper, forKey: DefaultsKey.dynamicWallpaper)
        defaults.set(appliedWallpaperID, forKey: DefaultsKey.wallpaper)
        if let latitude = selectedLat, let longitude = selectedLon, !selectedCityName.isEmpty {
            defaults.set(selectedCityName, forKey: DefaultsKey.cityName)
            defaults.set(latitude, forKey: DefaultsKey.cityLat)
            defaults.set(longitude, forKey: DefaultsKey.cityLon)
        }
    }
}
