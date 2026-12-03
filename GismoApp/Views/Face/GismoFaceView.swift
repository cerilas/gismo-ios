import SwiftUI
import ARKit
import SceneKit
import GoogleSignIn

// MARK: - GismoEmotion (internal so ViewModel can reference via GismoEmotion.from)

enum GismoEmotion: CaseIterable, Identifiable {
    case veryHappy, happy, neutral, sad, angry, thoughtful, listening, surprised, sleeping

    var id: Self { self }

    static func from(_ name: GismoEmotionName) -> GismoEmotion {
        switch name {
        case .neutral:    return .neutral
        case .happy:      return .happy
        case .veryHappy:  return .veryHappy
        case .sad:        return .sad
        case .angry:      return .angry
        case .thoughtful: return .thoughtful
        case .listening:  return .listening
        case .surprised:  return .surprised
        case .sleeping:   return .sleeping
        }
    }

    var title: String {
        switch self {
        case .veryHappy:  "Çok mutlu"
        case .happy:      "Mutlu"
        case .neutral:    "Normal"
        case .sad:        "Üzgün"
        case .angry:      "Kızgın"
        case .thoughtful: "Düşünceli"
        case .listening:  "Dinliyor"
        case .surprised:  "Şaşırmış"
        case .sleeping:   "Uyuyor"
        }
    }

    var primary: Color {
        switch self {
        case .veryHappy:  Color(hex: "FFE66D")
        case .happy:      Color(hex: "00D4AA")
        case .neutral:    Color(hex: "72DDF7")
        case .sad:        Color(hex: "5B8FF9")
        case .angry:      Color(hex: "FF4560")
        case .thoughtful: Color(hex: "B794F4")
        case .listening:  Color(hex: "7AFBFF")
        case .surprised:  Color(hex: "FFB800")
        case .sleeping:   Color(hex: "3A4A6B")
        }
    }

    var secondary: Color {
        switch self {
        case .veryHappy:  Color(hex: "FF9F1C")
        case .happy:      Color(hex: "55E6C1")
        case .neutral:    Color(hex: "A7F3FF")
        case .sad:        Color(hex: "9EC5FF")
        case .angry:      Color(hex: "FF7A59")
        case .thoughtful: Color(hex: "7B61FF")
        case .listening:  Color(hex: "00D4AA")
        case .surprised:  Color(hex: "FFD166")
        case .sleeping:   Color(hex: "1A2340")
        }
    }

