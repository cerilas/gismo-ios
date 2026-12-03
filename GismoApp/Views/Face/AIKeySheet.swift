import SwiftUI
import AVFoundation

// MARK: - Yapay Zeka Anahtarı
// Yüz / yapay zeka modu, kullanıcı kendi Yapay Zeka Anahtarını (Google AI Studio - Gemini API anahtarı)
// girmeden AÇILMAZ. Anahtar UserDefaults'ta "customGeminiApiKey" altında tutulur.

enum AIKeyStore {
    static let storageKey = "customGeminiApiKey"
    static let consentStorageKey = "aiDataSharingConsentAccepted_v1"

    static var key: String {
        (UserDefaults.standard.string(forKey: storageKey) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static var hasConsent: Bool {
        UserDefaults.standard.bool(forKey: consentStorageKey)
    }

    static var hasKey: Bool { !key.isEmpty && hasConsent }

    /// Anahtarı doğrular. nil = geçerli, aksi halde hata mesajı.
    static func validate(_ candidate: String) async -> String? {
        let k = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
        guard k.count >= 30, !k.contains(" ") else {
            return "Erişim Anahtarı biçimi hatalı görünüyor. Lütfen anahtarın tamamını yapıştır."
        }
        guard let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models?pageSize=1&key=\(k)") else {
            return "Erişim Anahtarı geçersiz karakter içeriyor."
        }
        var req = URLRequest(url: url)
        req.timeoutInterval = 12
        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if (200...299).contains(code) { return nil }
            if code == 400 || code == 401 || code == 403 {
                return "Bu Erişim Anahtarı kabul edilmedi. Doğru anahtarı girdiğinden emin ol."
            }
            let body = String(data: data, encoding: .utf8) ?? ""
            return "Erişim Anahtarı doğrulanamadı (HTTP \(code)). \(body.prefix(120))"
        } catch {
            return "İnternet bağlantısı yok gibi görünüyor; anahtar doğrulanamadı."
        }
    }
}

// MARK: - Anahtar Giriş ve AI Veri Paylaşım Onay Ekranı

