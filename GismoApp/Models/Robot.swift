import Foundation

// MARK: - Robot Model

struct Robot: Identifiable, Codable {
    var id: UUID
    var name: String
    var ipAddress: String?
    var lastSeen: Date?
    var isOnline: Bool
    var batteryPercent: Int?
    var batteryVoltage: Double?

    init(
        id: UUID = UUID(),
        name: String,
        ipAddress: String? = nil,
        lastSeen: Date? = nil,
        isOnline: Bool = false,
        batteryPercent: Int? = nil,
        batteryVoltage: Double? = nil
    ) {
        self.id = id
        self.name = name
        self.ipAddress = ipAddress
        self.lastSeen = lastSeen
        self.isOnline = isOnline
        self.batteryPercent = batteryPercent
        self.batteryVoltage = batteryVoltage
    }

    var clampedBatteryPercent: Int? {
        guard let batteryPercent, batteryPercent >= 0, batteryPercent <= 100 else { return nil }
        if let batteryVoltage {
            guard batteryVoltage >= 4.5, batteryVoltage <= 9.5 else { return nil }
        } else if batteryPercent == 0 {
            return nil
        }
        return batteryPercent
    }

    var hasValidBattery: Bool {
        isOnline && clampedBatteryPercent != nil
    }

    /// Pil seviyesi %5'in altındaysa (0%..4%) robot kullanımı kilitlenir ve şarja tak uyarısı gösterilir
    var isBatteryDepleted: Bool {
        guard hasValidBattery, let pct = clampedBatteryPercent else { return false }
        return pct < 5
    }

    var isLowBattery: Bool {
        guard let pct = clampedBatteryPercent else { return false }
        return pct <= 20
    }

    var isCriticalBattery: Bool {
        guard let pct = clampedBatteryPercent else { return false }
        return pct <= 10
    }

    var batterySymbolName: String {
        guard let pct = clampedBatteryPercent else { return "battery.0" }
        switch pct {
        case 88...100: return "battery.100"
        case 63...87:  return "battery.75"
        case 38...62:  return "battery.50"
        case 13...37:  return "battery.25"
        default:       return "battery.0"
        }
    }
}

// MARK: - Robot Command

enum RobotCommand: String, CaseIterable {
    case forward  = "F"
    case backward = "B"
    case left     = "L"
    case right    = "R"
    case stop     = "S"
    case resetWiFi = "A"

    var displayName: String {
        switch self {
        case .forward:  return "İleri"
        case .backward: return "Geri"
        case .left:     return "Sol"
        case .right:    return "Sağ"
        case .stop:     return "Dur"
        case .resetWiFi: return "AP Modu"
        }
    }

    var systemIcon: String {
        switch self {
        case .forward:  return "arrow.up"
        case .backward: return "arrow.down"
        case .left:     return "arrow.left"
        case .right:    return "arrow.right"
        case .stop:     return "stop.fill"
        case .resetWiFi: return "wifi.exclamationmark"
        }
    }
}

// MARK: - Differential Drive Kinematics (46.5mm Wheel, 50 RPM, Rear Caster)

/// Sağ ve solda 46.5 mm çapında, 50 RPM özdeş DC redüktörlü iki tekerlek ve
/// arka ortada bir adet sarhoş tekerleğe (passive caster) sahip diferansiyel sürüş kinematik hesaplayıcısı.
enum RobotKinematics {
    /// Tekerlek çapı (mm)
    static let wheelDiameterMm: Double = 46.5
    /// Tekerlek çapı (cm)
    static let wheelDiameterCm: Double = wheelDiameterMm / 10.0 // 4.65 cm
    /// Motor devir hızı (RPM - dakikadaki devir sayısı)
    static let motorRPM: Double = 50.0
    /// Tekerlek çevresi: π × 4.65 cm ≈ 14.6084 cm (1 tam turda alınan doğrusal yol)
    static let wheelCircumferenceCm: Double = .pi * wheelDiameterCm
    /// 1 tam tekerlek turunun süresi: (60 / 50) × 1000 = 1200 ms
    static let wheelRevolutionMs: Double = (60.0 / motorRPM) * 1000.0
    /// Doğrusal hız: 14.6084 cm × (50 / 60) ≈ 12.1737 cm/sn
    static let linearSpeedCmPerSec: Double = wheelCircumferenceCm * (motorRPM / 60.0)
    /// 1 cm doğrusal ilerleme/gerileme için saf kinematik süre: 1000 / 12.1737 ≈ 82.1445 ms/cm
    static let msPerCm: Double = 1000.0 / linearSpeedCmPerSec
    /// DC redüktörlü motor + sarhoş tekerlek statik sürtünme kalkış telafisi (ms)
    static let linearStartupDeadTimeMs: Double = 14.0