    var background: LinearGradient {
        LinearGradient(
            colors: [Color(hex: "05050A"), primary.opacity(0.22), Color(hex: "080812")],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    var eyeWidthRatio: CGFloat {
        switch self {
        case .surprised: 0.30
        case .angry:     0.36
        case .sad:       0.37
        case .listening: 0.34
        default:         0.38
        }
    }

    var eyeHeightRatio: CGFloat {
        switch self {
        case .veryHappy:  0.14
        case .happy:      0.16
        case .neutral:    0.22
        case .sad:        0.18
        case .angry:      0.18
        case .thoughtful: 0.20
        case .listening:  0.18
        case .surprised:  0.32
        case .sleeping:   0.04  // neredeyse kapalı
        }
    }

    var eyeSpacingRatio: CGFloat {
        switch self {
        case .surprised: 0.13
        case .angry:     0.10
        case .listening: 0.16
        case .sleeping:  0.12
        default:         0.12
        }
    }

    var eyeYOffsetRatio: CGFloat {
        switch self {
        case .sad:        0.04
        case .thoughtful: 0.02
        case .listening:  -0.01
        case .surprised:  -0.02
        default:          0
        }
    }

    var mouthYOffsetRatio: CGFloat {
        switch self {
        case .surprised: 0.02
        case .sad:       0.04
        default:         0
        }
    }

    var pulseDuration: Double {
        switch self {
        case .veryHappy:  0.9
        case .happy:      1.15
        case .angry:      0.55
        case .listening:  1.0
        case .surprised:  0.75
        case .sleeping:   3.5  // çok yavaş
        default:          1.8
        }
    }
}

// MARK: - GismoFaceView

struct GismoFaceView: View {
    @StateObject private var vm: GismoFaceViewModel
    @Environment(\.dismiss) private var dismiss
    @AppStorage(AIKeyStore.storageKey) private var aiKey: String = ""
    @AppStorage(AIKeyStore.consentStorageKey) private var aiConsentAccepted: Bool = false
    @State private var pulse = false
    @State private var blink = false
    @State private var floatPhase = false
    @State private var blinkTask: Task<Void, Never>? = nil
    @Environment(\.scenePhase) var scenePhase

    init(robot: Robot) {
        _vm = StateObject(wrappedValue: GismoFaceViewModel(robot: robot))
    }

    private var emotion: GismoEmotion { GismoEmotion.from(vm.currentEmotion) }

    var body: some View {
        GeometryReader { geometry in
            // ──── Ekran bölünmesi: göz takibi aktifse %58 yüz + %42 kamera ────
            let isSplit     = vm.isTrackingEnabled
            let panelW      = isSplit ? (geometry.size.width * 0.58).rounded(.down) : geometry.size.width
            let rightPanelW = max(0, geometry.size.width - panelW)
            let canvasSize  = isSplit
                ? min(panelW * 0.86, geometry.size.height * 1.18)
                : min(panelW * 0.92, geometry.size.height * 1.65)
            let eyeWidth    = canvasSize * emotion.eyeWidthRatio
            let eyeHeight   = canvasSize * emotion.eyeHeightRatio
            let hudBtnSize: CGFloat = isSplit ? 34 : 40

            ZStack {
                // Tam ekran arka plan (her iki panelin altında)
                emotion.background.ignoresSafeArea()

                // ── Yatay panel satırı ──────────────────────────────────────
                HStack(spacing: 0) {

                    // ─── Sol: Robot Yüzü ──────────────────────────────────────
                    ZStack {
                        RadialGradient(
                            colors: [emotion.primary.opacity(0.34), .clear],
                            center: .center,
                            startRadius: canvasSize * 0.08,
                            endRadius: canvasSize * 0.8
                        )
                        .frame(width: panelW, height: geometry.size.height)
                        .scaleEffect(pulse ? 1.08 : 0.94)
                        .animation(.easeInOut(duration: emotion.pulseDuration).repeatForever(autoreverses: true), value: pulse)
                        .allowsHitTesting(false)

                        FaceEffectLayer(emotion: emotion, canvasSize: canvasSize, floatPhase: floatPhase)
                            .frame(width: panelW, height: geometry.size.height)

                        VStack(spacing: canvasSize * 0.04) {
                            Spacer(minLength: canvasSize * 0.02)
                            HStack(spacing: canvasSize * emotion.eyeSpacingRatio) {
                                // Sol göz → lens modunda lens'e dönüşür
                                if vm.camera.lensMode {
                                    CameraLensEye(size: eyeWidth, color: emotion.primary)
                                        .transition(.scale.combined(with: .opacity))
                                } else {
                                    GismoEye(emotion: emotion, side: .left, width: eyeWidth, height: eyeHeight,
                                             isBlinking: blink, floatPhase: floatPhase)
                                        .transition(.scale.combined(with: .opacity))
                                }
                                GismoEye(emotion: emotion, side: .right, width: eyeWidth, height: eyeHeight,
                                         isBlinking: blink, floatPhase: floatPhase)
                            }
                            .animation(.spring(response: 0.4, dampingFraction: 0.65), value: vm.camera.lensMode)
                            .offset(y: canvasSize * emotion.eyeYOffsetRatio)
                            GismoMouth(
                                emotion: emotion,
                                size: canvasSize,
                                isSpeaking: vm.isSpeaking,
                                speechLevel: vm.speechLevel
                            )
                                .offset(y: canvasSize * emotion.mouthYOffsetRatio)
                            Spacer(minLength: canvasSize * 0.02)
                        }
                        .scaleEffect(
                            x: vm.isRobotBodyOnline ? 1.0 : 0.68,
                            y: vm.isRobotBodyOnline ? 1.0 : 0.015
                        )
                        .opacity(vm.isRobotBodyOnline ? 1.0 : 0.0)
                        .animation(.easeInOut(duration: 0.55), value: vm.isRobotBodyOnline)
                        .frame(width: panelW, height: geometry.size.height)

                        // Üst butonlar + duygu + durum (Futuristic Cyber HUD)
                        VStack(spacing: 0) {
                            HStack(spacing: isSplit ? 6 : 10) {
                                Button { dismiss() } label: {
                                    Image(systemName: "xmark")
                                        .font(.system(size: isSplit ? 12 : 14, weight: .bold))
                                        .foregroundColor(.white.opacity(0.9))
                                        .frame(width: hudBtnSize, height: hudBtnSize)
                                        .background(
                                            Circle()
                                                .fill(Color.black.opacity(0.38))
                                                .overlay(Circle().stroke(Color.white.opacity(0.14), lineWidth: 1))
                                        )
                                }
                                .buttonStyle(ScaleButtonStyle())

                                // Göz / Yüz Takip Butonu — aktifken neon halka + tek satır etiket
                                Button {
                                    withAnimation(.spring(response: 0.38, dampingFraction: 0.82)) {
                                        vm.isTrackingEnabled.toggle()
                                    }
                                } label: {
                                    HStack(spacing: 5) {
                                        if vm.isTrackingEnabled {
                                            Circle()
                                                .fill(emotion.primary)
                                                .frame(width: 6, height: 6)
                                                .shadow(color: emotion.primary, radius: 4)
                                        } else {
                                            Image(systemName: "viewfinder")
                                                .font(.system(size: 13, weight: .bold))
                                        }
                                        Text("TAKİP")
                                            .font(.system(size: 10, weight: .black, design: .monospaced))
                                            .lineLimit(1)
                                            .fixedSize(horizontal: true, vertical: false)
                                    }
                                    .foregroundColor(vm.isTrackingEnabled ? emotion.primary : .white.opacity(0.55))
                                    .padding(.horizontal, isSplit ? 10 : 12)
                                    .frame(height: hudBtnSize)
                                    .background(
                                        Capsule()
                                            .fill(
                                                vm.isTrackingEnabled
                                                    ? emotion.primary.opacity(0.18)
                                                    : Color.black.opacity(0.38)
                                            )
                                    )
                                    .overlay(
                                        Capsule()
                                            .stroke(
                                                vm.isTrackingEnabled ? emotion.primary.opacity(0.8) : Color.white.opacity(0.12),
                                                lineWidth: 1.3
                                            )
                                            .shadow(color: emotion.primary.opacity(vm.isTrackingEnabled ? 0.55 : 0), radius: 6)
                                    )
                                }
                                .buttonStyle(ScaleButtonStyle())

                                // Ses testi ikonu — dokunulduğunda Gismo sevimli robotik sesiyle konuşur
                                Button {
                                    vm.speakDemoGreeting()
                                } label: {
                                    Image(systemName: vm.isSpeaking ? "waveform" : "speaker.wave.2.fill")
                                        .font(.system(size: isSplit ? 12 : 14, weight: .bold))
                                        .foregroundColor(vm.isSpeaking ? emotion.primary : .white.opacity(0.8))
                                        .frame(width: hudBtnSize, height: hudBtnSize)
                                        .background(
                                            Circle()
                                                .fill(
                                                    vm.isSpeaking
                                                        ? emotion.primary.opacity(0.18)
                                                        : Color.black.opacity(0.38)
                                                )
                                                .overlay(
                                                    Circle()
                                                        .stroke(
                                                            vm.isSpeaking ? emotion.primary.opacity(0.7) : Color.white.opacity(0.12),
                                                            lineWidth: 1
                                                        )
                                                )
                                        )
                                }
                                .buttonStyle(ScaleButtonStyle())

                                // Klavye / Manuel Metin Giriş Butonu
                                Button {
                                    vm.openManualInputFromHUD()
                                } label: {
                                    Image(systemName: "keyboard.fill")
                                        .font(.system(size: isSplit ? 11 : 13, weight: .bold))
                                        .foregroundColor(vm.activeManualInputPrompt != nil ? emotion.primary : .white.opacity(0.8))
                                        .frame(width: hudBtnSize, height: hudBtnSize)
                                        .background(
                                            Circle()
                                                .fill(
                                                    vm.activeManualInputPrompt != nil
                                                        ? emotion.primary.opacity(0.18)
                                                        : Color.black.opacity(0.38)
                                                )
                                                .overlay(
                                                    Circle()
                                                        .stroke(
                                                            vm.activeManualInputPrompt != nil ? emotion.primary.opacity(0.7) : Color.white.opacity(0.12),
                                                            lineWidth: 1
                                                        )
                                                )
                                        )
                                }
                                .buttonStyle(ScaleButtonStyle())

                                Spacer(minLength: 6)

                                // Sağ üst: Duygu & Robot Durum Rozeti + Canlı Pil Göstergesi (tek satır garantili)
                                HStack(spacing: isSplit ? 6 : 8) {
                                    if vm.isRobotBodyOnline, vm.robot.hasValidBattery, let pct = vm.robot.clampedBatteryPercent {
                                        let batteryColor: Color = pct <= 15 ? .gDanger : (pct <= 30 ? .gWarning : .gSuccess)
                                        HStack(spacing: 3) {
                                            Image(systemName: vm.robot.batterySymbolName)
                                                .font(.system(size: isSplit ? 10 : 11, weight: .bold))
                                                .foregroundColor(batteryColor)
                                            Text("%\(pct)")
                                                .font(.system(size: 10, weight: .black, design: .monospaced))
                                                .foregroundColor(.white.opacity(0.92))
                                                .lineLimit(1)
                                                .fixedSize(horizontal: true, vertical: false)
                                        }
                                        .padding(.horizontal, isSplit ? 6 : 8)
                                        .padding(.vertical, 4)
                                        .background(
                                            Capsule()
                                                .fill(batteryColor.opacity(0.16))
                                                .overlay(
                                                    Capsule()
                                                        .stroke(batteryColor.opacity(0.35), lineWidth: 1)
                                                )
                                        )
                                        .fixedSize(horizontal: true, vertical: false)
                                    }

                                    VStack(alignment: .trailing, spacing: 1) {
                                        Text(emotion.title)
                                            .font(.system(size: isSplit ? 12 : 15, weight: .black, design: .rounded))
                                            .foregroundColor(.white)
                                            .lineLimit(1)
                                            .minimumScaleFactor(0.8)
                                        Text(vm.robot.name.uppercased())
                                            .font(.system(size: isSplit ? 9 : 10, weight: .bold, design: .monospaced))
                                            .foregroundColor(emotion.primary.opacity(0.85))
                                            .tracking(0.6)
                                            .lineLimit(1)
                                            .minimumScaleFactor(0.8)
                                    }
                                    .fixedSize(horizontal: true, vertical: false)

                                    Circle()
                                        .fill(emotion.primary)
                                        .frame(width: 7, height: 7)
                                        .shadow(color: emotion.primary, radius: 6)
                                }
                                .padding(.horizontal, isSplit ? 10 : 14)
                                .padding(.vertical, isSplit ? 5 : 7)
                                .background(
                                    Capsule()
                                        .fill(Color.black.opacity(0.36))
                                        .overlay(
                                            Capsule()
                                                .stroke(emotion.primary.opacity(0.28), lineWidth: 1)
                                        )
                                )
                                .fixedSize(horizontal: true, vertical: false)
                            }
                            .padding(.horizontal, isSplit ? 12 : 22)
                            .padding(.top, 14)

                            Spacer()

                            // AI yanıt balonu
                            if vm.showResponse && !vm.aiResponse.isEmpty {
                                Text(vm.aiResponse)
                                    .font(.system(size: isSplit ? 14 : 15, weight: .semibold, design: .rounded))
                                    .foregroundColor(.white)
                                    .multilineTextAlignment(.center)
                                    .lineLimit(3)
                                    .minimumScaleFactor(0.85)
                                    .padding(.horizontal, isSplit ? 16 : 22)
                                    .padding(.vertical, isSplit ? 10 : 13)
                                    .background(
                                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                                            .fill(Color.black.opacity(0.62))
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 20, style: .continuous)
                                                    .stroke(
                                                        LinearGradient(
                                                            colors: [emotion.primary.opacity(0.65), emotion.secondary.opacity(0.25)],
                                                            startPoint: .topLeading,
                                                            endPoint: .bottomTrailing
                                                        ),
                                                        lineWidth: 1.2
                                                    )
                                            )
                                            .shadow(color: emotion.primary.opacity(0.22), radius: 14, x: 0, y: 6)
                                    )
                                    .padding(.horizontal, isSplit ? 14 : 24)
                                    .padding(.bottom, 6)
                                    .transition(.opacity.combined(with: .move(edge: .bottom)))
                            }

                            // Canlı transkript
                            if !vm.liveTranscript.isEmpty {
                                Text(vm.liveTranscript)
                                    .font(.system(size: 12, weight: .medium, design: .rounded))
                                    .foregroundColor(.white.opacity(0.55))
                                    .lineLimit(1)
                                    .truncationMode(.head)
                                    .padding(.horizontal, isSplit ? 16 : 28)
                                    .padding(.bottom, 4)
                                    .transition(.opacity)
                            }

                            // Durum göstergesi (Glass Capsule)
                            HStack(spacing: 7) {
                                if vm.isThinking {
                                    ProgressView().tint(emotion.primary).scaleEffect(0.75)
                                    Text("DÜŞÜNÜYOR...")
                                        .font(.system(size: 10, weight: .black, design: .monospaced))
                                        .tracking(0.8)
                                        .foregroundColor(.white.opacity(0.7))
                                        .lineLimit(1)
                                        .fixedSize(horizontal: true, vertical: false)
                                } else if vm.isSpeaking {
                                    Image(systemName: "waveform")
                                        .font(.system(size: 12, weight: .bold))
                                        .foregroundColor(emotion.primary)
                                        .scaleEffect(1.0 + vm.speechLevel * 0.35)
                                    Text("KONUŞUYOR")
                                        .font(.system(size: 10, weight: .black, design: .monospaced))
                                        .tracking(0.8)
                                        .foregroundColor(emotion.primary)
                                        .lineLimit(1)
                                        .fixedSize(horizontal: true, vertical: false)
                                } else if vm.permissionDenied {
                                    Button {
                                        if let url = URL(string: UIApplication.openSettingsURLString) {
                                            UIApplication.shared.open(url)
                                        }
                                    } label: {
                                        HStack(spacing: 6) {
                                            Image(systemName: "mic.slash").font(.system(size: 11)).foregroundColor(.red.opacity(0.85))
                                            Text("MİKROFON İZNİ • AYARLAR")
                                                .font(.system(size: 10, weight: .black, design: .monospaced))
                                                .foregroundColor(.red.opacity(0.85))
                                                .lineLimit(1)
                                                .fixedSize(horizontal: true, vertical: false)
                                        }
                                    }
                                    .buttonStyle(.plain)
                                } else {
                                    MicPulseIndicator(isActive: vm.isListening, color: emotion.primary)
                                    Text(vm.isListening ? "DİNLİYOR" : "HAZIRLANIYOR...")
                                        .font(.system(size: 10, weight: .black, design: .monospaced))
                                        .tracking(0.8)
                                        .foregroundColor(.white.opacity(0.6))
                                        .lineLimit(1)
                                        .fixedSize(horizontal: true, vertical: false)
                                }
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 6)
                            .background(
                                Capsule()
                                    .fill(Color.black.opacity(0.34))
                                    .overlay(
                                        Capsule()
                                            .stroke(Color.white.opacity(0.10), lineWidth: 1)
                                    )
                            )
                            .fixedSize(horizontal: true, vertical: false)
                            .padding(.bottom, 14)
                        }
                        .frame(width: panelW, height: geometry.size.height)
                    }
                    .frame(width: panelW, height: geometry.size.height)
                    .clipped()

                    // ─── Sağ: Kamera Takip Paneli ─────────────────────────
                    if isSplit {
                        CameraTrackingPanel(vm: vm, vision: vm.vision, emotion: emotion)
                            .frame(width: rightPanelW, height: geometry.size.height)
                            .clipped()
                            .transition(.move(edge: .trailing).combined(with: .opacity))
                    }
                }
                .frame(width: geometry.size.width, height: geometry.size.height)
                .animation(.spring(response: 0.42, dampingFraction: 0.84), value: vm.isTrackingEnabled)

                // Shutter flaşı — tam ekran
                if vm.camera.shutterFlash {
                    Color.white
                        .ignoresSafeArea()
                        .allowsHitTesting(false)
                        .transition(.opacity)
                        .zIndex(9)
                }

                // Fotoğraf önizleme overlay — tam ekran
                if vm.camera.showPreview, let photo = vm.camera.capturedImage {
                    ZStack {
                        emotion.background
                            .ignoresSafeArea()
                            .overlay(
                                RadialGradient(
                                    colors: [emotion.primary.opacity(0.4), emotion.secondary.opacity(0.15)],
                                    center: .center, startRadius: 40, endRadius: 280
                                )
                            )

                        VStack(spacing: 16) {
                            VStack(spacing: 0) {
                                Image(uiImage: photo)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 240, height: 200)
                                    .clipped()
                                    .clipShape(RoundedRectangle(cornerRadius: 4))

                                Rectangle()
                                    .fill(Color.white)
                                    .frame(width: 240, height: 44)
                                    .overlay(
                                        Text("\(vm.activeRobotName) ile selfie 📸")
                                            .font(.system(size: 13, weight: .medium, design: .rounded))
                                            .foregroundColor(Color(hex: "333333"))
                                    )
                            }
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                            .shadow(color: .black.opacity(0.35), radius: 20, x: 0, y: 8)
                            .rotationEffect(.degrees(-2))

                            HStack(spacing: 6) {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundColor(emotion.primary)
                                Text("Galeriye kaydedildi")
                                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                                    .foregroundColor(.white)
                            }
                            .padding(.horizontal, 18)
                            .padding(.vertical, 8)
                            .background(Capsule().fill(Color.black.opacity(0.45)))
                        }
                    }
                    .transition(.opacity.combined(with: .scale(scale: 0.92)))
                    .zIndex(10)
                }

                // 1. sesli denemeden sonra başarısız olunduğunda açılan Manuel Metin Giriş Kutusu
                if let prompt = vm.activeManualInputPrompt, vm.isRobotBodyOnline {
                    ManualInputOverlayView(
                        prompt: prompt,
                        text: $vm.manualInputText,
                        accentColor: emotion.primary,
                        onSubmit: { val in vm.submitManualInput(val) },
                        onCancel: { vm.dismissManualInput() }
                    )
                    .transition(.opacity.combined(with: .scale(scale: 0.94)))
                    .zIndex(15)
                }

                // Robot gövdesi kapandığında / bağlantı koptuğunda kapanma animasyonu ve kilit ekranı
                if !vm.isRobotBodyOnline {
                    RobotBodyPowerOffOverlay(
                        robotName: vm.robot.name,
                        onClose: { dismiss() }
                    )
                    .transition(.opacity)
                    .zIndex(20)
                } else if vm.robot.isBatteryDepleted, let pct = vm.robot.clampedBatteryPercent {
                    LowBatteryLockOverlay(
                        robotName: vm.robot.name,
                        batteryPercent: pct,
                        onClose: { dismiss() }
                    )
                    .transition(.opacity)
                    .zIndex(21)
                }
            }
        }
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .contentShape(Rectangle())
        .onTapGesture {
            if vm.currentEmotion == .sleeping {
                vm.wakeUp()
            }
        }
        .onAppear {
            AppOrientation.lock([.landscapeLeft, .landscapeRight])
            pulse = true
            floatPhase = true
            blinkTask = scheduleBlink()
            vm.onAppear()
        }
        .onChange(of: aiKey) { newValue in
            if !newValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && aiConsentAccepted {
                vm.onKeyUpdated()
            }
        }
        .onChange(of: aiConsentAccepted) { accepted in
            if accepted && !aiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                vm.onKeyUpdated()
            }
        }
        .onDisappear {
            AppOrientation.lock(.portrait)
            blinkTask?.cancel()
            vm.onDisappear()
        }
        .animation(.easeInOut(duration: 0.3), value: vm.showResponse)
        .animation(.easeInOut(duration: 0.2), value: vm.liveTranscript)
        .onChange(of: scenePhase) { newPhase in
            if newPhase == .active {
                print("[App] Foreground - Gismo resuming...")
                vm.onAppear()
            } else if newPhase == .background {
                print("[App] Background - Gismo sleeping...")
                vm.onDisappear()
            }
        }
    }

    @discardableResult
    private func scheduleBlink() -> Task<Void, Never> {
        Task { @MainActor in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(Double.random(in: 0.6...1.6)))
                guard !Task.isCancelled else { break }
                withAnimation(.easeInOut(duration: 0.06)) { blink = true }
                try? await Task.sleep(for: .milliseconds(80))
                guard !Task.isCancelled else { break }
                withAnimation(.easeInOut(duration: 0.09)) { blink = false }
            }
        }
    }
}

