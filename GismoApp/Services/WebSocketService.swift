import Foundation

@MainActor
final class WebSocketService {
    static let shared = WebSocketService()
    static let robotsDidChangeNotification = Notification.Name("WebSocketServiceRobotsDidChange")

    private let session = URLSession(configuration: .default)
    private var task: URLSessionWebSocketTask?
    private var receiveTask: Task<Void, Never>?
    private var pendingRequests: [String: CheckedContinuation<Data, Error>] = [:]
    private var cachedRobots: [Robot] = []

    private struct BatteryTracker {
        var displayedPercent: Int
        var emaPercent: Double
        var lastStepDownAt: TimeInterval
        var consecutiveChargeSamples: Int
    }

    private var batteryTrackers: [UUID: BatteryTracker] = [:]
    private var lastMotorActivityAt: [UUID: TimeInterval] = [:]

    private init() {}

    func connect() {
        guard task == nil else { return }
        guard let url = makeWebSocketURL() else { return }

        var request = URLRequest(url: url)
        request.setValue(Config.apiKey, forHTTPHeaderField: "x-api-key")

        let task = session.webSocketTask(with: request)
        self.task = task
        task.resume()

        receiveTask = Task { [weak self] in
            await self?.receiveLoop()
        }
    }

    func disconnect() {
        receiveTask?.cancel()
        receiveTask = nil
        task?.cancel(with: .goingAway, reason: nil)
        task = nil
        failPendingRequests(WebSocketError.disconnected)
    }

    func fetchRobots() async throws -> [Robot] {
        let data = try await request([
            "type": "list_robots"
        ], expecting: "robots")
        let response = try JSONDecoder().decode(RobotsResponse.self, from: data)
        cachedRobots = response.robots.map { stabilizeBattery(for: $0.toRobot()) }
        notifyRobotsChanged()
        return cachedRobots
    }

    func sendCommand(_ command: RobotCommand, durationMs: Int? = nil, to robotID: UUID) async throws {
        if command != .stop {
            lastMotorActivityAt[robotID] = ProcessInfo.processInfo.systemUptime
        }
        var payload: [String: Any] = [
            "type": "command",
            "robot_id": robotID.uuidString,
            "command": command.rawValue
        ]
        if let durationMs, durationMs > 0 {
            payload["duration_ms"] = durationMs
        }
        _ = try await request(payload, expecting: "command_ack")
    }

    // MARK: - Gerçek Zamanlı Motor Komutu (Yüz Takibi & Hassas Kinematik Adımlar)

    /// Ölçülen uygulama → sunucu → uygulama komut gidiş-dönüş süresi (saniye, EWMA).
    /// Sunucu komutu robota ilettikten sonra ack döndüğü için robot gecikmesinin iyi bir tahminidir.
    private(set) var commandRoundTrip: TimeInterval = 0.18
    private var realtimeSentAt: [String: TimeInterval] = [:]

    /// Ack BEKLEMEDEN, çağrıldığı anda soket'e yazar. Aynı aktörden ardışık çağrılar
    /// soket'e aynı sırayla yazılır → "L" ardından "S" asla yer değiştirmez.
    /// Yüz takibi ve milisaniye hassasiyetli kinematik hareketler (örn. 2 cm ileri, 90° dönüş) için kullanılır.
    func sendRealtimeCommand(_ command: RobotCommand, durationMs: Int? = nil, to robotID: UUID) {
        if command != .stop {
            lastMotorActivityAt[robotID] = ProcessInfo.processInfo.systemUptime
        }
        connect()
        guard let task else { return }

        let requestID = "rt-" + UUID().uuidString
        var payload: [String: Any] = [
            "type": "command",
            "robot_id": robotID.uuidString,
            "command": command.rawValue,
            "request_id": requestID
        ]
        if let durationMs, durationMs > 0 {
            payload["duration_ms"] = durationMs
        }
        guard let data = try? JSONSerialization.data(withJSONObject: payload) else { return }

        realtimeSentAt[requestID] = ProcessInfo.processInfo.systemUptime
        if realtimeSentAt.count > 64 { realtimeSentAt.removeAll() } // ack'i hiç gelmeyenleri temizle

        task.send(.string(String(decoding: data, as: UTF8.self))) { error in
            if let error {
                print("[WS] Gerçek zamanlı komut gönderilemedi: \(error.localizedDescription)")
            }
        }
    }

