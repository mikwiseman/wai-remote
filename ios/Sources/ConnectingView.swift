import SwiftUI

/// While the Mac answers (or its owner approves), nothing else competes for attention.
struct ConnectingView: View {
    @ObservedObject var model: PhoneModel

    var body: some View {
        ZStack {
            RemoteBackdrop()
            GeometryReader { geometry in
                ScrollView {
                    VStack(spacing: 0) {
                        Spacer(minLength: 32)
                        RemoteBrandMark(size: 76)
                            .padding(.bottom, 32)

                        Text(model.computerName)
                            .bauspiel(Bauspiel.Typography.display)
                            .foregroundStyle(Bauspiel.Palette.ink)

                        HStack(spacing: 10) {
                            if model.connectionBusy {
                                NeedsSign(size: 20)
                            } else {
                                WorkingDots(dotSize: 7)
                            }
                            LabelText(model.status, role: Bauspiel.Typography.heading)
                                .foregroundStyle(Bauspiel.Palette.ink)
                        }
                        .padding(.top, 14)

                        if !model.detail.isEmpty {
                            Text(model.detail)
                                .bauspiel(Bauspiel.Typography.note)
                                .foregroundStyle(Bauspiel.Palette.grey)
                                .padding(.top, 8)
                        }

                        Spacer(minLength: 36)

                        if model.connectionBusy {
                            Button {
                                if model.canSwitchConnection { model.switchConnection() }
                                else { model.retryConnection() }
                            } label: {
                                LabelText(model.canSwitchConnection ? "Подключиться здесь" : "Повторить")
                            }
                            .remotePrimaryButton(wide: true)
                            .accessibilityIdentifier("retryBusyConnection")
                            .padding(.bottom, 16)
                        }

                        Button { model.disconnect(message: HomeView.idleStatus) } label: {
                            LabelText("Отменить")
                        }
                        .remoteQuietButton()
                    }
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 480, minHeight: max(0, geometry.size.height - 64))
                    .padding(32).frame(maxWidth: .infinity)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
    }
}