// MARK: - Mic Pulse Indicator

private struct MicPulseIndicator: View {
    let isActive: Bool
    let color: Color
    @State private var pulse = false

    var body: some View {
        ZStack {
            Circle()
                .fill(color.opacity(0.25))
                .frame(width: 18, height: 18)
                .scaleEffect(pulse && isActive ? 1.5 : 1.0)
                .opacity(pulse && isActive ? 0 : 0.6)
                .animation(.easeOut(duration: 0.9).repeatForever(autoreverses: false), value: pulse)
            Image(systemName: "mic.fill")
                .font(.system(size: 9, weight: .bold))
                .foregroundColor(isActive ? color : .white.opacity(0.3))
        }
        .onAppear { pulse = true }
    }
}

// MARK: - Eye Side

private enum EyeSide { case left, right }

// MARK: - GismoEye

private struct GismoEye: View {
    let emotion: GismoEmotion
    let side: EyeSide
    let width: CGFloat
    let height: CGFloat
    let isBlinking: Bool
    let floatPhase: Bool

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: height * 0.48, style: .continuous)
                .fill(LinearGradient(colors: [emotion.primary, emotion.secondary], startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: width, height: isBlinking ? max(8, height * 0.08) : height)
                .shadow(color: emotion.primary.opacity(0.8), radius: 26, x: 0, y: 0)
                .overlay(alignment: .topLeading) {
                    if !isBlinking && emotion != .angry && emotion != .sad {
                        Capsule()
                            .fill(Color.white.opacity(0.65))
                            .frame(width: width * 0.22, height: max(5, height * 0.12))
                            .offset(x: width * 0.18, y: height * 0.17)
                    }
                }
                .rotationEffect(rotation)

            if emotion == .surprised && !isBlinking {
                Circle()
                    .fill(Color.white.opacity(0.86))
                    .frame(width: width * 0.16, height: width * 0.16)
                    .offset(x: side == .left ? width * 0.15 : -width * 0.15, y: -height * 0.12)
            }
        }
        .offset(y: floatPhase ? floatingOffset : -floatingOffset)
        .animation(.easeInOut(duration: 1.2).repeatForever(autoreverses: true), value: floatPhase)
    }

    private var rotation: Angle {
        switch emotion {
        case .sad:        side == .left ? .degrees(8)   : .degrees(-8)
        case .angry:      side == .left ? .degrees(-11) : .degrees(11)
        case .thoughtful: side == .left ? .degrees(-4)  : .degrees(5)
        case .listening:  side == .left ? .degrees(4)   : .degrees(-4)
        default:          .degrees(0)
        }
    }

    private var floatingOffset: CGFloat {
        switch emotion {
        case .veryHappy: -8
        case .happy:     -5
        case .surprised: -4
        case .listening: -3
        case .sad:        3
        default:          2
        }
    }
}

// MARK: - GismoMouth

private struct GismoMouth: View {
    let emotion: GismoEmotion
    let size: CGFloat
    var isSpeaking: Bool = false
    var speechLevel: CGFloat = 0.0

    var body: some View {
        Group {
            if isSpeaking {
                speakingMouth
            } else {
                switch emotion {
                case .veryHappy:
                    SmileShape(depth: size * 0.12)
                        .stroke(emotion.primary, style: StrokeStyle(lineWidth: max(9, size * 0.022), lineCap: .round))
                        .frame(width: size * 0.30, height: size * 0.16)
                case .happy:
                    SmileShape(depth: size * 0.085)
                        .stroke(emotion.primary, style: StrokeStyle(lineWidth: max(8, size * 0.019), lineCap: .round))
                        .frame(width: size * 0.25, height: size * 0.13)
                case .neutral:
                    Capsule().fill(emotion.primary.opacity(0.72))
                        .frame(width: size * 0.22, height: max(7, size * 0.016))
                case .sad:
                    SmileShape(depth: -size * 0.08)
                        .stroke(emotion.primary, style: StrokeStyle(lineWidth: max(8, size * 0.019), lineCap: .round))
                        .frame(width: size * 0.24, height: size * 0.12)
                case .angry:
                    Capsule().fill(emotion.primary)
                        .frame(width: size * 0.20, height: max(8, size * 0.018))
                        .rotationEffect(.degrees(-4))
                case .thoughtful:
                    Capsule().fill(emotion.primary.opacity(0.75))
                        .frame(width: size * 0.13, height: max(8, size * 0.018))
                        .offset(x: size * 0.05)
                case .listening:
                    HStack(spacing: size * 0.018) {
                        ForEach(0..<3, id: \.self) { index in
                            Capsule()
                                .fill(emotion.primary.opacity(0.86))
                                .frame(width: max(7, size * 0.016), height: size * CGFloat(0.030 + Double(index) * 0.018))
                        }
                    }
                case .surprised:
                    Circle()
                        .stroke(emotion.primary, lineWidth: max(8, size * 0.020))
                        .frame(width: size * 0.12, height: size * 0.12)
                        .shadow(color: emotion.primary.opacity(0.65), radius: 16, x: 0, y: 0)
                case .sleeping:
                    Capsule()
                        .fill(emotion.primary.opacity(0.5))
                        .frame(width: size * 0.10, height: max(6, size * 0.013))
                        .offset(y: size * 0.01)
                }
            }
        }
        .shadow(color: emotion.primary.opacity(0.55), radius: 12, x: 0, y: 0)
    }

    private var speakingMouth: some View {
        let clamped = max(0.05, min(1.0, speechLevel))
        let mouthWidth = size * (0.18 + (1.0 - clamped * 0.25) * 0.08)
        let mouthHeight = max(size * 0.022, size * (0.024 + clamped * 0.135))
        let cornerRadius = min(mouthWidth, mouthHeight) * 0.48

        return ZStack(alignment: .bottom) {
            // İç ağız dolgusu
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(emotion.primary.opacity(0.22 + Double(clamped) * 0.25))
                .frame(width: mouthWidth, height: mouthHeight)

            // Sevimli alt dil/parıltı detayı (ağız açıldığında belirir)
            if clamped > 0.25 {
                Capsule()
                    .fill(emotion.secondary.opacity(0.65))
                    .frame(width: mouthWidth * 0.55, height: mouthHeight * 0.36)
                    .padding(.bottom, max(2, mouthHeight * 0.08))
            }

            // Parlak dış ağız çizgisi
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .stroke(
                    LinearGradient(
                        colors: [emotion.primary, emotion.secondary],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: max(6, size * 0.016)
                )
                .frame(width: mouthWidth, height: mouthHeight)
        }
        .animation(.interactiveSpring(response: 0.08, dampingFraction: 0.72), value: speechLevel)
    }
}

// MARK: - SmileShape

private struct SmileShape: Shape {
    let depth: CGFloat
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.midY))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.midY), control: CGPoint(x: rect.midX, y: rect.midY + depth))
        return path
    }
}

// MARK: - FaceEffectLayer

private struct FaceEffectLayer: View {
    let emotion: GismoEmotion
    let canvasSize: CGFloat
    let floatPhase: Bool