struct AIKeySheet: View {
    /// true: yüz modunu açmaya çalışırken gösterildi (başlık/metin buna göre)
    var isGate: Bool = false
    var onSaved: (() -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @AppStorage(AIKeyStore.storageKey) private var storedKey: String = ""
    @AppStorage(AIKeyStore.consentStorageKey) private var storedConsent: Bool = false
    @State private var input: String = ""
    @State private var consentChecked: Bool = false
    @State private var isChecking = false
    @State private var errorText: String?
    @State private var showQRScanner = false
    @FocusState private var focused: Bool

    private var effectiveKeyCandidate: String {
        let trimmedInput = input.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmedInput.isEmpty ? storedKey.trimmingCharacters(in: .whitespacesAndNewlines) : trimmedInput
    }

    private var canSubmit: Bool {
        !isChecking && !effectiveKeyCandidate.isEmpty && consentChecked
    }

    var body: some View {
        NavigationView {
            ZStack {
                GismoBackground()

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 22) {
                        // İkon + başlık
                        VStack(alignment: .leading, spacing: 12) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 18, style: .continuous)
                                    .fill(LinearGradient.accent)
                                    .frame(width: 62, height: 62)
                                    .shadow(color: Color.gAccent.opacity(0.4), radius: 12, x: 0, y: 6)
                                Image(systemName: "key.fill")
                                    .font(.system(size: 26, weight: .bold))
                                    .foregroundColor(.white)
                            }
                            Text("Erişim Anahtarı")
                                .font(.system(size: 25, weight: .black, design: .rounded))
                                .foregroundColor(.white)
                            Text("Robotunun sesli konuşabilmesi, görebilmesi ve asistan özelliklerini kullanabilmesi için Erişim Anahtarını girip veri paylaşım iznini onaylayabilirsin.")
                                .font(.system(size: 14, weight: .medium, design: .rounded))
                                .foregroundColor(.gSubtext)
                                .lineSpacing(4)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        // Üçüncü Taraf AI Veri Paylaşımı Bilgilendirmesi & Açık Rıza (Apple Guideline 5.1.1(i) & 5.1.2(i))
                        aiPrivacyDisclosureCard

                        // Giriş alanı
                        VStack(alignment: .leading, spacing: 10) {
                            Text("ERİŞİM ANAHTARI")
                                .font(.system(size: 10, weight: .black, design: .monospaced))
                                .tracking(1.4)
                                .foregroundColor(.gCyan)
                            HStack(spacing: 10) {
                                Image(systemName: "key.horizontal.fill")
                                    .foregroundColor(.gAccent2)
                                SecureField(storedKey.isEmpty ? "Erişim anahtarını girin..." : "Kayıtlı anahtar mevcut (değiştirmek için yazın)", text: $input)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                    .font(.system(size: 15, weight: .semibold, design: .monospaced))
                                    .foregroundColor(.white)
                                    .focused($focused)
                                    .submitLabel(.done)
                                    .onSubmit { save() }
                                if !input.isEmpty {
                                    Button { input = "" } label: {
                                        Image(systemName: "xmark.circle.fill").foregroundColor(.white.opacity(0.35))
                                    }
                                }
                                Button {
                                    if let s = UIPasteboard.general.string { input = s.trimmingCharacters(in: .whitespacesAndNewlines) }
                                } label: {
                                    Text("Yapıştır")
                                        .font(.system(size: 12, weight: .bold, design: .rounded))
                                        .padding(.horizontal, 10).padding(.vertical, 6)
                                        .background(Capsule().fill(Color.white.opacity(0.08)))
                                        .foregroundColor(.white)
                                }
                                Button {
                                    focused = false
                                    showQRScanner = true
                                } label: {
                                    HStack(spacing: 5) {
                                        Image(systemName: "qrcode.viewfinder")
                                            .font(.system(size: 13, weight: .bold))
                                        Text("Karekod")
                                            .font(.system(size: 12, weight: .bold, design: .rounded))
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(Capsule().fill(Color.gCyan.opacity(0.18)))
                                    .overlay(Capsule().stroke(Color.gCyan.opacity(0.45), lineWidth: 1))
                                    .foregroundColor(.gCyan)
                                }
                            }
                            .padding(14)
                            .background(
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .fill(Color.black.opacity(0.3))
                                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .stroke(errorText == nil ? Color.white.opacity(0.1) : Color.gDanger.opacity(0.6), lineWidth: 1))
                            )

                            // Büyük Karekod Tarama Butonu
                            Button {
                                focused = false
                                showQRScanner = true
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: "qrcode.viewfinder")
                                        .font(.system(size: 18, weight: .bold))
                                    Text("Karekod ile Tara ve Otomatik Kaydet")
                                        .font(.system(size: 14, weight: .bold, design: .rounded))
                                    Spacer()
                                    Image(systemName: "camera.fill")
                                        .font(.system(size: 13, weight: .semibold))
                                        .opacity(0.8)
                                }
                                .foregroundColor(.black)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 12)
                                .background(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .fill(LinearGradient.cyberCyan)
                                        .shadow(color: Color.gCyan.opacity(0.28), radius: 8, x: 0, y: 4)
                                )
                            }
                            .buttonStyle(ScaleButtonStyle())

