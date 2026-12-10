import Foundation

/// One light's state as the Key Light HTTP API reports it.
///
/// `GET/PUT http://<host>:9123/elgato/lights`
/// `{"numberOfLights":1,"lights":[{"on":1,"brightness":89,"temperature":299}]}`
///
/// `temperature` is in mireds (1,000,000 / Kelvin): 143 = 7000 K (cool) … 344 = 2900 K (warm).
public struct LightState: Equatable, Sendable {
    public var on: Bool
    public var brightness: Int
    public var temperature: Int

    public init(on: Bool, brightness: Int, temperature: Int) {
        self.on = on
        self.brightness = brightness
        self.temperature = temperature
    }

    public static let brightnessRange = 3...100
    public static let temperatureRange = 143...344

    /// Kelvin for display, rounded to the nearest 50 K the way Elgato shows it.
    public var kelvin: Int { KeyLight.kelvin(fromMired: temperature) }

    public mutating func clamp() {
        brightness = min(max(brightness, Self.brightnessRange.lowerBound), Self.brightnessRange.upperBound)
        temperature = min(max(temperature, Self.temperatureRange.lowerBound), Self.temperatureRange.upperBound)
    }
}

public enum KeyLight {
    public static let defaultPort = 9123
    public static let serviceType = "_elg._tcp"

    public static func kelvin(fromMired m: Int) -> Int {
        let k = 1_000_000.0 / Double(max(m, 1))
        return Int((k / 50).rounded()) * 50
    }

    public static func mired(fromKelvin k: Int) -> Int {
        Int((1_000_000.0 / Double(max(k, 1))).rounded())
    }
}

public enum KeyLightError: Error, CustomStringConvertible {
    case badResponse
    case http(Int)

    public var description: String {
        switch self {
        case .badResponse: return "unexpected response from the light"
        case .http(let code): return "light returned HTTP \(code)"
        }
    }
}

/// A light found on the network (or typed in by hand).
public struct LightEndpoint: Hashable, Sendable {
    public let name: String
    public let host: String
    public let port: Int

    public init(name: String, host: String, port: Int = KeyLight.defaultPort) {
        self.name = name
        self.host = host
        self.port = port
    }

    /// Parses "host", "host:port", "1.2.3.4" or "1.2.3.4:9123". Nil if empty.
    public init?(address: String) {
        let a = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !a.isEmpty else { return nil }
        if let i = a.lastIndex(of: ":"), !a.hasPrefix("["), let p = Int(a[a.index(after: i)...]) {
            self.init(name: a, host: String(a[..<i]), port: p)
        } else {
            self.init(name: a, host: a)
        }
    }

    var baseURL: URL? { URL(string: "http://\(host):\(port)/elgato") }
}

/// Talks to one light over its local HTTP API. Completions run on `queue`.
public final class KeyLightClient {
    public let endpoint: LightEndpoint
    private let queue: DispatchQueue
    private static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 2.5
        c.timeoutIntervalForResource = 4
        c.waitsForConnectivity = false
        return URLSession(configuration: c)
    }()

    public init(_ endpoint: LightEndpoint, queue: DispatchQueue = .main) {
        self.endpoint = endpoint
        self.queue = queue
    }

    public func get(_ done: @escaping (Result<LightState, Error>) -> Void) {
        request("GET", body: nil, done)
    }

    public func put(_ s: LightState, _ done: @escaping (Result<LightState, Error>) -> Void) {
        let body: [String: Any] = [
            "numberOfLights": 1,
            "lights": [["on": s.on ? 1 : 0, "brightness": s.brightness, "temperature": s.temperature]],
        ]
        request("PUT", body: try? JSONSerialization.data(withJSONObject: body), done)
    }

    /// Raw GET of any path under /elgato (accessory-info, lights/settings, …).
    public func getJSON(_ path: String, _ done: @escaping (Result<Any, Error>) -> Void) {
        guard let url = endpoint.baseURL?.appendingPathComponent(path) else {
            queue.async { done(.failure(KeyLightError.badResponse)) }
            return
        }
        Self.session.dataTask(with: url) { [queue] data, resp, err in
            let r: Result<Any, Error>
            if let err { r = .failure(err) }
            else if let code = (resp as? HTTPURLResponse)?.statusCode, code != 200 { r = .failure(KeyLightError.http(code)) }
            else if let data, let obj = try? JSONSerialization.jsonObject(with: data) { r = .success(obj) }
            else { r = .failure(KeyLightError.badResponse) }
            queue.async { done(r) }
        }.resume()
    }

    private func request(_ method: String, body: Data?, _ done: @escaping (Result<LightState, Error>) -> Void) {
        guard let url = endpoint.baseURL?.appendingPathComponent("lights") else {
            queue.async { done(.failure(KeyLightError.badResponse)) }
            return
        }
        var req = URLRequest(url: url)
        req.httpMethod = method
        if let body {
            req.httpBody = body
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        Self.session.dataTask(with: req) { [queue] data, resp, err in
            let r: Result<LightState, Error>
            if let err { r = .failure(err) }
            else if let code = (resp as? HTTPURLResponse)?.statusCode, code != 200 { r = .failure(KeyLightError.http(code)) }
            else if let data, let s = Self.parse(data) { r = .success(s) }
            else { r = .failure(KeyLightError.badResponse) }
            queue.async { done(r) }
        }.resume()
    }

    static func parse(_ data: Data) -> LightState? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let light = (obj["lights"] as? [[String: Any]])?.first,
              let on = light["on"] as? Int,
              let b = light["brightness"] as? Int,
              let t = light["temperature"] as? Int else { return nil }
        return LightState(on: on != 0, brightness: b, temperature: t)
    }
}