    var body: some View {
        ZStack {
            switch emotion {
            case .veryHappy:  sparkleField(count: 12)
            case .happy:      sparkleField(count: 7)
            case .neutral:    orbitDots
            case .sad:        tearDrops
            case .angry:      angerMarks
            case .thoughtful: thoughtBubbles
            case .listening:  listeningWaves
            case .surprised:  surpriseLines
            case .sleeping:   sleepingZzzs
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .drawingGroup()          // GPU'da rasterize et — CPU yükü düşer
        .allowsHitTesting(false)
    }

    private func sparkleField(count: Int) -> some View {
        ForEach(0..<count, id: \.self) { index in
            Image(systemName: index.isMultiple(of: 2) ? "sparkle" : "star.fill")
                .font(.system(size: canvasSize * CGFloat(0.026 + Double(index % 3) * 0.006), weight: .bold))
                .foregroundColor(index.isMultiple(of: 2) ? emotion.primary : emotion.secondary)
                .opacity(0.78)
                .rotationEffect(.degrees(floatPhase ? Double(index * 28 + 22) : Double(index * 28 - 22)))
                .scaleEffect(floatPhase ? 1.28 : 0.72)
                .offset(
                    x: cos(Double(index) * 1.7) * canvasSize * (emotion == .veryHappy ? 0.50 : 0.42),
                    y: sin(Double(index) * 1.2) * canvasSize * (emotion == .veryHappy ? 0.32 : 0.26) + (floatPhase ? -24 : 18)
                )
                .animation(.easeInOut(duration: 0.72 + Double(index % 4) * 0.12).repeatForever(autoreverses: true), value: floatPhase)
        }
    }

    private var orbitDots: some View {
        ForEach(0..<8, id: \.self) { index in
            Circle()
                .fill(emotion.primary.opacity(0.32))
                .frame(width: canvasSize * 0.018, height: canvasSize * 0.018)
                .offset(x: cos(Double(index) * .pi / 4) * canvasSize * 0.36,
                        y: sin(Double(index) * .pi / 4) * canvasSize * 0.22)
        }
    }

    private var tearDrops: some View {
        TimelineView(.periodic(from: .now, by: 1.0/30.0)) { timeline in
            let now = timeline.date.timeIntervalSinceReferenceDate
            ZStack {
                ForEach(0..<8, id: \.self) { index in
                    let duration = 0.95 + Double(index % 3) * 0.18
                    let delay = Double(index) * 0.17
                    let progress = ((now + delay).truncatingRemainder(dividingBy: duration)) / duration
                    let easedProgress = pow(progress, 1.28)
                    let xSide: CGFloat = index.isMultiple(of: 2) ? -1 : 1
                    let xSpread = canvasSize * (0.18 + CGFloat(index % 4) * 0.038)
                    Image(systemName: "drop.fill")
                        .font(.system(size: canvasSize * CGFloat(0.038 + Double(index % 2) * 0.012), weight: .bold))
                        .foregroundColor(Color(hex: "8EDBFF")).opacity(0.82)
                        .offset(x: xSide * xSpread + sin(now * 3.0 + Double(index)) * canvasSize * 0.010,
                                y: -canvasSize * 0.04 + canvasSize * 0.46 * CGFloat(easedProgress))
                        .opacity(1.0 - max(0, CGFloat(progress) - 0.72) / 0.28)
                }
            }
        }
    }

    private var angerMarks: some View {
        TimelineView(.periodic(from: .now, by: 1.0/30.0)) { timeline in
            let now = timeline.date.timeIntervalSinceReferenceDate
            let flash = sin(now * 18.0) > 0.18
            let hardFlash = sin(now * 37.0) > 0.72
            let shakeX = sin(now * 48.0) * canvasSize * 0.012
            ZStack {
                ForEach(0..<9, id: \.self) { index in
                    let side: CGFloat = index.isMultiple(of: 2) ? -1 : 1
                    let phase = now * (8.0 + Double(index % 3) * 2.3) + Double(index)
                    let isLit = sin(phase) > 0.25
                    Image(systemName: "bolt.fill")
                        .font(.system(size: canvasSize * CGFloat(0.052 + Double(index % 3) * 0.018), weight: .black))
                        .foregroundStyle(LinearGradient(colors: [hardFlash ? .white : emotion.secondary, emotion.primary], startPoint: .top, endPoint: .bottom))
                        .shadow(color: emotion.primary.opacity(isLit ? 0.95 : 0.25), radius: isLit ? 20 : 5)
                        .opacity(isLit ? 1.0 : 0.18)
                        .scaleEffect(isLit ? 1.25 : 0.68)
                        .offset(x: side * canvasSize * (0.18 + CGFloat(index % 4) * 0.085) + shakeX,
                                y: -canvasSize * (0.18 + CGFloat(index % 3) * 0.08))
                }
            }
            .offset(x: shakeX)
        }
    }

    private var thoughtBubbles: some View {
        VStack(spacing: canvasSize * 0.018) {
            Text("...").font(.system(size: canvasSize * 0.09, weight: .black, design: .rounded)).foregroundColor(emotion.primary)
            HStack(spacing: canvasSize * 0.018) {
                Circle().fill(emotion.primary.opacity(0.7)).frame(width: canvasSize * 0.026, height: canvasSize * 0.026)
                Circle().fill(emotion.primary.opacity(0.45)).frame(width: canvasSize * 0.018, height: canvasSize * 0.018)
            }
        }
        .offset(x: canvasSize * 0.28, y: -canvasSize * 0.22 + (floatPhase ? -8 : 8))
        .animation(.easeInOut(duration: 1.4).repeatForever(autoreverses: true), value: floatPhase)
    }

    private var listeningWaves: some View {
        TimelineView(.periodic(from: .now, by: 1.0/30.0)) { timeline in
            let now = timeline.date.timeIntervalSinceReferenceDate
            ZStack {
                ForEach(0..<4, id: \.self) { index in
                    let progress = CGFloat((now + Double(index) * 0.22).truncatingRemainder(dividingBy: 1.1) / 1.1)
                    let scale = 0.76 + progress * 0.52
                    RoundedRectangle(cornerRadius: 34, style: .continuous)
                        .stroke(emotion.primary.opacity(0.66 * (1.0 - progress)), lineWidth: max(2, canvasSize * 0.005))
                        .frame(width: canvasSize * 0.58, height: canvasSize * 0.25)
                        .scaleEffect(x: scale, y: scale * 0.92)
                }
                HStack(spacing: canvasSize * 0.62) {
                    listeningBars(side: -1, now: now)
                    listeningBars(side: 1, now: now)
                }
            }
        }
    }

    private func listeningBars(side: CGFloat, now: TimeInterval) -> some View {
        HStack(alignment: .center, spacing: canvasSize * 0.010) {
            ForEach(0..<5, id: \.self) { index in
                let beat = CGFloat((sin(now * (4.4 + Double(index) * 0.7) + Double(index) * 1.3) + 1) / 2)
                Capsule()
                    .fill(LinearGradient(colors: [emotion.primary, emotion.secondary], startPoint: .top, endPoint: .bottom))
                    .frame(width: canvasSize * 0.013, height: canvasSize * (0.035 + beat * 0.115))
                    .shadow(color: emotion.primary.opacity(0.58), radius: 9)
            }
        }
        .scaleEffect(x: side, y: 1)
    }

    private var surpriseLines: some View {
        ForEach(0..<10, id: \.self) { index in
            Capsule()
                .fill(emotion.primary.opacity(0.70))
                .frame(width: canvasSize * 0.01, height: canvasSize * 0.07)
                .offset(y: -canvasSize * 0.34)
                .rotationEffect(.degrees(Double(index) * 36))
                .offset(x: cos(Double(index) * .pi / 5) * canvasSize * 0.34,
                        y: sin(Double(index) * .pi / 5) * canvasSize * 0.20)
                .scaleEffect(floatPhase ? 1.28 : 0.72)
                .opacity(floatPhase ? 0.95 : 0.45)
                .animation(.easeInOut(duration: 0.46).repeatForever(autoreverses: true), value: floatPhase)
        }
    }

    private var sleepingZzzs: some View {
        TimelineView(.periodic(from: .now, by: 1.0/30.0)) { timeline in
            let now = timeline.date.timeIntervalSinceReferenceDate
            ZStack {
                ForEach(0..<4, id: \.self) { index in
                    let delay = Double(index) * 0.9
                    let duration = 2.8
                    let progress = CGFloat(((now + delay).truncatingRemainder(dividingBy: duration)) / duration)
                    let size = canvasSize * CGFloat(0.055 + Double(index) * 0.018)
                    Text("Z")
                        .font(.system(size: size, weight: .black, design: .rounded))
                        .foregroundColor(Color(hex: "7A9FD4").opacity(Double(0.85 - progress * 0.6)))
                        .shadow(color: Color(hex: "3A6EA8").opacity(0.5), radius: 8)
                        .offset(
                            x: canvasSize * 0.22 + CGFloat(index) * canvasSize * 0.06 + sin(now * 0.8 + Double(index)) * canvasSize * 0.03,
                            y: -canvasSize * 0.08 - progress * canvasSize * 0.35
                        )
                        .scaleEffect(0.7 + Double(progress) * 0.5)
                }
            }
        }
    }
}

// MARK: - CameraLensEye

struct CameraLensEye: View {
    let size: CGFloat
    let color: Color
    @State private var rotating = false
    @State private var iris: CGFloat = 0.55

    var body: some View {
        ZStack {
            // Dış çerçeve
            Circle()
                .fill(Color.black)
                .frame(width: size, height: size)
                .overlay(Circle().stroke(color, lineWidth: 2.5))
                .shadow(color: color.opacity(0.8), radius: 12)

            // Diyafram bıçakları (6 adet)
            ForEach(0..<6, id: \.self) { i in
                Capsule()
                    .fill(color.opacity(0.35))
                    .frame(width: size * 0.12, height: size * 0.42)
                    .offset(y: -size * 0.18)
                    .rotationEffect(.degrees(Double(i) * 60 + (rotating ? 30 : 0)))
                    .animation(.easeInOut(duration: 0.5).delay(Double(i) * 0.05), value: rotating)
            }

            // İç iris halkalar
            ForEach([0.68, 0.48, 0.28], id: \.self) { ratio in
                Circle()
                    .stroke(color.opacity(ratio == 0.68 ? 0.6 : ratio == 0.48 ? 0.4 : 0.25), lineWidth: 1.5)
                    .frame(width: size * ratio, height: size * ratio)
            }

            // Merkez — parlak nokta
            Circle()
                .fill(
                    RadialGradient(colors: [color, color.opacity(0.3)],
                                   center: .center, startRadius: 0, endRadius: size * 0.12)
                )
                .frame(width: size * (iris * 0.42), height: size * (iris * 0.42))

            // Lens parıltısı
            Ellipse()
                .fill(Color.white.opacity(0.55))
                .frame(width: size * 0.12, height: size * 0.07)
                .offset(x: -size * 0.09, y: -size * 0.11)
                .blur(radius: 2)
        }
        .frame(width: size, height: size)
        .onAppear {
            withAnimation(.easeInOut(duration: 0.4)) { rotating = true }
            withAnimation(.easeInOut(duration: 0.6).repeatForever(autoreverses: true)) { iris = 0.85 }
        }
    }
}

// MARK: - ARCameraPreviewView

/// ARKit'in çalışan session'ını paylaşarak kamera görüntüsünü SwiftUI içinde canlı gösterir.
/// Ayrı bir AVCaptureSession açmaz — mevcut ARSession kullanılır (paralel çalışma).
private struct ARCameraPreviewView: UIViewRepresentable {
    let session: ARSession

    func makeUIView(context: Context) -> ARSCNView {
        let view = ARSCNView(frame: .zero)
        view.session                      = session
        view.scene                        = SCNScene()
        view.automaticallyUpdatesLighting = false
        view.rendersCameraGrain           = false
        view.rendersMotionBlur            = false
        view.antialiasingMode             = .none
        view.preferredFramesPerSecond     = 30
        view.contentMode                  = .scaleAspectFill
        view.clipsToBounds                = true
        view.isUserInteractionEnabled     = false
        view.backgroundColor              = .black
        view.showsStatistics              = false
        return view
    }
    func updateUIView(_ uiView: ARSCNView, context: Context) {}
}

// MARK: - CameraTrackingPanel

/// Kamera takip modu aktifken sağ tarafta gösterilen panel.
/// ARKit'in mevcut session'ını paylaşarak canlı kamera akışını gösterir,
/// Vision'dan gelen yüz bbox ve vücut iskeleti üzerine overlay çizer.
private struct CameraTrackingPanel: View {
    @ObservedObject var vm: GismoFaceViewModel
    @ObservedObject var vision: GismoVisionService
    let emotion: GismoEmotion

    @State private var scanOffset: CGFloat = -1   // scan çizgisi (-1 → +1)
    @State private var statusPulse = false

    var body: some View {
        GeometryReader { panelGeo in
            ZStack {
                // ── Kamera akışı (panel sınırlarına kilitli) ──────────────
                Color.black

                ARCameraPreviewView(session: vision.session)
                    .frame(width: panelGeo.size.width, height: panelGeo.size.height)
                    .clipped()

                // ── Scan çizgisi animasyonu ───────────────────────────────
                let lineY = panelGeo.size.height * ((scanOffset + 1) / 2.0)
                Rectangle()
                    .fill(
                        LinearGradient(
                            colors: [.clear, emotion.primary.opacity(0.65), .clear],
                            startPoint: .leading, endPoint: .trailing
                        )
                    )
                    .frame(width: panelGeo.size.width, height: 2)
                    .position(x: panelGeo.size.width / 2, y: lineY)
                    .allowsHitTesting(false)

                // ── Yüz konumu göstergesi (ARKit projectPoint ile doğru koordinat) ─
                if let facePos = vision.faceScreenPosition {
                    let cx = facePos.x * panelGeo.size.width
                    let cy = facePos.y * panelGeo.size.height
                    // Kutu boyutu: panel yüksekliğinin ~%38'i
                    let boxH: CGFloat = panelGeo.size.height * 0.38
                    let boxW: CGFloat = boxH * 0.78  // yüz ortalama en/boy oranı
                    let bx = cx - boxW / 2
                    let by = cy - boxH / 2

                    ZStack {
                        FaceCornerBracket(x: bx, y: by, width: boxW, height: boxH,
                                          color: emotion.primary)
                        Circle()
                            .fill(emotion.primary)
                            .frame(width: 8, height: 8)
                            .shadow(color: emotion.primary.opacity(0.9), radius: 10)
                            .position(x: cx, y: cy)
                    }
                    .allowsHitTesting(false)
                }

                // ── Vücut iskeleti göstergesi (yüz yoksa) ────────────────
                if vision.isBodyDetected && !vision.isFaceDetected {
                    let cx = ((vision.bodyOffset.x / 2.0) + 0.5) * panelGeo.size.width
                    VStack(spacing: 5) {
                        Image(systemName: "figure.stand")
                            .font(.system(size: 30, weight: .bold))
                            .foregroundColor(emotion.secondary)
                            .shadow(color: emotion.secondary.opacity(0.9), radius: 12)
                        Text("BODY")
                            .font(.system(size: 9, weight: .black, design: .monospaced))
                            .foregroundColor(emotion.secondary.opacity(0.85))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .position(x: cx, y: panelGeo.size.height * 0.5)
                    .allowsHitTesting(false)
                }

                // ── UI overlay (durum + motor) ────────────────────────────
                VStack(spacing: 0) {

                    // Üst durum bandı
                    HStack(spacing: 6) {
                        HStack(spacing: 5) {
                            let detected = vision.isFaceDetected || vision.isBodyDetected
                            Circle()
                                .fill(
                                    vision.isFaceDetected  ? emotion.primary  :
                                    vision.isBodyDetected  ? emotion.secondary :
                                    Color.gray.opacity(0.4)
                                )
                                .frame(width: 7, height: 7)
                                .shadow(color: detected ? emotion.primary.opacity(0.9) : .clear, radius: 5)
                                .scaleEffect(statusPulse && detected ? 1.35 : 1.0)
                                .animation(.easeInOut(duration: 0.6).repeatForever(autoreverses: true), value: statusPulse)
                            Text(
                                vision.isFaceDetected ? "YÜZ ALGILANDI" :
                                vision.isBodyDetected ? "VÜCUT ALGILANDI" :
                                "TARANIYOR..."
                            )
                            .font(.system(size: 10, weight: .black, design: .monospaced))
                            .foregroundColor(.white.opacity(0.9))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            Capsule()
                                .fill(Color.black.opacity(0.62))
                                .overlay(Capsule().stroke(emotion.primary.opacity(0.25), lineWidth: 1))
                        )
                        .fixedSize(horizontal: true, vertical: false)

                        Spacer(minLength: 4)

                        Text("◉ LIVE")
                            .font(.system(size: 9, weight: .black, design: .monospaced))
                            .foregroundColor(emotion.primary)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(
                                RoundedRectangle(cornerRadius: 4)
                                    .fill(emotion.primary.opacity(0.12))
                                    .overlay(RoundedRectangle(cornerRadius: 4)
                                        .stroke(emotion.primary.opacity(0.4), lineWidth: 1))
                            )
                    }
                    .padding(.horizontal, 12)
                    .padding(.top, 14)

                    Spacer()

                    // Alt motor komut göstergesi
                    HStack(spacing: 20) {
                        Image(systemName: "arrow.left")
                            .font(.system(size: 17, weight: .black))
                            .foregroundColor(vm.currentTrackingCommand == .right
                                             ? emotion.primary : .white.opacity(0.15))
                            .shadow(color: vm.currentTrackingCommand == .right
                                    ? emotion.primary : .clear, radius: 12)
                            .scaleEffect(vm.currentTrackingCommand == .right ? 1.35 : 1.0)
                            .animation(.spring(response: 0.2, dampingFraction: 0.55), value: vm.currentTrackingCommand)

                        VStack(spacing: 3) {
                            Image(systemName: vm.currentTrackingCommand == .stop
                                  ? "dot.radiowaves.left.and.right"
                                  : "arrow.triangle.2.circlepath")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundColor(emotion.primary.opacity(
                                    vm.currentTrackingCommand == .stop ? 0.5 : 1.0
                                ))
                            Text(vm.currentTrackingCommand == .stop ? "MERKEZİ" : "TAKİP")
                                .font(.system(size: 8, weight: .black, design: .monospaced))
                                .foregroundColor(.white.opacity(0.45))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                        .fixedSize(horizontal: true, vertical: false)
                        .animation(.easeInOut(duration: 0.15), value: vm.currentTrackingCommand)

                        Image(systemName: "arrow.right")
                            .font(.system(size: 17, weight: .black))
                            .foregroundColor(vm.currentTrackingCommand == .left
                                             ? emotion.primary : .white.opacity(0.15))
                            .shadow(color: vm.currentTrackingCommand == .left
                                    ? emotion.primary : .clear, radius: 12)
                            .scaleEffect(vm.currentTrackingCommand == .left ? 1.35 : 1.0)
                            .animation(.spring(response: 0.2, dampingFraction: 0.55), value: vm.currentTrackingCommand)
                    }
                    .padding(.vertical, 10)
                    .padding(.horizontal, 20)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(Color.black.opacity(0.68))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .stroke(emotion.primary.opacity(0.22), lineWidth: 1)
                            )
                    )
                    .shadow(color: emotion.primary.opacity(0.18), radius: 14)
                    .padding(.bottom, 14)
                }
                .frame(width: panelGeo.size.width, height: panelGeo.size.height)

                // Sol kenar neon çizgisi (yüz paneli ile birleşim noktası)
                HStack {
                    Rectangle()
                        .fill(
                            LinearGradient(
                                colors: [emotion.primary.opacity(0.95), emotion.secondary.opacity(0.3)],
                                startPoint: .top, endPoint: .bottom
                            )
                        )
                        .frame(width: 2)
                    Spacer()
                }
                .allowsHitTesting(false)
            }
            .frame(width: panelGeo.size.width, height: panelGeo.size.height)
            .clipped()
        }
        .onAppear {
            withAnimation(.linear(duration: 2.4).repeatForever(autoreverses: true)) {
                scanOffset = 1
            }
            statusPulse = true
        }
    }
}

// MARK: - FaceCornerBracket

/// Vision yüz bounding box'ını köşe braket çizgisiyle gösterir.
private struct FaceCornerBracket: View {
    let x: CGFloat
    let y: CGFloat
    let width: CGFloat
    let height: CGFloat
    let color: Color

    private let arm: CGFloat = 18
    private let lw:  CGFloat = 2.5

    var body: some View {
        ZStack {
            cornerPath(fromX: x,         fromY: y,          dx: 1,  dy: 1)   // sol-üst
            cornerPath(fromX: x + width, fromY: y,          dx: -1, dy: 1)   // sağ-üst
            cornerPath(fromX: x,         fromY: y + height, dx: 1,  dy: -1)  // sol-alt
            cornerPath(fromX: x + width, fromY: y + height, dx: -1, dy: -1)  // sağ-alt
            // Yarı-şeffaf dolgu
            Rectangle()
                .fill(color.opacity(0.05))
                .frame(width: width, height: height)
                .position(x: x + width / 2, y: y + height / 2)
        }
        .shadow(color: color.opacity(0.55), radius: 8)
    }

    @ViewBuilder
    private func cornerPath(fromX cx: CGFloat, fromY cy: CGFloat,
                             dx: CGFloat, dy: CGFloat) -> some View {
        Path { p in
            p.move(to:    CGPoint(x: cx,        y: cy + arm * dy))
            p.addLine(to: CGPoint(x: cx,        y: cy))
            p.addLine(to: CGPoint(x: cx + arm * dx, y: cy))
        }
        .stroke(color, style: StrokeStyle(lineWidth: lw, lineCap: .round, lineJoin: .round))
    }
}

// MARK: - Preview

#Preview {
    GismoFaceView(robot: Robot(name: "Gismo", ipAddress: "192.168.4.1", isOnline: true))
}

// MARK: - Integrations View

struct IntegrationsView: View {
    @StateObject private var authService = GoogleAuthService.shared
    @Environment(\.dismiss) private var dismiss
    @State private var showGoogleInfo = false
    