                            if let errorText {
                                Label(errorText, systemImage: "exclamationmark.triangle.fill")
                                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                                    .foregroundColor(.gDanger)
                                    .fixedSize(horizontal: false, vertical: true)
                            } else if !storedKey.isEmpty {
                                Label("Kayıtlı anahtar: •••• \(String(storedKey.suffix(4)))", systemImage: "checkmark.seal.fill")
                                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                                    .foregroundColor(.gSuccess)
                            }
                        }
                        .glassCard(padding: 16, cornerRadius: 22)

                        // Kaydet & Onayla
                        Button { save() } label: {
                            HStack(spacing: 8) {
                                if isChecking {
                                    ProgressView().tint(.white)
                                } else {
                                    Image(systemName: isGate ? "sparkles" : "checkmark.circle.fill")
                                }
                                Text(isChecking ? "Doğrulanıyor..." : (isGate ? "Onayla, Kaydet ve Yüz Modunu Aç" : "Onayla ve Kaydet"))
                                    .font(.system(size: 16, weight: .bold, design: .rounded))
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 15)
                            .background(Capsule().fill(LinearGradient.accent))
                            .foregroundColor(.white)
                            .shadow(color: Color.gAccent.opacity(0.35), radius: 10, x: 0, y: 5)
                            .opacity(canSubmit ? 1 : 0.45)
                        }
                        .buttonStyle(ScaleButtonStyle())
                        .disabled(!canSubmit)

                        // Nasıl alınır
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Erişim Anahtarını nasıl alırım?")
                                .font(.system(size: 15, weight: .bold, design: .rounded))
                                .foregroundColor(.white)
                            step(1, "Anahtar oluşturma sayfasına hesabınla giriş yap.")
                            step(2, "\"Get API key\" → \"Create API key\" seçeneğine dokun.")
                            step(3, "Oluşan Erişim Anahtarını kopyala, buraya yapıştır ve kaydet.")
                            Button {
                                if let url = URL(string: "https://aistudio.google.com/app/apikey") { openURL(url) }
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "arrow.up.right.square")
                                    Text("Erişim Anahtarı Oluştur")
                                }
                                .font(.system(size: 13, weight: .bold, design: .rounded))
                                .padding(.horizontal, 14).padding(.vertical, 9)
                                .background(Capsule().fill(Color.white.opacity(0.06)))
                                .overlay(Capsule().stroke(Color.white.opacity(0.12), lineWidth: 1))
                                .foregroundColor(.gAccent2)
                            }
                            .buttonStyle(ScaleButtonStyle())
                            .padding(.top, 4)
                        }
                        .glassCard(padding: 16, cornerRadius: 22)

                        if (!storedKey.isEmpty || storedConsent) && !isGate {
                            Button(role: .destructive) {
                                storedKey = ""
                                storedConsent = false
                                consentChecked = false
                                input = ""
                            } label: {
                                Text("Kayıtlı Erişim Anahtarını Kaldır")
                                    .font(.system(size: 14, weight: .bold, design: .rounded))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12)
                                    .background(Capsule().fill(Color.gDanger.opacity(0.14)))
                                    .overlay(Capsule().stroke(Color.gDanger.opacity(0.35), lineWidth: 1))
                                    .foregroundColor(.gDanger)
                            }
                            .buttonStyle(ScaleButtonStyle())
                        }
                    }
                    .padding(22)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button { dismiss() } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(.white.opacity(0.6))
                            .font(.system(size: 24))
                    }
                }
            }
        }
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showQRScanner) {
            QRCodeScannerSheet { scannedValue in
                handleScannedQRCode(scannedValue)
            }
        }
        .onAppear {
            consentChecked = storedConsent
            if isGate && storedKey.isEmpty { focused = true }
        }
    }

    // MARK: - AI Veri Paylaşım Bilgilendirme Kartı (Guideline 5.1.1(i) & 5.1.2(i))

    private var aiPrivacyDisclosureCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "hand.raised.shield.fill")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(.gCyan)
                Text("ÜÇÜNCÜ TARAF YAPAY ZEKA VERİ PAYLAŞIMI")
                    .font(.system(size: 10, weight: .black, design: .monospaced))
                    .tracking(1.1)
                    .foregroundColor(.gCyan)
            }

            Text("Milo, sesli ve yazılı yanıtlar üretebilmek için verilerinizi üçüncü taraf bir yapay zeka sağlayıcısı olan **Google LLC (Google Gemini API)** servisine (`generativelanguage.googleapis.com`) iletir.")
                .font(.system(size: 13, weight: .medium, design: .rounded))
                .foregroundColor(.white.opacity(0.92))
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 8) {
                disclosureBullet(
                    icon: "waveform.and.mic",
                    title: "Gönderilen Veriler:",
                    detail: "Sesli/metin komutlarınız, yalnızca siz 'ne görüyorsun' diye sorduğunuzda anlık kamera görüntüsü ve izin verdiğinizde talep ettiğiniz asistan verileri (takvim, anımsatıcılar, rehber, konum, bağlıysa Gmail/Drive/Photos özetleri)."
                )
                disclosureBullet(
                    icon: "building.2.crop.circle",
                    title: "Alıcı Kurum:",
                    detail: "Verileriniz doğrudan sizin Erişim Anahtarınız üzerinden bulut yapay zeka sunucularına güvenli (HTTPS) bağlantı ile gönderilir."
                )
                disclosureBullet(
                    icon: "eye.trianglebadge.exclamationmark",
                    title: "Cihaz İçi Yüz Takibi (TrueDepth):",
                    detail: "ARKit / TrueDepth kamera ile yapılan göz teması ve gülümseme takibi tamamen cihaz içinde (on-device) işlenir; 3D yüz verisi asla sunucuya veya üçüncü taraflara gönderilmez."
                )
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.black.opacity(0.26))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.white.opacity(0.07), lineWidth: 1))
            )

            // Açık Rıza Onay Kutusu (Explicit User Consent Toggle)
            Button {
                withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) {
                    consentChecked.toggle()
                    if consentChecked && errorText != nil { errorText = nil }
                }
            } label: {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: consentChecked ? "checkmark.square.fill" : "square")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundColor(consentChecked ? .gSuccess : .white.opacity(0.5))
                        .padding(.top, 1)

                    Text("Yukarıda belirtilen kişisel verilerimin yapay zeka yanıtları üretilmesi amacıyla **Google LLC (Google Gemini API)** servisi ile paylaşılmasını okudum, anladım ve **açıkça onaylıyorum**.")
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundColor(.white)
                        .multilineTextAlignment(.leading)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(consentChecked ? Color.gSuccess.opacity(0.14) : Color.white.opacity(0.05))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .stroke(consentChecked ? Color.gSuccess.opacity(0.55) : Color.gWarning.opacity(0.45), lineWidth: 1.2)
                        )
                )
            }
            .buttonStyle(.plain)
        }
        .glassCard(padding: 16, cornerRadius: 22)
    }

    private func disclosureBullet(icon: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(.gAccent2)
                .frame(width: 18)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundColor(.white)
                Text(detail)
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundColor(.gSubtext)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func step(_ n: Int, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(n)")
                .font(.system(size: 12, weight: .black, design: .rounded))
                .frame(width: 22, height: 22)
                .background(Circle().fill(Color.gAccent.opacity(0.25)))
                .foregroundColor(.white)
            Text(text)
                .font(.system(size: 13, weight: .medium, design: .rounded))
                .foregroundColor(.gSubtext)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func handleScannedQRCode(_ rawValue: String) {
        let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        // Eğer karekod içinde "AIza..." formatında bir anahtar gömülüyse (örn. URL veya metin içinde) doğrudan onu ayıkla, yoksa tüm metni kullan
        let extractedKey: String
        if let range = trimmed.range(of: #"AIza[0-9A-Za-z_\-]{25,}"#, options: .regularExpression) {
            extractedKey = String(trimmed[range])
        } else {
            extractedKey = trimmed
        }

        input = extractedKey
        consentChecked = true
        errorText = nil
        save()
    }

    private func save() {
        guard consentChecked else {
            errorText = "Devam etmek için veri paylaşım onay kutusunu işaretlemelisin."
            return
        }
        let candidate = effectiveKeyCandidate
        guard !candidate.isEmpty, !isChecking else { return }
        isChecking = true
        errorText = nil
        Task {
            let error = await AIKeyStore.validate(candidate)
            isChecking = false
            if let error {
                errorText = error
                return
            }
            storedKey = candidate
            storedConsent = true
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            dismiss()
            if let onSaved {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { onSaved() }
            }
        }
    }
}

// MARK: - QR Code Scanner Sheet

struct QRCodeScannerSheet: View {
    var onCodeScanned: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var cameraPermissionDenied = false
    @State private var isTorchOn = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if cameraPermissionDenied {
                VStack(spacing: 16) {
                    Image(systemName: "camera.fill")
                        .font(.system(size: 44, weight: .bold))
                        .foregroundColor(.gDanger)
                    Text("Kamera Erişimi Kapalı")
                        .font(.system(size: 20, weight: .black, design: .rounded))
                        .foregroundColor(.white)
                    Text("Karekodu tarayabilmek için iOS Ayarlar menüsünden kamera erişimini açabilirsiniz.")
                        .font(.system(size: 14, weight: .medium, design: .rounded))
                        .foregroundColor(.gSubtext)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                    Button {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    } label: {
                        Text("Ayarlar'ı Aç")
                            .font(.system(size: 14, weight: .bold, design: .rounded))
                            .foregroundColor(.black)
                            .padding(.horizontal, 20)
                            .padding(.vertical, 10)
                            .background(Capsule().fill(Color.gCyan))
                    }
                    .padding(.top, 4)
                }
            } else {
                QRScannerRepresentable(
                    isTorchOn: $isTorchOn,
                    onCodeScanned: { code in
                        UINotificationFeedbackGenerator().notificationOccurred(.success)
                        dismiss()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                            onCodeScanned(code)
                        }
                    },
                    onPermissionDenied: {
                        cameraPermissionDenied = true
                    }
                )
                .ignoresSafeArea()

                // Tarama Çerçevesi (HUD)
                VStack {
                    HStack {
                        Button {
                            dismiss()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundColor(.white)
                                .frame(width: 42, height: 42)
                                .background(Circle().fill(Color.black.opacity(0.55)))
                        }

                        Spacer()

                        Text("Karekod Tara")
                            .font(.system(size: 16, weight: .bold, design: .rounded))
                            .foregroundColor(.white)

                        Spacer()

                        Button {
                            isTorchOn.toggle()
                        } label: {
                            Image(systemName: isTorchOn ? "flashlight.on.fill" : "flashlight.off.fill")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundColor(isTorchOn ? .black : .white)
                                .frame(width: 42, height: 42)
                                .background(Circle().fill(isTorchOn ? Color.gCyan : Color.black.opacity(0.55)))
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 20)

                    Spacer()

                    ZStack {
                        RoundedRectangle(cornerRadius: 28, style: .continuous)
                            .stroke(Color.gCyan, lineWidth: 3)
                            .frame(width: 250, height: 250)
                            .shadow(color: Color.gCyan.opacity(0.5), radius: 14)

                        Image(systemName: "qrcode.viewfinder")
                            .font(.system(size: 48, weight: .light))
                            .foregroundColor(.white.opacity(0.28))
                    }

                    Spacer()

                    Text("Erişim Anahtarı karekodunu çerçeveye hizalayın.\nTarandığında otomatik olarak kaydedilecektir.")
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundColor(.white)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                        .padding(.vertical, 14)
                        .background(
                            Capsule()
                                .fill(Color.black.opacity(0.65))
                                .overlay(Capsule().stroke(Color.white.opacity(0.15), lineWidth: 1))
                        )
                        .padding(.bottom, 40)
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

private struct QRScannerRepresentable: UIViewControllerRepresentable {
    @Binding var isTorchOn: Bool
    var onCodeScanned: (String) -> Void
    var onPermissionDenied: () -> Void

    func makeUIViewController(context: Context) -> QRScannerViewController {
        let vc = QRScannerViewController()
        vc.onCodeScanned = onCodeScanned
        vc.onPermissionDenied = onPermissionDenied
        return vc
    }

    func updateUIViewController(_ uiViewController: QRScannerViewController, context: Context) {
        uiViewController.setTorch(isTorchOn)
    }
}

private final class QRScannerViewController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
    var onCodeScanned: ((String) -> Void)?
    var onPermissionDenied: (() -> Void)?

    private let session = AVCaptureSession()
    private var previewLayer: AVCaptureVideoPreviewLayer?
    private var didScan = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        checkPermissionAndSetup()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        previewLayer?.frame = view.bounds
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if session.isRunning {
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                self?.session.stopRunning()
            }
        }
    }

    func setTorch(_ on: Bool) {
        guard let device = AVCaptureDevice.default(for: .video), device.hasTorch else { return }
        try? device.lockForConfiguration()
        device.torchMode = on ? .on : .off
        device.unlockForConfiguration()
    }

    private func checkPermissionAndSetup() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            setupSession()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                DispatchQueue.main.async {
                    if granted {
                        self?.setupSession()
                    } else {
                        self?.onPermissionDenied?()
                    }
                }
            }
        default:
            onPermissionDenied?()
        }
    }

    private func setupSession() {
        guard let videoDevice = AVCaptureDevice.default(for: .video),
              let videoInput = try? AVCaptureDeviceInput(device: videoDevice),
              session.canAddInput(videoInput) else {
            return
        }
        session.addInput(videoInput)

        let metadataOutput = AVCaptureMetadataOutput()
        guard session.canAddOutput(metadataOutput) else { return }
        session.addOutput(metadataOutput)
        metadataOutput.setMetadataObjectsDelegate(self, queue: DispatchQueue.main)
        metadataOutput.metadataObjectTypes = [.qr]

        let preview = AVCaptureVideoPreviewLayer(session: session)
        preview.frame = view.bounds
        preview.videoGravity = .resizeAspectFill
        view.layer.addSublayer(preview)
        self.previewLayer = preview

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            self?.session.startRunning()
        }
    }

    func metadataOutput(
        _ output: AVCaptureMetadataOutput,
        didOutput metadataObjects: [AVMetadataObject],
        from connection: AVCaptureConnection
    ) {
        guard !didScan,
              let object = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
              object.type == .qr,
              let stringValue = object.stringValue,
              !stringValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return
        }
        didScan = true
        session.stopRunning()
        onCodeScanned?(stringValue)
    }
}