    private func recordRealtimeAck(_ requestID: String) {
        guard let sentAt = realtimeSentAt.removeValue(forKey: requestID) else { return }
        let rtt = ProcessInfo.processInfo.systemUptime - sentAt
        guard rtt > 0, rtt < 3 else { return }
        commandRoundTrip = commandRoundTrip * 0.8 + rtt * 0.2
    }

    func registerRobot(_ robot: Robot) async throws {
        let data = try await request([
            "type": "register_robot",
            "id": robot.id.uuidString,
            "name": robot.name
        ], expecting: "robot_registered")
        let response = try JSONDecoder().decode(RobotResponse.self, from: data)
        upsertRobot(response.robot.toRobot())
    }

    func deleteRobot(id: UUID) async throws {
        _ = try await request([
            "type": "delete_robot",
            "robot_id": id.uuidString
        ], expecting: "robot_deleted_ack")
        cachedRobots.removeAll { $0.id == id }
        notifyRobotsChanged()
    }

    func currentRobots() -> [Robot] {
        cachedRobots
    }

    func isRobotConnected(_ robotID: UUID, fallbackOnline: Bool) -> Bool {
        if UserDefaults.standard.bool(forKey: "isTestModeEnabled") {
            return true
        }
        guard let task, task.state == .running else {
            return false
        }
        if let cached = cachedRobots.first(where: { $0.id == robotID }) {
            return cached.isOnline
        }
        return fallbackOnline
    }

    private func makeWebSocketURL() -> URL? {
        guard var components = URLComponents(string: Config.baseURL) else { return nil }
        components.scheme = components.scheme == "https" ? "wss" : "ws"
        components.path = "/ws"
        components.queryItems = [
            URLQueryItem(name: "role", value: "app"),
            URLQueryItem(name: "api_key", value: Config.apiKey)
        ]
        return components.url
    }

    private func request(_ message: [String: Any], expecting expectedType: String) async throws -> Data {
        connect()

        guard let task else {
            throw WebSocketError.disconnected
        }

        let requestID = UUID().uuidString
        var payload = message
        payload["request_id"] = requestID

        let data = try JSONSerialization.data(withJSONObject: payload)
        let text = String(decoding: data, as: UTF8.self)

        return try await withCheckedThrowingContinuation { continuation in
            pendingRequests[requestID] = continuation

            task.send(.string(text)) { [weak self] error in
                guard let error else { return }
                Task { @MainActor in
                    self?.resumeRequest(requestID, with: .failure(error))
                }
            }

            Task { [weak self] in
                try? await Task.sleep(nanoseconds: 8_000_000_000)
                self?.timeoutRequest(requestID, expectedType: expectedType)
            }
        }
    }

    private func receiveLoop() async {
        while !Task.isCancelled {
            guard let task else { return }

            do {
                let message = try await task.receive()
                try handle(message)
            } catch {
                self.task = nil
                failPendingRequests(error)
                return
            }
        }
    }