    @AppStorage("isSmsActive") private var isSmsActive: Bool = false
    @State private var showSMSInfo = false
    @State private var showSMSLogin = false

    @AppStorage(AIKeyStore.storageKey) private var customGeminiApiKey: String = ""
    @AppStorage(AIKeyStore.consentStorageKey) private var aiConsentAccepted: Bool = false
    @State private var showGeminiKeyPrompt = false
    
    var body: some View {
        NavigationView {
            ZStack {
                GismoBackground()
                
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 22) {
                        
                        // Başlık Bilgisi
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 8) {
                                Image(systemName: "sparkles")
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundColor(.gCyan)
                                Text("BULUT & YAPAY ZEKA MERKEZİ")
                                    .font(.system(size: 10, weight: .black, design: .monospaced))
                                    .foregroundColor(.gCyan)
                                    .tracking(1.4)
                            }

                            Text("Dijital Asistan")
                                .font(.system(size: 28, weight: .black, design: .rounded))
                                .foregroundColor(.white)
                            
                            Text("Robotunu yetkilendirerek telefonunun kamerası, rehberi, takvimi, alarmları, aktivite ve konum verileriyle; ayrıca e-posta, Google Drive ve Google Fotoğraflar'ınla senin adına çalışmasını sağlayabilirsin.")
                                .font(.system(size: 14, weight: .medium, design: .rounded))
                                .foregroundColor(.gSubtext)
                                .lineSpacing(4)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 22)
                        .padding(.top, 12)
                        
                        // Telefon (Varsayılan) Card — iPhone yetenekleri
                        PhoneIntegrationsCard()
                            .padding(.horizontal, 20)

                        // Google Servisleri Card
                        VStack(alignment: .leading, spacing: 18) {
                            HStack(spacing: 15) {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .fill(Color.white)
                                        .frame(width: 54, height: 54)
                                        .shadow(color: .black.opacity(0.25), radius: 8, x: 0, y: 4)
                                    
                                    Image("GoogleIcon")
                                        .resizable()
                                        .scaledToFit()
                                        .frame(width: 30, height: 30)
                                }
                                
                                VStack(alignment: .leading, spacing: 5) {
                                    Text("Google Workspace & Photos")
                                        .font(.system(size: 18, weight: .black, design: .rounded))
                                        .foregroundColor(.white)
                                    
                                    if authService.isConnected, let email = authService.currentUser?.profile?.email {
                                        HStack(spacing: 6) {
                                            Circle()
                                                .fill(Color.gSuccess)
                                                .frame(width: 7, height: 7)
                                                .shadow(color: Color.gSuccess, radius: 4)
                                            Text(email)
                                                .font(.system(size: 13, weight: .bold, design: .rounded))
                                                .foregroundColor(.gSuccess)
                                                .lineLimit(1)
                                        }
                                    } else {
                                        Text("Hesap bağlı değil")
                                            .font(.system(size: 13, weight: .medium, design: .rounded))
                                            .foregroundColor(.gSubtext)
                                        if let err = authService.lastAuthError {
                                            Text(err)
                                                .font(.system(size: 11, weight: .medium))
                                                .foregroundColor(.gDanger)
                                                .lineLimit(2)
                                        }
                                    }
                                }
                                Spacer(minLength: 0)
                            }

                            // Capability badges
                            HStack(spacing: 8) {
                                serviceCapabilityBadge(icon: "externaldrive.fill", label: "Drive")
                                serviceCapabilityBadge(icon: "photo.on.rectangle.angled", label: "Photos")
                                serviceCapabilityBadge(icon: "envelope.fill", label: "Gmail")
                            }
                            
                            HStack(spacing: 10) {
                                Button {
                                    showGoogleInfo = true
                                } label: {
                                    HStack(spacing: 6) {
                                        Image(systemName: "info.circle")
                                            .font(.system(size: 13, weight: .bold))
                                        Text("Komutlar & Detaylar")
                                            .font(.system(size: 13, weight: .bold, design: .rounded))
                                    }
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 10)
                                    .background(
                                        Capsule()
                                            .fill(Color.white.opacity(0.06))
                                            .overlay(Capsule().stroke(Color.white.opacity(0.10), lineWidth: 1))
                                    )
                                    .foregroundColor(.white.opacity(0.85))
                                }
                                .buttonStyle(ScaleButtonStyle())

                                Spacer()
                                
                                if authService.isConnected {
                                    Button {
                                        withAnimation { authService.signOut() }
                                    } label: {
                                        Text("Bağlantıyı Kes")
                                            .font(.system(size: 13, weight: .bold, design: .rounded))
                                            .padding(.horizontal, 16)
                                            .padding(.vertical, 10)
                                            .background(Capsule().fill(Color.gDanger.opacity(0.16)))
                                            .overlay(Capsule().stroke(Color.gDanger.opacity(0.35), lineWidth: 1))
                                            .foregroundColor(.gDanger)
                                    }
                                    .buttonStyle(ScaleButtonStyle())
                                } else {
                                    Button {
                                        signIn()
                                    } label: {
                                        HStack(spacing: 6) {
                                            Image(systemName: "link.badge.plus")
                                                .font(.system(size: 13, weight: .bold))
                                            Text("Hesabı Bağla")
                                                .font(.system(size: 13, weight: .bold, design: .rounded))
                                        }
                                        .padding(.horizontal, 18)
                                        .padding(.vertical, 10)
                                        .background(Capsule().fill(LinearGradient.accent))
                                        .foregroundColor(.white)
                                        .shadow(color: Color.gAccent.opacity(0.35), radius: 8, x: 0, y: 4)
                                    }
                                    .buttonStyle(ScaleButtonStyle())
                                }
                            }
                        }
                        .glassCard(padding: 18, cornerRadius: 24)
                        .overlay(
                            RoundedRectangle(cornerRadius: 24, style: .continuous)
                                .stroke(authService.isConnected ? Color.gSuccess.opacity(0.45) : Color.clear, lineWidth: 1.2)
                        )
                        .padding(.horizontal, 20)
                        