    /// İki aktif tekerleğin merkezleri arasındaki iz genişliği (mm).
    /// UserDefaults üzerinden kalibre edilebilir; varsayılan 105.0 mm.
    static var trackWidthMm: Double {
        let saved = UserDefaults.standard.double(forKey: "robot.trackWidthMm")
        return (saved >= 50.0 && saved <= 250.0) ? saved : 105.0
    }

    /// Arka sarhoş tekerleğin (caster) yerinde dönüşlerde oluşturduğu yanal sürtünme/kayma telafi katsayısı
    static let casterTurnSlipFactor: Double = 1.06
    /// Yerinde dönüş başlangıç atalet telafisi (ms)
    static let turnStartupDeadTimeMs: Double = 16.0

    /// Kendi etrafında 1 tam tur (360°) dönüş süresi (ms):
    /// T_360 = 1200 ms × (trackWidthMm / 46.5 mm) × casterTurnSlipFactor
    static var fullTurn360NetMs: Double {
        wheelRevolutionMs * (trackWidthMm / wheelDiameterMm) * casterTurnSlipFactor
    }

    /// 1 derecelik dönüş için net süre (ms/derece) ≈ 8.0 ms/°
    static var msPerDegree: Double {
        fullTurn360NetMs / 360.0
    }

    /// Verilen santimetre (cm) mesafe için gereken motor çalışma süresi (ms).
    /// Örn: 1 cm → 96 ms, 2 cm → 178 ms, 5 cm → 425 ms, 10 cm → 835 ms
    static func durationMs(forDistanceCm cm: Double) -> Int {
        let clampedCm = max(0.2, min(cm, 300.0))
        let rawMs = clampedCm * msPerCm + linearStartupDeadTimeMs
        return max(25, Int(rawMs.rounded()))
    }

    /// Verilen açı (derece) kadar yerinde dönüş için gereken motor çalışma süresi (ms).
    /// Örn: 90° → 736 ms, 180° → 1456 ms, 360° (tam tur) → 2896 ms
    static func durationMs(forAngleDegrees degrees: Double) -> Int {
        let clampedDeg = max(5.0, min(abs(degrees), 1080.0))
        let rawMs = clampedDeg * msPerDegree + turnStartupDeadTimeMs
        return max(30, Int(rawMs.rounded()))
    }

    /// MOV sekansındaki değer dizgesini ("178", "2cm", "20mm", "90deg", "90derece", "1tur") milisaniyeye çevirir.
    static func parseTokenDurationMs(command: RobotCommand, rawValue: String) -> Int {
        let cleaned = rawValue
            .lowercased()
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".")