    private func handle(_ message: URLSessionWebSocketTask.Message) throws {
        let data: Data

        switch message {
        case .string(let text):
            data = Data(text.utf8)
        case .data(let messageData):
            data = messageData
        @unknown default:
            return
        }

        guard
            let object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
            let type = object["type"] as? String
        else {
            return
        }

        if let requestID = object["request_id"] as? String, requestID.hasPrefix("rt-") {
            // Gerçek zamanlı komut yanıtı: kimse beklemiyor, sadece gecikmeyi ölç
            if type == "command_ack" { recordRealtimeAck(requestID) }
            else { realtimeSentAt.removeValue(forKey: requestID) }
            return
        }

        if type == "error" {
            let requestID = object["request_id"] as? String
            let message = object["message"] as? String ?? "WebSocket isteği başarısız oldu."
            if let requestID {
                resumeRequest(requestID, with: .failure(WebSocketError.server(message)))
            }
            return
        }

        if let requestID = object["request_id"] as? String {
            resumeRequest(requestID, with: .success(data))
        }

        switch type {
        case "robot_update", "robot_upserted":
            let response = try JSONDecoder().decode(RobotResponse.self, from: data)
            upsertRobot(response.robot.toRobot())
        case "robot_deleted":
            if let robotID = object["robot_id"] as? String,
               let id = UUID(uuidString: robotID) {
                cachedRobots.removeAll { $0.id == id }
                notifyRobotsChanged()
            }
        default:
            break
        }
    }

    private func upsertRobot(_ robot: Robot) {
        let updated = stabilizeBattery(for: robot)

        if let index = cachedRobots.firstIndex(where: { $0.id == robot.id }) {
            cachedRobots[index] = updated
        } else {
            cachedRobots.insert(updated, at: 0)
        }
        notifyRobotsChanged()
    }

    /// Kullanım esnasında pil yüzdesinin yukarı zıplamasını (%20 -> %22 gibi voltaj toparlanma dalgalanmalarını)
    /// ve motor yükü altındaki ani düşüş-çıkışları engeller.
    private func stabilizeBattery(for robot: Robot) -> Robot {
        var updated = robot

        guard updated.isOnline else {
            batteryTrackers.removeValue(forKey: updated.id)
            updated.batteryPercent = nil
            updated.batteryVoltage = nil
            return updated
        }

        guard let rawPct = updated.batteryPercent else {
            updated.batteryVoltage = nil
            return updated
        }

        let validV = (updated.batteryVoltage ?? 0) >= 4.5 && (updated.batteryVoltage ?? 0) <= 9.5
        if rawPct < 0 || rawPct > 100 || (rawPct == 0 && !validV) || (updated.batteryVoltage != nil && !validV) {
            updated.batteryPercent = nil
            updated.batteryVoltage = nil
            return updated
        }

        let now = ProcessInfo.processInfo.systemUptime

        // İlk geçerli ölçüm: doğrudan kabul et
        guard var tracker = batteryTrackers[updated.id] else {
            batteryTrackers[updated.id] = BatteryTracker(
                displayedPercent: rawPct,
                emaPercent: Double(rawPct),
                lastStepDownAt: now,
                consecutiveChargeSamples: 0
            )
            updated.batteryPercent = rawPct
            return updated
        }

        if rawPct > tracker.displayedPercent {
            // Kullanım sırasında pil yüzdesi ASLA kendi kendine yükselmez (%20 -> %22 engellenir).
            // Yalnızca pil gerçekten şarj edildiyse veya dolu pille değiştirildiyse (>= +8% fark ve ardışık 5 ölçüm) güncellenir.
            if rawPct >= tracker.displayedPercent + 8 {
                tracker.consecutiveChargeSamples += 1
                if tracker.consecutiveChargeSamples >= 5 {
                    tracker.displayedPercent = rawPct
                    tracker.emaPercent = Double(rawPct)
                    tracker.lastStepDownAt = now
                    tracker.consecutiveChargeSamples = 0
                }
            } else {
                tracker.consecutiveChargeSamples = 0
            }
        } else if rawPct < tracker.displayedPercent {
            tracker.consecutiveChargeSamples = 0

            // Motorlar aktif çalışırken veya yeni durmuşken (son 6 sn) oluşan geçici voltaj çökmesini filtrele
            let recentlyMoved = (now - (lastMotorActivityAt[updated.id] ?? 0)) < 6.0
            let alpha = recentlyMoved ? 0.08 : 0.22
            tracker.emaPercent = tracker.emaPercent * (1.0 - alpha) + Double(rawPct) * alpha

            let smoothedTarget = Int(tracker.emaPercent.rounded())
            if rawPct < 5 && smoothedTarget < 5 {
                // Kritik pil (< %5) durumunda güvenlik için gecikmesiz düşür
                tracker.displayedPercent = rawPct
                tracker.lastStepDownAt = now
            } else if smoothedTarget < tracker.displayedPercent && (now - tracker.lastStepDownAt) >= 15.0 {
                // Normal deşarjda her 15 saniyede en fazla %1 aşağı adım at (ani sıçramaları önle)
                tracker.displayedPercent -= 1
                tracker.lastStepDownAt = now
            }
        } else {
            tracker.consecutiveChargeSamples = 0
            tracker.emaPercent = tracker.emaPercent * 0.9 + Double(rawPct) * 0.1
        }

        batteryTrackers[updated.id] = tracker
        updated.batteryPercent = tracker.displayedPercent
        return updated
    }

