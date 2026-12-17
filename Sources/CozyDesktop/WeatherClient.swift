import Foundation

struct GeoCity: Decodable, Identifiable {
    let id: Int
    let name: String
    let latitude: Double
    let longitude: Double
    let country: String?
    let admin1: String?

    var placeLine: String {
        var parts = [name]
        if let admin1 = admin1, !admin1.isEmpty, admin1 != name {
            parts.append(admin1)
        }
        if let country = country, !country.isEmpty {
            parts.append(country)
        }
        return parts.joined(separator: ", ")
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, latitude, longitude, country, admin1
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(FlexNumber.self, forKey: .id).intValue
        name = try container.decode(String.self, forKey: .name)
        latitude = try container.decode(FlexNumber.self, forKey: .latitude).doubleValue
        longitude = try container.decode(FlexNumber.self, forKey: .longitude).doubleValue
        country = try container.decodeIfPresent(String.self, forKey: .country)
        admin1 = try container.decodeIfPresent(String.self, forKey: .admin1)
    }
}

struct LiveForecast {
    var temperature: Double
    var weatherCode: Int
    var windSpeed: Double
    var windDirection: Double
    var scene: WeatherScene
    var intensity: Double
    var wind: Double
}

enum WeatherMapping {
    /// WMO weather interpretation codes from Open-Meteo.
    static func map(code: Int, windSpeedKmh: Double, windDirectionDegrees: Double) -> (WeatherScene, Double, Double) {
        let scene: WeatherScene
        let intensity: Double
        switch code {
        case 0:
            scene = .clear
            intensity = 0
        case 1:
            scene = .clouds
            intensity = 0.3
        case 2:
            scene = .clouds
            intensity = 0.52
        case 3:
            scene = .clouds
            intensity = 0.84
        case 45, 48:
            scene = .mist
            intensity = 0.72
        case 51, 56:
            scene = .rain
            intensity = 0.34
        case 53, 57:
            scene = .rain
            intensity = 0.52
        case 55:
            scene = .rain
            intensity = 0.7
        case 61, 66, 80:
            scene = .rain
            intensity = 0.56
        case 63, 81:
            scene = .rain
            intensity = 0.74
        case 65, 67, 82:
            scene = .rain
            intensity = 0.94
        case 71, 77, 85:
            scene = .snow
            intensity = 0.52
        case 73:
            scene = .snow
            intensity = 0.74
        case 75, 86:
            scene = .snow
            intensity = 0.96
        case 95:
            scene = .storm
            intensity = 0.84
        case 96, 99:
            scene = .storm
            intensity = 1
        default:
            if code >= 95 {
                scene = .storm
                intensity = 0.9
            } else if code >= 71 {
                scene = .snow
                intensity = 0.62
            } else if code >= 51 {
                scene = .rain
                intensity = 0.55
            } else if code >= 45 {
                scene = .mist
                intensity = 0.6
            } else {
                scene = .clouds
                intensity = 0.45
            }
        }
        let radians = windDirectionDegrees * Double.pi / 180
        let blowingRight = -sin(radians)
        let magnitude = min(1, windSpeedKmh / 48)
        let wind = cozyClampDouble(blowingRight * magnitude, -1, 1)
        return (scene, intensity, wind)
    }
}

final class WeatherClient {
    private let session: URLSession
    private var searchTask: URLSessionDataTask?
    private var forecastTask: URLSessionDataTask?

    init() {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 12
        config.timeoutIntervalForResource = 20
        config.waitsForConnectivity = false
        session = URLSession(configuration: config)
    }