        if cleaned.hasSuffix("mm"), let mm = Double(cleaned.replacingOccurrences(of: "mm", with: "").trimmingCharacters(in: .whitespaces)) {
            return durationMs(forDistanceCm: mm / 10.0)
        }
        if cleaned.hasSuffix("cm"), let cm = Double(cleaned.replacingOccurrences(of: "cm", with: "").trimmingCharacters(in: .whitespaces)) {
            if command == .left || command == .right {
                // Eğer LLM yanlışlıkla dönüşe cm yazdıysa doğrusal yay uzunluğu olarak hesapla
                return durationMs(forDistanceCm: cm)
            }
            return durationMs(forDistanceCm: cm)
        }
        if cleaned.hasSuffix("tur"), let turns = Double(cleaned.replacingOccurrences(of: "tur", with: "").trimmingCharacters(in: .whitespaces)) {
            return durationMs(forAngleDegrees: turns * 360.0)
        }
        for degSuffix in ["derece", "deg", "°"] {
            if cleaned.hasSuffix(degSuffix),
               let deg = Double(cleaned.replacingOccurrences(of: degSuffix, with: "").trimmingCharacters(in: .whitespaces)) {
                return durationMs(forAngleDegrees: deg)
            }
        }
        if cleaned.hasSuffix("ms"), let ms = Double(cleaned.replacingOccurrences(of: "ms", with: "").trimmingCharacters(in: .whitespaces)) {
            return max(0, Int(ms.rounded()))
        }
        if let rawNum = Double(cleaned) {
            return max(0, Int(rawNum.rounded()))
        }
        return 200
    }

    /// Kullanıcının doğal Türkçe komutundan ("2 cm ileri git", "2 cm geri git", "kendi etrafında tam bir tur dön", "90 derece sağa dön" vb.)
    /// kesin fiziksel hareket adımlarını çıkarır.
    static func parseExplicitMovement(from userText: String) -> [(command: RobotCommand, durationMs: Int)]? {
        let normalized = normalizeTurkishNumbers(in: userText.lowercased())

        // Fotoğraf, mail, drive, saat, pil gibi hareket dışı sorgularda tetikleme
        let nonMovementBlockers = ["fotoğraf", "fotograf", "selfie", "mail", "e-posta", "drive", "hatırlat", "alarm", "takvim", "pil", "şarj", "sarj", "hava durumu"]
        if nonMovementBlockers.contains(where: { normalized.contains($0) }) {
            return nil
        }

        // Cümleyi sıralı alt komutlara böl ("2 cm ileri git sonra 2 cm geri git", "5 cm ileri git ve 90 derece sağa dön")
        let separators = [" daha sonra ", " ardından ", " ardindan ", " sonra ", " ve ", ",", ";"]
        var clauses = [normalized]
        for sep in separators {
            clauses = clauses.flatMap { $0.components(separatedBy: sep) }
        }

        var steps: [(command: RobotCommand, durationMs: Int)] = []

        for rawClause in clauses {
            let clause = rawClause.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clause.isEmpty else { continue }

            // 1) Tam tur / yarım tur / çeyrek tur / X tur dönüş kontrolü
            if clause.contains("tur") || clause.contains("etrafında") || clause.contains("etrafinda") {
                let isTurnVerb = clause.contains("dön") || clause.contains("don") || clause.contains("tur")
                if isTurnVerb {
                    let dir: RobotCommand = clause.contains("sağ") || clause.contains("sag") ? .right : .left
                    if clause.contains("yarım tur") || clause.contains("yarim tur") {
                        steps.append((dir, durationMs(forAngleDegrees: 180.0)))
                        continue
                    } else if clause.contains("çeyrek tur") || clause.contains("ceyrek tur") {
                        steps.append((dir, durationMs(forAngleDegrees: 90.0)))
                        continue
                    } else if let turns = extractNumber(before: "tur", in: clause) {
                        steps.append((dir, durationMs(forAngleDegrees: turns * 360.0)))
                        continue
                    } else if clause.contains("tam") || clause.contains("bir tur") || clause.contains("etrafında") || clause.contains("etrafinda") {
                        steps.append((dir, durationMs(forAngleDegrees: 360.0)))
                        continue
                    }
                }
            }

            // 2) Derece bazlı dönüş kontrolü ("90 derece sağa dön", "180 derece dön", "360 derece dön")
            if clause.contains("derece") || clause.contains("°") {
                if let deg = extractNumber(before: "derece", in: clause) ?? extractNumber(before: "°", in: clause) {
                    let dir: RobotCommand = (clause.contains("sağ") || clause.contains("sag")) ? .right : .left
                    steps.append((dir, durationMs(forAngleDegrees: deg)))
                    continue
                }
            }

            // 3) "arkana dön" / "geriye dön" (180 derece)
            if (clause.contains("arkana dön") || clause.contains("arkana don") || clause.contains("geriye dön") || clause.contains("geriye don")) && !clause.contains("cm") && !clause.contains("santim") {
                let dir: RobotCommand = (clause.contains("sağ") || clause.contains("sag")) ? .right : .left
                steps.append((dir, durationMs(forAngleDegrees: 180.0)))
                continue
            }

            // 4) Santimetre / Milimetre / Metre doğrusal hareket kontrolü ("2 cm ileri git", "2 cm geri git", "20 mm ileri")
            if let cmValue = extractDistanceCm(from: clause) {
                if clause.contains("geri") || clause.contains("arka") {
                    steps.append((.backward, durationMs(forDistanceCm: cmValue)))
                    continue
                } else if clause.contains("ileri") || clause.contains("öne") || clause.contains("one") || clause.contains("bana doğru") || clause.contains("gel") || clause.contains("git") {
                    if clause.contains("sol") {
                        steps.append((.left, durationMs(forDistanceCm: cmValue)))
                    } else if clause.contains("sağ") || clause.contains("sag") {
                        steps.append((.right, durationMs(forDistanceCm: cmValue)))
                    } else {
                        steps.append((.forward, durationMs(forDistanceCm: cmValue)))
                    }
                    continue
                }
            }
        }

        guard !steps.isEmpty else { return nil }
        steps.append((.stop, 0))
        return steps
    }

    private static func extractDistanceCm(from text: String) -> Double? {
        if let mm = extractNumber(before: "milimetre", in: text) ?? extractNumber(before: "mm", in: text) {
            return mm / 10.0
        }
        if let cm = extractNumber(before: "santimetre", in: text)
            ?? extractNumber(before: "santim", in: text)
            ?? extractNumber(before: "cm", in: text) {
            return cm
        }
        if let m = extractNumber(before: "metre", in: text) {
            return m * 100.0
        }
        return nil
    }

    private static func extractNumber(before unit: String, in text: String) -> Double? {
        let pattern = #"(\d+(?:[\.,]\d+)?)\s*"# + NSRegularExpression.escapedPattern(for: unit)
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let numRange = Range(match.range(at: 1), in: text) else {
            return nil
        }
        let numStr = String(text[numRange]).replacingOccurrences(of: ",", with: ".")
        return Double(numStr)
    }

    private static func normalizeTurkishNumbers(in text: String) -> String {
        var s = " " + text + " "
        let multiWordReplacements: [(String, String)] = [
            (" üç yüz altmış ", " 360 "),
            (" uc yuz altmis ", " 360 "),
            (" iki yüz yetmiş ", " 270 "),
            (" iki yuz yetmis ", " 270 "),
            (" yüz seksen ", " 180 "),
            (" yuz seksen ", " 180 "),
            (" kırk beş ", " 45 "),
            (" kirk bes ", " 45 "),
            (" bir buçuk ", " 1.5 "),
            (" bir bucuk ", " 1.5 "),
            (" iki buçuk ", " 2.5 "),
            (" iki bucuk ", " 2.5 "),
            (" tam bir tur ", " 1 tur "),
            (" tam tur ", " 1 tur ")
        ]
        for (k, v) in multiWordReplacements {
            s = s.replacingOccurrences(of: k, with: v)
        }
        let singleWordReplacements: [(String, String)] = [
            (" yüz ", " 100 "), (" yuz ", " 100 "),
            (" doksan ", " 90 "),
            (" seksen ", " 80 "),
            (" yetmiş ", " 70 "), (" yetmis ", " 70 "),
            (" altmış ", " 60 "), (" altmis ", " 60 "),
            (" elli ", " 50 "),
            (" kırk ", " 40 "), (" kirk ", " 40 "),
            (" otuz ", " 30 "),
            (" yirmi ", " 20 "),
            (" on beş ", " 15 "), (" on bes ", " 15 "),
            (" on ", " 10 "),
            (" dokuz ", " 9 "),
            (" sekiz ", " 8 "),
            (" yedi ", " 7 "),
            (" altı ", " 6 "), (" alti ", " 6 "),
            (" beş ", " 5 "), (" bes ", " 5 "),
            (" dört ", " 4 "), (" dort ", " 4 "),
            (" üç ", " 3 "), (" uc ", " 3 "),
            (" iki ", " 2 "),
            (" bir ", " 1 "),
            (" yarım ", " 0.5 "), (" yarim ", " 0.5 ")
        ]
        for (k, v) in singleWordReplacements {
            s = s.replacingOccurrences(of: k, with: v)
        }
        return s.trimmingCharacters(in: .whitespaces)
    }
}

// MARK: - Mock Data

extension Robot {
    static let mockRobots: [Robot] = [
        Robot(id: UUID(), name: "Milo-01", ipAddress: "192.168.1.45", lastSeen: Date(), isOnline: true),
        Robot(id: UUID(), name: "Milo-02", ipAddress: "192.168.1.67", lastSeen: Date().addingTimeInterval(-3600), isOnline: false)
    ]
}
