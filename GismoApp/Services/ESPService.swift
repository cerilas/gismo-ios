import Foundation
import Combine

// MARK: - ESP32 Local Service
// Communicates with ESP32 while phone is on ESP32's AP network.

class ESPService {
    static let shared = ESPService()

    /// Default ESP32 AP gateway address
    var baseURL = Config.espBaseURL

    private let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 10
        config.timeoutIntervalForResource = 15
        return URLSession(configuration: config)
    }()

    // MARK: - Scan Available Networks

    func scanNetworks() async throws -> [WiFiNetwork] {
        guard let url = URL(string: "\(baseURL)/scan") else {
            throw ESPError.invalidURL
        }
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(from: url)
        } catch let urlError as URLError {
            throw ESPError.networkFailure(urlError.localizedDescription)
        }
        guard let httpResponse = response as? HTTPURLResponse,
              httpResponse.statusCode == 200 else {
            throw ESPError.serverError
        }
        do {
            let decoded = try JSONDecoder().decode([ESPNetworkResponse].self, from: data)
            return decoded.map { WiFiNetwork(ssid: $0.ssid, rssi: $0.rssi, isSecured: $0.auth != 0) }
        } catch {
            throw ESPError.invalidResponse
        }
    }

    // MARK: - Send WiFi Credentials

    func connectToNetwork(ssid: String, password: String, robotID: UUID, robotName: String) async throws {
        guard let url = URL(string: "\(baseURL)/connect") else {
            throw ESPError.invalidURL
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body = [
            "ssid": ssid,
            "pass": password,
            "robot_id": robotID.uuidString,
            "robot_name": robotName
        ]
        request.httpBody = try JSONEncoder().encode(body)

        let (_, response) = try await session.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse,
              httpResponse.statusCode == 200 else {
            throw ESPError.serverError
        }
    }

    // MARK: - Check Status

    func checkStatus() async throws -> ESPStatus {
        guard let url = URL(string: "\(baseURL)/status") else {
            throw ESPError.invalidURL
        }
        let (data, _) = try await session.data(from: url)
        return try JSONDecoder().decode(ESPStatus.self, from: data)
    }
}

// MARK: - Response Types

struct ESPNetworkResponse: Codable {
    let ssid: String
    let rssi: Int
    let auth: Int   // 0 = open, >0 = secured
}

struct ESPStatus: Codable {
    let connected: Bool
    let ip: String?
    let ssid: String?
    let batteryPercent: Int?
    let batteryVoltage: Double?

    enum CodingKeys: String, CodingKey {
        case connected
        case ip
        case ssid
        case batteryPercent = "battery_percent"
        case batteryVoltage = "battery_voltage"
    }
}

// MARK: - Errors

enum ESPError: LocalizedError {
    case invalidURL
    case serverError
    case invalidResponse
    case networkFailure(String)
    case notConnectedToESP

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Geçersiz robot adresi (URL)."
        case .serverError:
            return "Robot (ESP32) geçerli yanıt vermedi. Robotun açık ve AP modunda olduğundan emin olun."
        case .invalidResponse:
            return "Robottan gelen WiFi listesi okunamadı. Lütfen tekrar tarayın."
        case .networkFailure(let detail):
            return "Robota (192.168.4.1) bağlanılamadı: \(detail). iPhone Ayarlar > Milo > Yerel Ağ izninin açık olduğundan ve GISMO_AP ağına bağlı olduğunuzdan emin olun."
        case .notConnectedToESP:
            return "Lütfen önce robotun GISMO_AP WiFi ağına bağlanın."
        }
    }
}