                        // SMS Card
                        VStack(alignment: .leading, spacing: 18) {
                            HStack(spacing: 15) {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .fill(Color.white)
                                        .frame(width: 54, height: 54)
                                        .shadow(color: .black.opacity(0.25), radius: 8, x: 0, y: 4)
                                    
                                    Image("NetgsmIcon")
                                        .resizable()
                                        .scaledToFill()
                                        .frame(width: 36, height: 36)
                                        .clipShape(Circle())
                                }
                                
                                VStack(alignment: .leading, spacing: 5) {
                                    Text("SMS & Rehber Servisi")
                                        .font(.system(size: 18, weight: .black, design: .rounded))
                                        .foregroundColor(.white)
                                    
                                    if isSmsActive {
                                        HStack(spacing: 6) {
                                            Circle()
                                                .fill(Color.gSuccess)
                                                .frame(width: 7, height: 7)
                                                .shadow(color: Color.gSuccess, radius: 4)
                                            Text("Netgsm Altyapısı Aktif")
                                                .font(.system(size: 13, weight: .bold, design: .rounded))
                                                .foregroundColor(.gSuccess)
                                                .lineLimit(1)
                                        }
                                    } else {
                                        Text("Netgsm ile sesli SMS gönderimi")
                                            .font(.system(size: 13, weight: .medium, design: .rounded))
                                            .foregroundColor(.gSubtext)
                                    }
                                }
                                Spacer(minLength: 0)
                            }
                            
                            HStack(spacing: 10) {
                                Button {
                                    showSMSInfo = true
                                } label: {
                                    HStack(spacing: 6) {
                                        Image(systemName: "info.circle")
                                            .font(.system(size: 13, weight: .bold))
                                        Text("Detaylar")
                                            .font(.system(size: 13, weight: .bold, design: .rounded))
                                    }
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 10)
                                    .background(
                                        Capsule()
                                            .fill(Color.white.opacity(0.06))
                                            .overlay(Capsule().stroke(Color.white.opacity(0.10), lineWidth: 1))
                                    )
                                    .foregroundColor(.white.opacity(0.85))
                                }
                                .buttonStyle(ScaleButtonStyle())

                                Spacer()
                                
                                if isSmsActive {
                                    Button {
                                        withAnimation { isSmsActive = false }
                                    } label: {
                                        Text("Devre Dışı Bırak")
                                            .font(.system(size: 13, weight: .bold, design: .rounded))
                                            .padding(.horizontal, 16)
                                            .padding(.vertical, 10)
                                            .background(Capsule().fill(Color.white.opacity(0.10)))
                                            .foregroundColor(.white)
                                    }
                                    .buttonStyle(ScaleButtonStyle())
                                } else {
                                    Button {
                                        showSMSLogin = true
                                    } label: {
                                        Text("Yapılandır & Aç")
                                            .font(.system(size: 13, weight: .bold, design: .rounded))
                                            .padding(.horizontal, 18)
                                            .padding(.vertical, 10)
                                            .background(Capsule().fill(Color.gWarning))
                                            .foregroundColor(.black)
                                            .shadow(color: Color.gWarning.opacity(0.3), radius: 8, x: 0, y: 4)
                                    }
                                    .buttonStyle(ScaleButtonStyle())
                                }
                            }
                        }
                        .glassCard(padding: 18, cornerRadius: 24)
                        .overlay(
                            RoundedRectangle(cornerRadius: 24, style: .continuous)
                                .stroke(isSmsActive ? Color.gSuccess.opacity(0.45) : Color.clear, lineWidth: 1.2)
                        )
                        .padding(.horizontal, 20)

                        // Erişim Anahtarı Card
                        Button {
                            showGeminiKeyPrompt = true
                        } label: {
                            HStack(spacing: 14) {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .fill(Color.gAccent.opacity(0.18))
                                        .frame(width: 46, height: 46)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                                .stroke(Color.gAccent.opacity(0.4), lineWidth: 1)
                                        )
                                    Image(systemName: "key.fill")
                                        .font(.system(size: 18, weight: .bold))
                                        .foregroundColor(.gAccent2)
                                }

                                VStack(alignment: .leading, spacing: 3) {
                                    Text((customGeminiApiKey.isEmpty || !aiConsentAccepted) ? "Erişim Anahtarı" : "Erişim Anahtarı Aktif")
                                        .font(.system(size: 15, weight: .bold, design: .rounded))
                                        .foregroundColor(.white)
                                    Text((customGeminiApiKey.isEmpty || !aiConsentAccepted) ? "Sesli konuşma için Erişim Anahtarı tanımlayın" : "Aktif • •••• \(String(customGeminiApiKey.suffix(4)))")
                                        .font(.system(size: 12, weight: .medium))
                                        .foregroundColor(.gSubtext)
                                }

                                Spacer()

                                Image(systemName: "chevron.right")
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundColor(.gAccent2)
                            }
                            .glassCard(padding: 16, cornerRadius: 20)
                        }
                        .buttonStyle(ScaleButtonStyle())
                        .padding(.horizontal, 20)
                        .padding(.bottom, 30)
                    }
                }
            }
            .navigationTitle("Entegrasyonlar")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $showGeminiKeyPrompt) {
                AIKeySheet()
            }
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button { dismiss() } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(.white.opacity(0.6))
                            .font(.system(size: 24))
                    }
                }
            }
            .sheet(isPresented: $showGoogleInfo) {
                GoogleInfoView()
            }
            .sheet(isPresented: $showSMSInfo) {
                SMSInfoView()
            }
            .sheet(isPresented: $showSMSLogin) {
                SMSLoginView()
            }
            .onOpenURL { url in
                GIDSignIn.sharedInstance.handle(url)
            }
        }
        .preferredColorScheme(.dark)
    }

    private func serviceCapabilityBadge(icon: String, label: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.system(size: 10, weight: .bold))
                .foregroundColor(.gAccent2)
            Text(label)
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .foregroundColor(.white.opacity(0.85))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(
            Capsule()
                .fill(Color.black.opacity(0.28))
                .overlay(Capsule().stroke(Color.white.opacity(0.08), lineWidth: 1))
        )
    }
    
    private func signIn() {
        guard let windowScene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive })
            ?? UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first,
              let rootVC = windowScene.windows.first(where: { $0.isKeyWindow })?.rootViewController
            ?? windowScene.windows.first?.rootViewController else { return }
        
        authService.signIn(presenting: rootVC)
    }
}

// MARK: - Google Info View

struct GoogleInfoView: View {
    @Environment(\.dismiss) private var dismiss
    
