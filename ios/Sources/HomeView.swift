import SwiftUI
import RemoteCore

/// One focus: the Macs you can open in one tap. Bauhaus Bauspiel blocks on a warm page with Liquid Glass floating chrome.
struct HomeView: View {
    /// PhoneModel's resting status; anything else is worth a line on this screen.
    static let idleStatus = "Ваш Mac. Под рукой."
    @ObservedObject var model: PhoneModel
    @Binding var scanning: Bool
    @State private var reached = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var pendingInvite: Bool {
        guard let invite = try? RemoteInvite(model.invitation), invite.secret != nil else { return false }
        return !model.computers.contains { $0.id == invite.hostID }
    }
    private var notice: String? {
        model.status == Self.idleStatus ? nil : model.status
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            RemoteBackdrop()
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    wordmark.padding(.top, 12)
                    if model.computers.isEmpty { hero } else { computers }
                    if pendingInvite { invitation.padding(.top, 24) }
                    if let notice {
                        HStack(spacing: 10) {
                            NeedsSign(size: 16)
                            Text(notice)
                                .bauspiel(Bauspiel.Typography.note)
                                .foregroundStyle(Bauspiel.Palette.ink)
                        }
                        .padding(.top, 20)
                        .transition(.opacity)
                    }
                }
                .padding(.horizontal, 24).padding(.bottom, 140)
                .frame(maxWidth: 560, alignment: .leading).frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            actions
        }
        .animation(Bauspiel.Motion.slide, value: model.computers.map(\.id))
        .animation(Bauspiel.Motion.quick, value: notice)
        .onAppear {
            if reduceMotion { reached = true }
            else { withAnimation(Bauspiel.Motion.move.delay(0.12)) { reached = true } }
        }
    }

    private var wordmark: some View {
        HStack(spacing: 10) {
            RemoteBrandMark(size: 22)
            LabelText("WAI Remote", role: Bauspiel.Typography.labelCompact)
                .foregroundStyle(Bauspiel.Palette.ink)
        }
        .accessibilityElement(children: .combine)
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: 16) {
            RemoteBrandMark(size: 72, progress: reached ? 1 : 0)
                .padding(.top, 64).padding(.bottom, 16)
            LabelText("Ваш Mac.\nПод рукой.", role: Bauspiel.Typography.display)
                .foregroundStyle(Bauspiel.Palette.ink)
            Text("Подключитесь один раз — потом достаточно одного нажатия.")
                .bauspiel(Bauspiel.Typography.words)
                .foregroundStyle(Bauspiel.Palette.grey)
            Text("На Mac откройте WAI Remote → «Этот Mac» и отсканируйте QR-код.")
                .bauspiel(Bauspiel.Typography.note)
                .foregroundStyle(Bauspiel.Palette.grey)
                .padding(.top, 6)
        }
    }

    private var computers: some View {
        VStack(alignment: .leading, spacing: 14) {
            LabelText("Компьютеры", role: Bauspiel.Typography.title)
                .foregroundStyle(Bauspiel.Palette.ink)
                .padding(.top, 32)
            VStack(spacing: 0) {
                ForEach(Array(model.computers.enumerated()), id: \.element.id) { index, computer in
                    if index > 0 {
                        BlockDivider(inset: 68)
                    }
                    Button {
                        if model.connected || model.connecting || model.connectionBusy { model.disconnect(message: "") }
                        model.invitation = computer.invitation; model.connect()
                    } label: {
                        ComputerRow(name: computer.name)
                    }
                    .buttonStyle(RowPress())
                    .contextMenu { Button("Забыть этот Mac", systemImage: "trash", role: .destructive) { model.forget(computer.id) } }
                    .accessibilityHint("Подключиться")
                }
            }
            .groupedBlock()
        }
    }

    private var invitation: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                LabelText("Новое приглашение", role: Bauspiel.Typography.heading)
                    .foregroundStyle(Bauspiel.Palette.ink)
                Text("Владелец Mac подтвердит доступ один раз.")
                    .bauspiel(Bauspiel.Typography.note)
                    .foregroundStyle(Bauspiel.Palette.grey)
            }
            Spacer(minLength: 8)
            Button(action: model.connect) {
                LabelText("Открыть")
            }
            .remotePrimaryButton()
        }
        .contentBlock(padding: 16)
    }

    private var actions: some View {
        GlassGroup(spacing: 12) {
            HStack(spacing: 12) {
                Button { scanning = true } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "qrcode.viewfinder")
                            .font(.system(size: 17, weight: .semibold))
                        LabelText(model.computers.isEmpty ? "Сканировать QR-код" : "Добавить Mac")
                    }
                }
                .remotePrimaryButton(wide: true)
                .accessibilityIdentifier("scanInvitationQR")

                PasteButton(payloadType: String.self) { values in
                    guard let first = values.first else { return }
                    if model.connected || model.connecting || model.connectionBusy { model.disconnect(message: "") }
                    model.invitation = first.trimmingCharacters(in: .whitespacesAndNewlines); model.connect()
                }
                .labelStyle(.iconOnly)
                .buttonBorderShape(.circle)
                .controlSize(.large)
                .tint(Bauspiel.Palette.ink)
                .accessibilityIdentifier("pasteInvitation")
            }
        }
        .padding(.horizontal, 24).padding(.bottom, 16)
        .frame(maxWidth: 560)
    }
}

private struct ComputerRow: View {
    let name: String
    var body: some View {
        HStack(spacing: 14) {
            BlockIconBadge(symbol: "display", size: 40)
            Text(name)
                .bauspiel(Bauspiel.Typography.heading)
                .foregroundStyle(Bauspiel.Palette.ink)
                .lineLimit(1)
            Spacer(minLength: 8)
            BrandArrow()
                .stroke(Bauspiel.Palette.ink, style: StrokeStyle(lineWidth: 2, lineCap: .square, lineJoin: .miter))
                .frame(width: 12, height: 12)
                .padding(.trailing, 4)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .contentShape(Rectangle())
    }
}

private struct RowPress: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? Bauspiel.Palette.soft2 : .clear)
            .offset(y: configuration.isPressed && !reduceMotion ? Bauspiel.Motion.flatTravel : 0)
            .animation(configuration.isPressed ? Bauspiel.Motion.press : Bauspiel.Motion.release, value: configuration.isPressed)
    }
}