    func search(query: String, completion: @escaping (Result<[GeoCity], Error>) -> Void) {
        searchTask?.cancel()
        guard var components = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search") else {
            completion(.failure(WeatherError.message("Could not build the city search.")))
            return
        }
        components.queryItems = [
            URLQueryItem(name: "name", value: query),
            URLQueryItem(name: "count", value: "5"),
            URLQueryItem(name: "language", value: "en"),
            URLQueryItem(name: "format", value: "json")
        ]
        guard let url = components.url else {
            completion(.failure(WeatherError.message("Could not build the city search.")))
            return
        }
        var request = URLRequest(url: url)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("CozyDesktop/1.0 (macOS; menu bar weather)", forHTTPHeaderField: "User-Agent")
        let task = session.dataTask(with: request) { data, _, error in
            if let error = error as NSError?, error.domain == NSURLErrorDomain, error.code == NSURLErrorCancelled {
                return
            }
            if let error = error {
                DispatchQueue.main.async { completion(.failure(error)) }
                return
            }
            guard let data = data else {
                DispatchQueue.main.async {
                    completion(.failure(WeatherError.message("The city search returned no data.")))
                }
                return
            }
            do {
                let decoded = try JSONDecoder().decode(GeoSearchResponse.self, from: data)
                DispatchQueue.main.async {
                    completion(.success(decoded.results ?? []))
                }
            } catch {
                DispatchQueue.main.async {
                    completion(.failure(WeatherError.message("The city search response could not be read.")))
                }
            }
        }
        searchTask = task
        task.resume()
    }

    func forecast(latitude: Double, longitude: Double, completion: @escaping (Result<LiveForecast, Error>) -> Void) {
        forecastTask?.cancel()
        guard var components = URLComponents(string: "https://api.open-meteo.com/v1/forecast") else {
            completion(.failure(WeatherError.message("Could not build the forecast request.")))
            return
        }
        components.queryItems = [
            URLQueryItem(name: "latitude", value: String(latitude)),
            URLQueryItem(name: "longitude", value: String(longitude)),
            URLQueryItem(name: "current", value: "temperature_2m,weather_code,wind_speed_10m,wind_direction_10m"),
            URLQueryItem(name: "wind_speed_unit", value: "kmh"),
            URLQueryItem(name: "timezone", value: "auto")
        ]
        guard let url = components.url else {
            completion(.failure(WeatherError.message("Could not build the forecast request.")))
            return
        }
        var request = URLRequest(url: url)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("CozyDesktop/1.0 (macOS; menu bar weather)", forHTTPHeaderField: "User-Agent")
        let task = session.dataTask(with: request) { data, _, error in
            if let error = error as NSError?, error.domain == NSURLErrorDomain, error.code == NSURLErrorCancelled {
                return
            }
            if let error = error {
                DispatchQueue.main.async { completion(.failure(error)) }
                return
            }
            guard let data = data else {
                DispatchQueue.main.async {
                    completion(.failure(WeatherError.message("The forecast returned no data.")))
                }
                return
            }
            do {
                let decoded = try JSONDecoder().decode(ForecastResponse.self, from: data)
                let code = decoded.current.weatherCode.intValue
                let speed = decoded.current.windSpeed10m.doubleValue
                let direction = decoded.current.windDirection10m.doubleValue
                let mapped = WeatherMapping.map(code: code, windSpeedKmh: speed, windDirectionDegrees: direction)
                let forecast = LiveForecast(
                    temperature: decoded.current.temperature2m.doubleValue,
                    weatherCode: code,
                    windSpeed: speed,
                    windDirection: direction,
                    scene: mapped.0,
                    intensity: mapped.1,
                    wind: mapped.2
                )
                DispatchQueue.main.async { completion(.success(forecast)) }
            } catch {
                DispatchQueue.main.async {
                    completion(.failure(WeatherError.message("The forecast response could not be read.")))
                }
            }
        }
        forecastTask = task
        task.resume()
    }
}

enum WeatherError: LocalizedError {
    case message(String)

    var errorDescription: String? {
        switch self {
        case .message(let text):
            return text
        }
    }
}

private struct FlexNumber: Decodable {
    let doubleValue: Double
    var intValue: Int { Int(doubleValue.rounded()) }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let value = try? container.decode(Double.self) {
            doubleValue = value
            return
        }
        if let value = try? container.decode(Int.self) {
            doubleValue = Double(value)
            return
        }
        if let value = try? container.decode(String.self), let number = Double(value) {
            doubleValue = number
            return
        }
        throw DecodingError.dataCorruptedError(in: container, debugDescription: "Expected a number")
    }
}

private struct GeoSearchResponse: Decodable {
    let results: [GeoCity]?
}

private struct ForecastResponse: Decodable {
    struct Current: Decodable {
        let temperature2m: FlexNumber
        let weatherCode: FlexNumber
        let windSpeed10m: FlexNumber
        let windDirection10m: FlexNumber

        enum CodingKeys: String, CodingKey {
            case temperature2m = "temperature_2m"
            case weatherCode = "weather_code"
            case windSpeed10m = "wind_speed_10m"
            case windDirection10m = "wind_direction_10m"
        }
    }

    let current: Current
}