    var body: some View {
        NavigationView {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 0) {
                    
                    // Hero Banner & Header
                    ZStack(alignment: .bottomLeading) {
                        Image("GoogleBanner")
                            .resizable()
                            .scaledToFill()
                            .frame(height: 220)
                            .clipped()
                            .overlay(
                                LinearGradient(
                                    colors: [Color.black.opacity(0.1), Color(red: 0.1, green: 0.1, blue: 0.12)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                        
                        HStack(spacing: 16) {
                            Circle()
                                .fill(Color.white)
                                .frame(width: 56, height: 56)
                                .shadow(color: .black.opacity(0.3), radius: 8, x: 0, y: 4)
                                .overlay(
                                    Image("GoogleIcon")
                                        .resizable()
                                        .scaledToFit()
                                        .frame(width: 32, height: 32)
                                )
                            
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Entegrasyon")
                                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                                    .foregroundColor(.white.opacity(0.6))
                                Text("Google Servisleri")
                                    .font(.system(size: 26, weight: .black, design: .rounded))
                                    .foregroundColor(.white)
                            }
                        }
                        .padding(.horizontal, 24)
                        .padding(.bottom, 24)
                    }
                    
                    // Content
                    VStack(alignment: .leading, spacing: 24) {
                        Text("Bu entegrasyon sayesinde robotun artık sadece bir robot değil, aynı zamanda kişisel dijital asistanın haline geliyor. Google hesabını bağladığında robotun aşağıdaki işlemleri senin adına güvenle yapabilir:")
                        .font(.system(size: 15))
                        .foregroundColor(.white.opacity(0.8))
                        .padding(.bottom, 10)
                    
                    VStack(alignment: .leading, spacing: 16) {
                        InfoRow(icon: "envelope.fill", color: .blue, title: "Gmail E-Posta Yönetimi", desc: "Gelen kutusundaki maillerin tam içeriğini okuyup özetleyebilir, kişi/konu bazlı mail arayabilir ve dosya ekli e-postalar gönderebilir.")
                        InfoRow(icon: "photo.on.rectangle.angled", color: .purple, title: "Google Fotoğraflar (Photos)", desc: "Çektiği fotoğrafları doğrudan Google Fotoğraflar albümüne yükleyebilir, fotoğrafları arayabilir ve buluttan telefon galerisine indirebilir.")
                        InfoRow(icon: "externaldrive.fill", color: .green, title: "Google Drive Dosya Yükleme & Oluşturma", desc: "Fotoğrafları, toplantı notlarını ve özet metinleri yeni dosya olarak doğrudan Google Drive'ına kaydedebilir.")
                        InfoRow(icon: "doc.text.magnifyingglass", color: .orange, title: "Drive Arama, Açma, Özetleme & İndirme", desc: "Google Docs, E-Tablo, Sunu, PDF ve metin dosyalarını isminden bulup içeriğini okuyabilir, özetleyebilir ve e-posta ile gönderebilir.")
                    }
                    
                    Divider().background(Color.white.opacity(0.2)).padding(.vertical, 8)
                    
                    HStack(spacing: 8) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(.blue)
                        Text("Örnek Senaryolar")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundColor(.white)
                    }
                    
                    VStack(alignment: .leading, spacing: 12) {
                        ScenarioBubble(text: "\"Fotoğrafımı çek ve Drive'ıma yükle.\"")
                        ScenarioBubble(text: "\"Bugün kimden mail gelmiş, bana kısaca özetler misin?\"")
                        ScenarioBubble(text: "\"Beni çekip patrona 'Toplantıya hazırım' diye mail at.\"")
                        ScenarioBubble(text: "\"Drive'ımdaki '2026 Hesaplar' adlı dosyayı bulup bana anlatır mısın?\"")
                    }
                }
                .padding(20)
                } // End of VStack(spacing: 0)
            } // End of ScrollView
            .background(Color(red: 0.1, green: 0.1, blue: 0.12).ignoresSafeArea())
            .navigationTitle("Özellikler & Komutlar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Kapat") { dismiss() }
                        .foregroundColor(.blue)
                        .font(.system(size: 16, weight: .bold))
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

struct InfoRow: View {
    let icon: String
    let color: Color
    let title: String
    let desc: String
    
    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            Image(systemName: icon)
                .font(.system(size: 24))
                .foregroundColor(color)
                .frame(width: 32)
            
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                    .foregroundColor(.white)
                Text(desc)
                    .font(.system(size: 14))
                    .foregroundColor(.white.opacity(0.6))
                    .fixedSize(horizontal: false, vertical: true)
                    .lineSpacing(2)
            }
        }
    }
}

struct ScenarioBubble: View {
    let text: String
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "quote.opening")
                .font(.system(size: 14, weight: .black))
                .foregroundColor(.blue.opacity(0.6))
                .padding(.top, 2)
            
            Text(text)
                .font(.system(size: 14, weight: .medium, design: .rounded))
                .foregroundColor(.white.opacity(0.9))
                .lineSpacing(3)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(Color.white.opacity(0.04))
                .overlay(
                    RoundedRectangle(cornerRadius: 16)
                        .stroke(Color.white.opacity(0.08), lineWidth: 1)
                )
        )
    }
}

// MARK: - SMS Info View

struct SMSInfoView: View {
    @Environment(\.dismiss) private var dismiss
    
    var body: some View {
        NavigationView {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 0) {
                    
                    // Hero Banner & Header
                    ZStack(alignment: .bottomLeading) {
                        Image("NetgsmBanner")
                            .resizable()
                            .scaledToFill()
                            .frame(height: 220)
                            .clipped()
                            .overlay(
                                LinearGradient(
                                    colors: [Color.black.opacity(0.1), Color(red: 0.1, green: 0.1, blue: 0.12)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                        
                        HStack(spacing: 16) {
                            Circle()
                                .fill(Color.white)
                                .frame(width: 56, height: 56)
                                .shadow(color: .black.opacity(0.3), radius: 8, x: 0, y: 4)
                                .overlay(
                                    Image("NetgsmIcon")
                                        .resizable()
                                        .scaledToFill()
                                        .frame(width: 36, height: 36)
                                        .clipShape(Circle())
                                )
                            
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Entegrasyon")
                                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                                    .foregroundColor(.white.opacity(0.6))
                                Text("SMS Gönderimi")
                                    .font(.system(size: 26, weight: .black, design: .rounded))
                                    .foregroundColor(.white)
                            }
                        }
                        .padding(.horizontal, 24)
                        .padding(.bottom, 24)
                    }
                    
                    // Content
                    VStack(alignment: .leading, spacing: 24) {
                        Text("Robotun, Netgsm API altyapısını kullanarak arka planda hızlı ve güvenli SMS gönderimi yapabilir. Bu entegrasyon sayesinde doğrudan telefonundan veya ekrandan onay vermene gerek kalmadan senin yerine mesaj atar.")
                            .font(.system(size: 15))
                            .foregroundColor(.white.opacity(0.8))
                            .lineSpacing(4)
                            .padding(.bottom, 10)
                        
                        VStack(alignment: .leading, spacing: 16) {
                            InfoRow(icon: "paperplane.fill", color: .orange, title: "Hızlı İletişim", desc: "Sevdiklerine gecikeceğini veya acil durumları saniyeler içinde haber verebilir.")
                            InfoRow(icon: "briefcase.fill", color: .blue, title: "İş Bilgilendirmesi", desc: "Toplantı saatlerini, güncellemeleri veya müşteri mesajlarını anında atabilir.")
                        }
                        
                        Divider().background(Color.white.opacity(0.2)).padding(.vertical, 8)
                        
                        HStack(spacing: 8) {
                            Image(systemName: "sparkles")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundColor(.orange)
                            Text("Örnek Senaryolar")
                                .font(.system(size: 18, weight: .bold))
                                .foregroundColor(.white)
                        }
                        
                        VStack(alignment: .leading, spacing: 12) {
                            ScenarioBubble(text: "\"Anneme '10 dakika gecikeceğim' diye SMS at.\"")
                            ScenarioBubble(text: "\"Hakan'a mesaj at: Toplantı saat 14:00'e alındı.\"")
                            ScenarioBubble(text: "\"Eşime SMS at: Eve gelirken ekmek alacağım.\"")
                        }
                    }
                    .padding(20)
                } // End of VStack(spacing: 0)
            } // End of ScrollView
            .background(Color(red: 0.1, green: 0.1, blue: 0.12).ignoresSafeArea())
            .navigationTitle("Özellikler & Komutlar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Kapat") { dismiss() }
                        .foregroundColor(.orange)
                        .font(.system(size: 16, weight: .bold))
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

// MARK: - SMS Login View

struct SMSLoginView: View {
    @Environment(\.dismiss) private var dismiss
    
    @AppStorage("netgsmUsername") private var storedUsername = ""
    @AppStorage("netgsmPassword") private var storedPassword = ""
    @AppStorage("netgsmHeader") private var storedHeader = ""
    @AppStorage("isSmsActive") private var isSmsActive = false
    
    @State private var username = ""
    @State private var password = ""
    @State private var msgHeader = ""
    
    @State private var availableHeaders: [String] = []
    @State private var isFetchingHeaders = false
    @State private var hasFetchedHeaders = false
    @State private var errorMessage: String? = nil
    
    var body: some View {
        NavigationView {
            ZStack {
                Color(red: 0.08, green: 0.08, blue: 0.1).ignoresSafeArea()
                
                VStack(spacing: 24) {
                    VStack(spacing: 12) {
                        Image(systemName: "lock.shield.fill")
                            .font(.system(size: 56))
                            .foregroundColor(.orange)
                            .shadow(color: .orange.opacity(0.5), radius: 10, x: 0, y: 5)
                        
                        Text("Netgsm Bağlantısı")
                            .font(.system(size: 22, weight: .bold, design: .rounded))
                            .foregroundColor(.white)
                        
                        Text("Lütfen Netgsm API kullanıcı adı ve şifrenizi girerek onaylı mesaj başlıklarınızı (Sender ID) listeleyin.")
                            .font(.system(size: 13, weight: .medium, design: .rounded))
                            .foregroundColor(.white.opacity(0.6))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 20)
                    }
                    .padding(.top, 20)
                    
                    VStack(spacing: 16) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("API Kullanıcı Adı (Abone No)")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundColor(.white.opacity(0.7))
                            TextField("Örn: 850304XXXX", text: $username)
                                .padding()
                                .background(Color.white.opacity(0.05))
                                .cornerRadius(12)
                                .foregroundColor(.white)
                                .keyboardType(.numberPad)
                                .onChange(of: username) { _ in resetHeaders() }
                        }
                        
                        VStack(alignment: .leading, spacing: 8) {
                            Text("API Şifresi")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundColor(.white.opacity(0.7))
                            SecureField("Şifrenizi girin", text: $password)
                                .padding()
                                .background(Color.white.opacity(0.05))
                                .cornerRadius(12)
                                .foregroundColor(.white)
                                .onChange(of: password) { _ in resetHeaders() }
                        }
                        
                        if let error = errorMessage {
                            Text(error)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundColor(.red)
                        }
                        
                        if !hasFetchedHeaders {
                            Button {
                                Task {
                                    await fetchHeaders()
                                }
                            } label: {
                                HStack {
                                    if isFetchingHeaders {
                                        ProgressView().tint(.white)
                                    }
                                    Text("Başlıkları Getir")
                                        .font(.system(size: 15, weight: .bold, design: .rounded))
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                                .background(username.isEmpty || password.isEmpty ? Color.white.opacity(0.1) : Color.blue)
                                .foregroundColor(username.isEmpty || password.isEmpty ? Color.white.opacity(0.3) : .white)
                                .cornerRadius(12)
                            }
                            .disabled(username.isEmpty || password.isEmpty || isFetchingHeaders)
                        }
                        
                        if hasFetchedHeaders && !availableHeaders.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("Gönderici Başlığı Seçimi")
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundColor(.orange)
                                
                                Picker("Gönderici Başlığı", selection: $msgHeader) {
                                    ForEach(availableHeaders, id: \.self) { header in
                                        Text(header).tag(header)
                                    }
                                }
                                .pickerStyle(.menu)
                                .padding()
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color.orange.opacity(0.1))
                                .cornerRadius(12)
                                .tint(.orange)
                            }
                        }
                    }
                    .padding(.horizontal, 24)
                    
                    Spacer()
                    
                    Button {
                        storedUsername = username
                        storedPassword = password
                        storedHeader = msgHeader
                        isSmsActive = true
                        dismiss()
                    } label: {
                        Text("Kaydet ve Aktifleştir")
                            .font(.system(size: 16, weight: .bold, design: .rounded))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 16)
                            .background(!hasFetchedHeaders || msgHeader.isEmpty ? Color.white.opacity(0.1) : Color.orange)
                            .foregroundColor(!hasFetchedHeaders || msgHeader.isEmpty ? Color.white.opacity(0.3) : .white)
                            .cornerRadius(16)
                            .shadow(color: !hasFetchedHeaders || msgHeader.isEmpty ? .clear : .orange.opacity(0.4), radius: 8, x: 0, y: 4)
                    }
                    .disabled(!hasFetchedHeaders || msgHeader.isEmpty)
                    .padding(.horizontal, 24)
                    .padding(.bottom, 20)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("İptal") { dismiss() }
                        .foregroundColor(.white.opacity(0.6))
                }
            }
            .onAppear {
                self.username = storedUsername
                self.password = storedPassword
                self.msgHeader = storedHeader
                if !storedUsername.isEmpty && !storedPassword.isEmpty && !storedHeader.isEmpty {
                    self.hasFetchedHeaders = true
                    self.availableHeaders = [storedHeader]
                }
            }
        }
        .preferredColorScheme(.dark)
    }
    
    private func resetHeaders() {
        hasFetchedHeaders = false
        availableHeaders = []
        msgHeader = ""
        errorMessage = nil
    }
    
    private func fetchHeaders() async {
        isFetchingHeaders = true
        errorMessage = nil
        
        guard let url = URL(string: "https://api.netgsm.com.tr/sms/rest/v2/msgheader") else {
            isFetchingHeaders = false
            return
        }
        
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        
        let safeUser = username.trimmingCharacters(in: .whitespacesAndNewlines)
        let safePass = password.trimmingCharacters(in: .whitespacesAndNewlines)
        let loginString = "\(safeUser):\(safePass)"
        
        if let loginData = loginString.data(using: .utf8) {
            let base64LoginString = loginData.base64EncodedString()
            request.setValue("Basic \(base64LoginString)", forHTTPHeaderField: "Authorization")
        }
        
        do {
            let (data, _) = try await URLSession.shared.data(for: request)
            if let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] {
                if let code = json["code"] as? String, code == "00", let headers = json["msgheaders"] as? [String] {
                    await MainActor.run {
                        self.availableHeaders = headers
                        if let first = headers.first {
                            self.msgHeader = first
                        }
                        self.hasFetchedHeaders = true
                        self.isFetchingHeaders = false
                    }
                } else {
                    let desc = json["description"] as? String ?? "Bilinmeyen hata"
                    await MainActor.run {
                        self.errorMessage = "Hata: \(desc)"
                        self.isFetchingHeaders = false
                    }
                }
            } else {
                await MainActor.run {
                    self.errorMessage = "Sunucu yanıtı anlaşılamadı."
                    self.isFetchingHeaders = false
                }
            }
        } catch {
            await MainActor.run {
                self.errorMessage = "Bağlantı hatası: \(error.localizedDescription)"
                self.isFetchingHeaders = false
            }
        }
    }
}

