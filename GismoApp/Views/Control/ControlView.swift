import SwiftUI

struct ControlView: View {
    let robot: Robot
    @StateObject private var viewModel: ControlViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var headerAppeared = false
    @State private var joystickAppeared = false
    @State private var showAPModeConfirmation = false
    @State private var showFaceMode = false

    init(robot: Robot) {
        self.robot = robot
        self._viewModel = StateObject(wrappedValue: ControlViewModel(robot: robot))
    }

    var body: some View {
        ZStack {
            GismoBackground()

            VStack(spacing: 0) {
                // Header
                controlHeader

                if let errorMessage = viewModel.errorMessage {
                    HStack(spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 12))
                        Text(errorMessage)
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .foregroundColor(.gDanger)
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
                }

                Spacer()

                // Joystick
                joystickSection

                Spacer()

                // Bottom action buttons
                quickActions

                Spacer(minLength: 36)
            }

            if viewModel.isConnected, viewModel.robot.isBatteryDepleted, let pct = viewModel.robot.clampedBatteryPercent {
                LowBatteryLockOverlay(
                    robotName: viewModel.robot.name,
                    batteryPercent: pct,
                    onClose: { dismiss() }
                )
                .transition(.opacity)
                .zIndex(30)
            }
        }
        .fullScreenCover(isPresented: $showFaceMode) {
            GismoFaceView(robot: robot)
        }
        .onAppear {
            withAnimation(.spring(response: 0.5, dampingFraction: 0.8).delay(0.08)) {
                headerAppeared = true
            }
            withAnimation(.spring(response: 0.6, dampingFraction: 0.72).delay(0.22)) {
                joystickAppeared = true
            }
        }
        .alert("AP Moduna Al?", isPresented: $showAPModeConfirmation) {
            Button("Vazgeç", role: .cancel) {}
            Button("AP Moduna Al", role: .destructive) {
                viewModel.resetRobotToAPMode()
            }
        } message: {
            Text("Robotun kayıtlı WiFi bilgileri silinecek ve yeniden başlatıldığında GISMO_AP ağı açılacak.")
        }
    }

    // MARK: - Header

    private var controlHeader: some View {
        HStack(spacing: 14) {
            Button { dismiss() } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(.white)
                    .frame(width: 44, height: 44)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(Color.gSurface2)
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .stroke(Color.gBorder, lineWidth: 1)
                            )
                    )
            }
            .buttonStyle(ScaleButtonStyle())

            VStack(alignment: .leading, spacing: 4) {
                Text(viewModel.robot.name)
                    .font(.system(size: 20, weight: .black, design: .rounded))
                    .foregroundColor(.white)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    StatusBadge(isOnline: viewModel.isConnected)
                    BatteryBadge(
                        percent: viewModel.robot.batteryPercent,
                        voltage: viewModel.robot.batteryVoltage,
                        isOnline: viewModel.isConnected
                    )
                }
            }

            Spacer()

            // Quick switch to Gismo AI Face Mode
            Button {
                showFaceMode = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 13, weight: .bold))
                    Text("Yüz Modu")
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                }
                .foregroundColor(.black)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(
                    Capsule()
                        .fill(LinearGradient.cyberCyan)
                        .shadow(color: Color.gSuccess.opacity(0.3), radius: 8, x: 0, y: 4)
                )
            }
            .buttonStyle(ScaleButtonStyle())
        }
        .padding(.horizontal, 20)
        .padding(.top, 56)
        .padding(.bottom, 12)
        .opacity(headerAppeared ? 1 : 0)
        .offset(y: headerAppeared ? 0 : -20)
    }

    // MARK: - Joystick

    private var joystickSection: some View {
        JoystickView(command: $viewModel.currentCommand) { cmd in
            viewModel.sendCommand(cmd)
        }
        .scaleEffect(joystickAppeared ? 1 : 0.65)
        .opacity(joystickAppeared ? 1 : 0)
    }

    // MARK: - Quick Actions

    private var quickActions: some View {
        HStack(spacing: 12) {
            // Stop button
            Button {
                viewModel.stopRobot()
                let g = UIImpactFeedbackGenerator(style: .heavy)
                g.impactOccurred()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "octagon.fill")
                        .font(.system(size: 16, weight: .bold))
                    Text("Durdur")
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                }
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 54)
                .background(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(LinearGradient.dangerGradient)
                        .overlay(
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .stroke(Color.white.opacity(0.22), lineWidth: 1)
                        )
                        .shadow(color: Color.gDanger.opacity(0.32), radius: 10, x: 0, y: 5)
                )
            }
            .buttonStyle(ScaleButtonStyle())

            // Wi-Fi Reset (AP Mode) button
            Button {
                showAPModeConfirmation = true
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "wifi.exclamationmark")
                        .font(.system(size: 15, weight: .bold))
                    Text("Wi-Fi Sıfırla")
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                }
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 54)
                .background(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(Color.gSurface2)
                        .overlay(
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .stroke(Color.gBorder, lineWidth: 1)
                        )
                )
            }
            .buttonStyle(ScaleButtonStyle())
            .disabled(!viewModel.isConnected)
            .opacity(viewModel.isConnected ? 1 : 0.45)
        }
        .padding(.horizontal, 24)
        .opacity(joystickAppeared ? 1 : 0)
    }
}

#Preview {
    ControlView(robot: Robot(name: "Gismo", ipAddress: "192.168.1.42", isOnline: true))
}
