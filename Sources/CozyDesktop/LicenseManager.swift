import Foundation

/// Lemon Squeezy license activation.
///
/// `testingUnlocked` keeps local and CI builds fully usable without a key.
/// Set it to `false` before shipping a paid build. Activation still calls the
/// live Lemon Squeezy license API so the hook can be exercised with a real key.
enum LicenseManager {
    static let testingUnlocked = true

    static var isUnlocked: Bool {
        testingUnlocked || UserDefaults.standard.bool(forKey: DefaultsKey.licenseActive)
    }

    static func activate(key: String, completion: @escaping (Result<String, Error>) -> Void) {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            completion(.failure(LicenseError.rejected("Enter a license key.")))
            return
        }
        let instance = Host.current().localizedName ?? "CozyDesktop Mac"
        post(path: "activate", body: [
            "license_key": trimmed,
            "instance_name": instance
        ]) { result in
            switch result {
            case .failure(let error):
                completion(.failure(error))
            case .success(let json):
                let accepted = (json["activated"] as? Bool) == true || (json["valid"] as? Bool) == true
                if accepted {
                    let defaults = UserDefaults.standard
                    defaults.set(trimmed, forKey: DefaultsKey.licenseKey)
                    defaults.set(true, forKey: DefaultsKey.licenseActive)
                    if let instanceObject = json["instance"] as? [String: Any], let id = instanceObject["id"] as? String {
                        defaults.set(id, forKey: DefaultsKey.licenseInstance)
                    }
                    if testingUnlocked {
                        completion(.success("Testing unlock is on. License activated."))
                    } else {
                        completion(.success("License activated."))
                    }
                } else {
                    let message = (json["error"] as? String) ?? "That license key was not activated."
                    completion(.failure(LicenseError.rejected(message)))
                }
            }
        }
    }

    static func validateStoredKey(completion: @escaping (Result<Bool, Error>) -> Void) {
        let defaults = UserDefaults.standard
        guard let key = defaults.string(forKey: DefaultsKey.licenseKey), !key.isEmpty else {
            completion(.success(false))
            return
        }
        var body: [String: String] = ["license_key": key]
        if let instance = defaults.string(forKey: DefaultsKey.licenseInstance), !instance.isEmpty {
            body["instance_id"] = instance
        }
        post(path: "validate", body: body) { result in
            switch result {
            case .failure(let error):
                completion(.failure(error))
            case .success(let json):
                let valid = (json["valid"] as? Bool) == true || (json["activated"] as? Bool) == true
                defaults.set(valid, forKey: DefaultsKey.licenseActive)
                completion(.success(valid))
            }
        }
    }

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 20
        config.waitsForConnectivity = false
        return URLSession(configuration: config)
    }()

    private static func post(path: String, body: [String: String], completion: @escaping (Result<[String: Any], Error>) -> Void) {
        guard let url = URL(string: "https://api.lemonsqueezy.com/v1/licenses/\(path)") else {
            completion(.failure(LicenseError.rejected("Could not reach the license service.")))
            return
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("CozyDesktop/1.0 (macOS)", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 15
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)

        session.dataTask(with: request) { data, response, error in
            if let error = error {
                let ns = error as NSError
                if ns.domain == NSURLErrorDomain && ns.code == NSURLErrorCancelled {
                    return
                }
                DispatchQueue.main.async {
                    completion(.failure(error))
                }
                return
            }
            guard let data = data, !data.isEmpty else {
                DispatchQueue.main.async {
                    completion(.failure(LicenseError.rejected("The license server returned an empty response.")))
                }
                return
            }
            let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            DispatchQueue.main.async {
                if let json = json {
                    if status >= 400 && json["activated"] == nil && json["valid"] == nil {
                        let message = (json["error"] as? String) ?? "License request failed (\(status))."
                        completion(.failure(LicenseError.rejected(message)))
                    } else {
                        completion(.success(json))
                    }
                } else {
                    completion(.failure(LicenseError.rejected("The license server returned an unexpected response.")))
                }
            }
        }.resume()
    }
}

enum LicenseError: LocalizedError {
    case rejected(String)

    var errorDescription: String? {
        switch self {
        case .rejected(let message):
            return message
        }
    }
}