    private func notifyRobotsChanged() {
        NotificationCenter.default.post(
            name: Self.robotsDidChangeNotification,
            object: self,
            userInfo: ["robots": cachedRobots]
        )
    }

    private func resumeRequest(_ requestID: String, with result: Result<Data, Error>) {
        guard let continuation = pendingRequests.removeValue(forKey: requestID) else { return }

        switch result {
        case .success(let data):
            continuation.resume(returning: data)
        case .failure(let error):
            continuation.resume(throwing: error)
        }
    }

    private func timeoutRequest(_ requestID: String, expectedType: String) {
        resumeRequest(requestID, with: .failure(WebSocketError.timeout(expectedType)))
    }

    private func failPendingRequests(_ error: Error) {
        let requests = pendingRequests
        pendingRequests.removeAll()
        for continuation in requests.values {
            continuation.resume(throwing: error)
        }
    }
}

private struct RobotsResponse: Decodable {
    let robots: [WebSocketRobotDTO]
}

private struct RobotResponse: Decodable {
    let robot: WebSocketRobotDTO
}

private struct WebSocketRobotDTO: Decodable {
    let id: String
    let name: String
    let lastIP: String?
    let isOnline: Bool
    let batteryPercent: Int?
    let batteryVoltage: Double?

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case lastIP = "last_ip"
        case isOnline = "is_online"
        case batteryPercent = "battery_percent"
        case batteryVoltage = "battery_voltage"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? container.decode(String.self, forKey: .id)) ?? UUID().uuidString
        name = (try? container.decode(String.self, forKey: .name)) ?? "Gismo"
        lastIP = try? container.decodeIfPresent(String.self, forKey: .lastIP)
        isOnline = (try? container.decode(Bool.self, forKey: .isOnline)) ?? false

        if let intPercent = try? container.decodeIfPresent(Int.self, forKey: .batteryPercent) {
            batteryPercent = intPercent
        } else if let doublePercent = try? container.decodeIfPresent(Double.self, forKey: .batteryPercent) {
            batteryPercent = Int(doublePercent.rounded())
        } else {
            batteryPercent = nil
        }

        if let doubleVoltage = try? container.decodeIfPresent(Double.self, forKey: .batteryVoltage) {
            batteryVoltage = doubleVoltage
        } else if let intVoltage = try? container.decodeIfPresent(Int.self, forKey: .batteryVoltage) {
            batteryVoltage = Double(intVoltage)
        } else {
            batteryVoltage = nil
        }
    }

    func toRobot() -> Robot {
        Robot(
            id: UUID(uuidString: id) ?? UUID(),
            name: name,
            ipAddress: lastIP,
            isOnline: isOnline,
            batteryPercent: batteryPercent,
            batteryVoltage: batteryVoltage
        )
    }
}

private enum WebSocketError: LocalizedError {
    case disconnected
    case server(String)
    case timeout(String)

    var errorDescription: String? {
        switch self {
        case .disconnected:
            return "WebSocket bağlantısı kapalı."
        case .server(let message):
            return message
        case .timeout(let type):
            return "\(type) WebSocket yanıtı zaman aşımına uğradı."
        }
    }
}