// MARK: - Robot Gövdesi Kapandığında Yüz Kapanma Animasyonu & Bağlantı Bekleme Ekranı

struct RobotBodyPowerOffOverlay: View {
    let robotName: String
    let onClose: () -> Void

    @State private var beamScaleX: CGFloat = 1.0
    @State private var beamScaleY: CGFloat = 1.0
    @State private var beamOpacity: Double = 1.0
    @State private var showStandbyCard: Bool = false
    @State private var pulseGlow: Bool = false

    var body: some View {
        GeometryReader { geo in
            ZStack {
                // Derin siyah kapanma zemini
                Color(hex: "030308")
                    .ignoresSafeArea()

                // 1. AŞAMA: CRT / Robot Vizörü Kapanma Çizgisi Animasyonu
                ZStack {
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [Color(hex: "72DDF7").opacity(0.2), .white, Color(hex: "72DDF7").opacity(0.2)],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: geo.size.width * 0.78, height: 14)
                        .scaleEffect(x: beamScaleX, y: beamScaleY)
                        .shadow(color: Color(hex: "72DDF7"), radius: 22)

                    Circle()
                        .fill(Color.white)
                        .frame(width: 18, height: 18)
                        .scaleEffect(beamScaleX < 0.15 ? 1.2 : 0.01)
                        .shadow(color: Color(hex: "72DDF7"), radius: 18)
                }
                .opacity(beamOpacity)

                // 2. AŞAMA: Kapalı Göz Çizgileri + Bağlantı Bekleniyor Durumu
                if showStandbyCard {
                    VStack(spacing: 26) {
                        // Kapalı uyku/güç-kapalı göz çizgileri
                        HStack(spacing: min(geo.size.width * 0.12, 90)) {
                            Capsule()
                                .fill(Color.white.opacity(0.14))
                                .frame(width: min(geo.size.width * 0.22, 150), height: 6)
                            Capsule()
                                .fill(Color.white.opacity(0.14))
                                .frame(width: min(geo.size.width * 0.22, 150), height: 6)
                        }

                        VStack(spacing: 10) {
                            HStack(spacing: 8) {
                                Circle()
                                    .fill(Color(hex: "FF4560"))
                                    .frame(width: 9, height: 9)
                                    .scaleEffect(pulseGlow ? 1.25 : 0.85)
                                    .shadow(color: Color(hex: "FF4560"), radius: 8)

                                Text("\(robotName.uppercased()) GÖVDESİ KAPALI")
                                    .font(.system(size: 14, weight: .black, design: .monospaced))
                                    .tracking(1.4)
                                    .foregroundColor(.white.opacity(0.9))
                            }

                            Text("Robot gövdesi ile bağlantı kesildi.\nTekrar bağlantı sağlanana kadar yüz modu kapalı kalacaktır.")
                                .font(.system(size: 13, weight: .medium, design: .rounded))
                                .foregroundColor(.white.opacity(0.55))
                                .multilineTextAlignment(.center)

                            HStack(spacing: 8) {
                                ProgressView()
                                    .tint(Color(hex: "72DDF7"))
                                    .scaleEffect(0.8)
                                Text("Bağlantı bekleniyor...")
                                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                                    .foregroundColor(Color(hex: "72DDF7").opacity(0.85))
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(
                                Capsule()
                                    .fill(Color.white.opacity(0.05))
                                    .overlay(
                                        Capsule()
                                            .stroke(Color(hex: "72DDF7").opacity(0.25), lineWidth: 1)
                                    )
                            )
                            .padding(.top, 4)
                        }
                        .padding(.horizontal, 28)
                        .padding(.vertical, 20)
                        .background(
                            RoundedRectangle(cornerRadius: 24, style: .continuous)
                                .fill(Color.white.opacity(0.04))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                                        .stroke(Color.white.opacity(0.10), lineWidth: 1)
                                )
                        )
                    }
                    .transition(.opacity.combined(with: .scale(scale: 0.95)))
                }

                // Sol üst çıkış butonu (kullanıcı isterse ana ekrana dönebilsin)
                VStack {
                    HStack {
                        Button(action: onClose) {
                            Image(systemName: "xmark")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundColor(.white.opacity(0.85))
                                .frame(width: 40, height: 40)
                                .background(
                                    Circle()
                                        .fill(Color.white.opacity(0.08))
                                        .overlay(Circle().stroke(Color.white.opacity(0.16), lineWidth: 1))
                                )
                        }
                        .buttonStyle(ScaleButtonStyle())
                        Spacer()
                    }
                    .padding(.horizontal, 22)
                    .padding(.top, 16)
                    Spacer()
                }
            }
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 0.28)) {
                beamScaleY = 0.22
            }
            withAnimation(.easeIn(duration: 0.36).delay(0.22)) {
                beamScaleX = 0.01
            }
            withAnimation(.easeOut(duration: 0.25).delay(0.52)) {
                beamOpacity = 0.0
            }
            withAnimation(.spring(response: 0.45, dampingFraction: 0.82).delay(0.55)) {
                showStandbyCard = true
            }
            withAnimation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true)) {
                pulseGlow = true
            }
        }
    }
}

// MARK: - Manuel Metin Giriş Kutusu (1. Sesli Deneme Başarısız Olduğunda Açılır)

private struct ManualInputOverlayView: View {
    let prompt: ManualInputPrompt
    @Binding var text: String
    let accentColor: Color
    let onSubmit: (String?) -> Void
    let onCancel: () -> Void

    @FocusState private var isFieldFocused: Bool

    var body: some View {
        ZStack {
            Color.black.opacity(0.68)
                .ignoresSafeArea()
                .onTapGesture {
                    onCancel()
                }

            VStack(spacing: 12) {
                // Başlık Satırı
                HStack(spacing: 10) {
                    Image(systemName: prompt.kind.iconName)
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(accentColor)
                        .frame(width: 34, height: 34)
                        .background(
                            Circle()
                                .fill(accentColor.opacity(0.16))
                                .overlay(Circle().stroke(accentColor.opacity(0.45), lineWidth: 1))
                        )

                    VStack(alignment: .leading, spacing: 2) {
                        Text(prompt.title)
                            .font(.system(size: 13, weight: .black, design: .monospaced))
                            .tracking(0.8)
                            .foregroundColor(.white)

                        Text(prompt.subtitle)
                            .font(.system(size: 12, weight: .medium, design: .rounded))
                            .foregroundColor(.white.opacity(0.68))
                            .lineLimit(2)
                    }

                    Spacer()

                    Button(action: onCancel) {
                        Image(systemName: "xmark")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(.white.opacity(0.75))
                            .frame(width: 30, height: 30)
                            .background(Circle().fill(Color.white.opacity(0.10)))
                    }
                }

                // Varsa Drive benzer / son dosya önerileri (tek dokunuşla seçim)
                if !prompt.suggestions.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(prompt.suggestions, id: \.self) { suggestion in
                                Button {
                                    text = suggestion
                                    onSubmit(suggestion)
                                } label: {
                                    HStack(spacing: 5) {
                                        Image(systemName: "doc.text.fill")
                                            .font(.system(size: 11))
                                        Text(suggestion)
                                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                                            .lineLimit(1)
                                    }
                                    .foregroundColor(accentColor)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(
                                        Capsule()
                                            .fill(accentColor.opacity(0.15))
                                            .overlay(
                                                Capsule()
                                                    .stroke(accentColor.opacity(0.45), lineWidth: 1)
                                            )
                                    )
                                }
                            }
                        }
                    }
                }

                // Metin Giriş Alanı + Gönder Butonu
                HStack(spacing: 10) {
                    TextField(prompt.placeholder, text: $text)
                        .focused($isFieldFocused)
                        .keyboardType(prompt.kind == .email ? .emailAddress : .default)
                        .textInputAutocapitalization(prompt.kind == .email ? .never : .sentences)
                        .autocorrectionDisabled(true)
                        .submitLabel(.send)
                        .onSubmit {
                            onSubmit(nil)
                        }
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                        .foregroundColor(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 11)
                        .background(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(Color.white.opacity(0.08))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .stroke(accentColor.opacity(0.55), lineWidth: 1.2)
                                )
                        )

                    Button {
                        onSubmit(nil)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "paperplane.fill")
                                .font(.system(size: 13, weight: .bold))
                            Text("GÖNDER")
                                .font(.system(size: 12, weight: .black, design: .monospaced))
                        }
                        .foregroundColor(.black)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .background(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(accentColor)
                        )
                    }
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .opacity(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.45 : 1.0)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
            .frame(maxWidth: 520)
            .background(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(Color(hex: "0B0E1A").opacity(0.96))
                    .overlay(
                        RoundedRectangle(cornerRadius: 24, style: .continuous)
                            .stroke(
                                LinearGradient(
                                    colors: [accentColor.opacity(0.75), Color.white.opacity(0.15)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 1.4
                            )
                    )
                    .shadow(color: accentColor.opacity(0.28), radius: 22, x: 0, y: 8)
            )
            .padding(.horizontal, 24)
            .padding(.top, 8)
        }
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                isFieldFocused = true
            }
        }
    }
}
