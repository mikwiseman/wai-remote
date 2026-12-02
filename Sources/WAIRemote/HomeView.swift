import AppKit
import SwiftUI
import RemoteCore

struct HomeView: View {
    @ObservedObject var host: HostModel
    @ObservedObject var viewer: MacViewerModel
    let connect: () -> Void

    @State private var sharingTab = false
    @State private var copied = false
    @State private var editing: SavedComputer?
    @State private var computerName = ""
    @State private var scanningQR = false
    @State private var approvalDuration = ApprovalDuration.untilRevoked
    @State private var heroReached = false
    @State private var pulse = false
    @Namespace private var tabSelection
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private func connectInvitation() {
        let trimmed = viewer.invitationDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        viewer.invitation = trimmed
        connect()
    }

    private func pasteInvitation() {
        guard let raw = NSPasteboard.general.string(forType: .string)?
            .trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return }
        viewer.invitationDraft = raw
        if (try? RemoteInvite(raw)) != nil, !viewer.connecting {
            connectInvitation()
        }
    }

    private func motion(_ animation: Animation) -> Animation {
        reduceMotion ? .easeInOut(duration: 0.16) : animation
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            RemoteBackdrop()

            VStack(spacing: 0) {
                topBar
                    .padding(.top, 14)
                    .padding(.bottom, 8)

                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        if sharingTab {
                            shareContent
                                .transition(.opacity)
                        } else {
                            connectContent
                                .transition(.opacity)
                        }
                    }
                    .frame(maxWidth: 560, alignment: .leading)
                    .padding(.horizontal, 32)
                    .padding(.top, 18)
                    .padding(.bottom, (!sharingTab && host.sharing) ? 74 : 32)
                    .frame(maxWidth: .infinity)
                }
            }

            if !sharingTab && host.sharing {
                liveSharingPill
                    .padding(.bottom, 18)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .frame(minWidth: 560, maxWidth: .infinity, minHeight: 480, maxHeight: .infinity, alignment: .top)
        .tint(Brand.accent)
        .animation(motion(.spring(duration: 0.32, bounce: 0.16)), value: sharingTab)
        .animation(motion(.smooth(duration: 0.25)), value: host.sharing)
        .animation(motion(.smooth(duration: 0.25)), value: host.pending?.id)
        .animation(motion(.smooth(duration: 0.25)), value: viewer.computers.map(\.id))
        .onAppear {
            if host.starting || host.sharing || host.accessEnabled || host.permissionRequested {
                sharingTab = true
            }
            if reduceMotion {
                heroReached = true
            } else {
                withAnimation(.spring(duration: 0.5, bounce: 0.2).delay(0.05)) { heroReached = true }
                withAnimation(.easeInOut(duration: 1.6).repeatForever(autoreverses: true)) { pulse = true }
            }
        }
        .onChange(of: host.pending?.id) { _, pending in
            if pending != nil {
                sharingTab = true
                approvalDuration = .untilRevoked
            }
        }
        .sheet(item: $editing) { computer in
            renameSheet(for: computer)
        }
        .sheet(isPresented: $scanningQR) {
            InvitationScanner { invitation in
                viewer.invitationDraft = invitation
                connectInvitation()
            }
        }
    }

    // MARK: - Top Navigation

    private var topBar: some View {
        GlassGroup(spacing: 8) {
            HStack(spacing: 4) {
                tabButton("Подключиться", symbol: "display", sharing: false)
                tabButton("Поделиться экраном", symbol: "dot.radiowaves.left.and.right", sharing: true)
            }
            .padding(4)
            .remoteGlass(in: Capsule(), interactive: true)
        }
    }

    private func tabButton(_ title: String, symbol: String, sharing: Bool) -> some View {
        let selected = sharingTab == sharing
        return Button {
            withAnimation(motion(.spring(duration: 0.32, bounce: 0.18))) { sharingTab = sharing }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .semibold))
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                if sharing && host.sharing && !selected {
                    Circle()
                        .fill(Brand.accent)
                        .frame(width: 6, height: 6)
                }
            }
            .foregroundStyle(selected ? Brand.onAccent : Color.primary.opacity(0.72))
            .padding(.horizontal, 16)
            .frame(height: 32)
            .background {
                if selected {
                    Capsule()
                        .fill(Brand.accent)
                        .matchedGeometryEffect(id: "tabSelection", in: tabSelection)
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier(sharing ? "shareTab" : "connectTab")
    }

    private var liveSharingPill: some View {
        Button {
            withAnimation(motion(.spring(duration: 0.32, bounce: 0.18))) { sharingTab = true }
        } label: {
            HStack(spacing: 8) {
                Circle()
                    .fill(Brand.accent)
                    .frame(width: 7, height: 7)
                    .opacity(reduceMotion ? 1 : (pulse ? 1 : 0.45))
                Text(host.connectedName.map { "Подключён: \($0)" } ?? "Доступ к вашему экрану открыт")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.primary)
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .remoteGlass(in: Capsule(), interactive: true)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Connect Tab

    private var connectContent: some View {
        VStack(alignment: .leading, spacing: 24) {
            if viewer.computers.isEmpty {
                emptyHero
                invitationComposer
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Ваши компьютеры")
                        .font(.system(size: 30, weight: .bold))
                        .tracking(-0.6)
                    Text("Откройте сохранённый Mac или подключите новый по приглашению.")
                        .font(.system(size: 13.5))
                        .foregroundStyle(.secondary)
                }

                VStack(spacing: 10) {
                    ForEach(viewer.computers) { computer in
                        SavedComputerRow(
                            computer: computer,
                            disabled: viewer.connecting,
                            onConnect: {
                                viewer.invitation = computer.invitation
                                connect()
                            },
                            onRename: {
                                computerName = computer.name
                                editing = computer
                            },
                            onForget: {
                                viewer.forget(computer.id)
                            }
                        )
                    }
                }

                VStack(alignment: .leading, spacing: 10) {
                    Text("Новое подключение")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .padding(.leading, 4)
                    invitationComposer
                }
            }
        }
    }

    private var emptyHero: some View {
        VStack(alignment: .leading, spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Brand.forest)
                    .frame(width: 58, height: 58)
                    .shadow(color: Brand.forest.opacity(0.28), radius: 14, y: 6)
                BrandArrow()
                    .trim(from: 0, to: heroReached ? 1 : 0)
                    .stroke(Brand.mint, style: StrokeStyle(lineWidth: 5.5, lineCap: .round, lineJoin: .round))
                    .frame(width: 24, height: 24)
            }
            .accessibilityHidden(true)

            Text("Ваш Mac. Под рукой.")
                .font(.system(size: 32, weight: .bold))
                .tracking(-0.7)

            Text("Управляйте экраном, печатайте и рисуйте вместе с минимальной задержкой и чёткой картинкой.")
                .font(.system(size: 14))
                .foregroundStyle(.secondary)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 8)
    }

    private var invitationComposer: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "link")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.secondary)
                    TextField("Вставьте ссылку приглашения", text: $viewer.invitationDraft)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13.5))
                        .onSubmit(connectInvitation)
                        .accessibilityIdentifier("connectionInvitation")
                    if !viewer.invitationDraft.isEmpty {
                        Button {
                            viewer.invitationDraft = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 13))
                                .foregroundStyle(.tertiary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Очистить поле")
                    }
                    Button(action: pasteInvitation) {
                        Image(systemName: "doc.on.clipboard")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.secondary)
                            .frame(width: 26, height: 26)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(viewer.connecting)
                    .help("Вставить из буфера обмена")
                    .accessibilityLabel("Вставить ссылку из буфера обмена")
                }
                .padding(.horizontal, 12)
                .frame(height: 38)
                .background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 11, style: .continuous))

                Button {
                    scanningQR = true
                } label: {
                    Image(systemName: "qrcode.viewfinder")
                        .font(.system(size: 15, weight: .medium))
                        .frame(width: 14, height: 18)
                }
                .remoteSecondaryButton()
                .disabled(viewer.connecting)
                .help("Подключиться по QR-коду")
                .accessibilityLabel("Подключиться по QR-коду")
                .accessibilityIdentifier("scanInvitationQR")

                Button("Подключиться", action: connectInvitation)
                    .remoteAccentButton()
                    .disabled(viewer.invitationDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || viewer.connecting)
            }
            .padding(12)
            .remoteCard(cornerRadius: 18)

            Text("На другом Mac откройте WAI Remote и выберите «Поделиться экраном».")
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .padding(.leading, 4)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Share Tab

    private var shareContent: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 10) {
                if let badge = shareStatusBadge {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(badge.active ? Brand.accent : Color.orange)
                            .frame(width: 7, height: 7)
                            .opacity(badge.active && !reduceMotion ? (pulse ? 1 : 0.45) : 1)
                        Text(badge.text)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(badge.active ? Brand.accent : .orange)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background((badge.active ? Brand.accent : Color.orange).opacity(0.12), in: Capsule())
                }

                Text(shareTitle)
                    .font(.system(size: 30, weight: .bold))
                    .tracking(-0.6)
                    .fixedSize(horizontal: false, vertical: true)

                if !shareSubtitle.isEmpty {
                    Text(shareSubtitle)
                        .font(.system(size: 13.5))
                        .foregroundStyle(.secondary)
                        .lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if (!host.sharing || !host.isLab) && (!host.screenAllowed || !host.controlAllowed) {
                VStack(alignment: .leading, spacing: 10) {
                    permissionRow(
                        title: "Запись экрана",
                        detail: "Разрешите запись экрана для WAI Remote в настройках macOS.",
                        granted: host.screenAllowed,
                        action: host.requestScreen
                    )
                    permissionRow(
                        title: "Универсальный доступ",
                        detail: "Включите WAI Remote, чтобы управлять этим Mac удалённо.",
                        granted: host.controlAllowed,
                        action: host.requestControl
                    )
                    if host.permissionRequested && !host.screenAllowed {
                        HStack(spacing: 12) {
                            Text("Если macOS попросила перезапустить приложение, нажмите кнопку справа.")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button("Перезапустить и продолжить") { host.restartForPermissions() }
                                .remoteSecondaryButton()
                        }
                        .padding(.top, 4)
                    }
                }
            }

            if let pending = host.pending {
                pendingApprovalCard(pending)
            }

            if host.accessEnabled && !host.sharing {
                VStack(alignment: .leading, spacing: 12) {
                    Label(host.status, systemImage: host.suspended ? "moon.zzz" : "arrow.trianglehead.2.clockwise.rotate.90")
                        .font(.system(size: 14, weight: .semibold))
                    if !host.detail.isEmpty {
                        Text(host.detail)
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                    }
                    HStack {
                        Spacer()
                        Button("Закрыть доступ", role: .destructive) { host.stop() }
                            .remoteSecondaryButton(destructive: true)
                    }
                }
                .padding(20)
                .remoteCard(cornerRadius: 20)
            }

            if let notice = host.backgroundNotice {
                HStack(spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text(notice)
                        .font(.system(size: 12.5))
                        .foregroundStyle(.primary)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.orange.opacity(0.11), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }

            if host.sharing {
                activeSharingSection
            } else if !host.accessEnabled {
                closedSharingCard
            }

            if !host.peers.isEmpty {
                trustedPeersCard
            }
        }
    }

    private func pendingApprovalCard(_ pending: PendingPeer) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: "person.crop.circle.badge.questionmark")
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(Brand.mint)
                    .frame(width: 42, height: 42)
                    .background(Brand.forest, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(pending.offer.name) хочет подключиться")
                        .font(.system(size: 15, weight: .semibold))
                    Text("Разрешайте подключение, только если вы его ожидаете.")
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                }
            }

            Text("При управлении также доступны текст, изображения и файлы, которые вы копируете в буфер обмена.")
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)

            Picker("Разрешить доступ", selection: $approvalDuration) {
                ForEach(ApprovalDuration.allCases) { duration in
                    Text(duration.title).tag(duration)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("approvalDuration")

            HStack(spacing: 10) {
                Button("Отклонить") { host.reject() }
                    .remoteSecondaryButton()
                Spacer()
                Button("Только просмотр") {
                    host.approve(control: false, expiresAt: approvalDuration.expiresAt())
                }
                .remoteSecondaryButton()
                Button("Разрешить управление") {
                    host.approve(control: true, expiresAt: approvalDuration.expiresAt())
                }
                .remoteAccentButton()
                .disabled(!host.controlAllowed && !host.isLab)
            }
        }
        .padding(20)
        .remoteCard(cornerRadius: 22, highlighted: true)
    }

    @ViewBuilder
    private var activeSharingSection: some View {
        if host.sharedWindowName != nil || host.independentPointer {
            HStack(spacing: 8) {
                Image(systemName: host.sharedWindowName != nil ? "macwindow" : "cursorarrow.motionlines")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Brand.accent)
                Text(host.sharedWindowName ?? "Независимая мышь · весь экран")
                    .font(.system(size: 12, weight: .medium))
                Text("·")
                    .foregroundStyle(.tertiary)
                Text(host.sharedWindowName != nil ? "Независимая мышь, общий буфер" : "Ваша мышь остаётся на месте")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Brand.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }

        if let name = host.connectedName {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 14) {
                    Image(systemName: "display")
                        .font(.system(size: 20, weight: .medium))
                        .foregroundStyle(Brand.mint)
                        .frame(width: 46, height: 46)
                        .background(Brand.forest, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(name)
                            .font(.system(size: 16, weight: .semibold))
                        Text("Активная сессия управления")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                HStack(spacing: 10) {
                    if host.sharedWindowName == nil {
                        Button(host.localDrawing ? "Закончить рисование" : "Рисовать вместе") {
                            host.toggleLocalDraw()
                        }
                        .remoteSecondaryButton()
                        Button("Очистить рисунки") {
                            host.clearInk()
                        }
                        .remoteSecondaryButton()
                    }
                    Spacer()
                    Button("Отключить устройство") {
                        host.disconnectViewer()
                    }
                    .remoteSecondaryButton(destructive: true)
                }
            }
            .padding(20)
            .remoteCard(cornerRadius: 22, highlighted: true)
        } else if host.pending == nil && !host.invite.isEmpty {
            HStack(alignment: .center, spacing: 24) {
                InvitationCodeView(invitation: host.invite, size: 172)

                VStack(alignment: .leading, spacing: 12) {
                    Text("Подключите устройство")
                        .font(.system(size: 16, weight: .semibold))
                    Text("Отсканируйте QR-код в WAI Remote на iPhone или другом Mac, либо отправьте ссылку.")
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)

                    Button {
                        host.copyInvite()
                        withAnimation(motion(.spring(duration: 0.25))) { copied = true }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2.6) {
                            withAnimation(motion(.smooth(duration: 0.2))) { copied = false }
                        }
                    } label: {
                        Label(copied ? "Приглашение скопировано" : "Скопировать приглашение",
                              systemImage: copied ? "checkmark" : "doc.on.doc")
                            .frame(maxWidth: .infinity)
                    }
                    .remoteAccentButton()
                    .controlSize(.large)

                    Text("Без ограничения по времени.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(20)
            .remoteCard(cornerRadius: 22)
        } else if host.pending == nil && !host.starting {
            Button("Создать приглашение") { host.newInvite() }
                .remoteAccentButton()
                .controlSize(.large)
        }

        HStack(alignment: .center, spacing: 16) {
            Text("Доступ сохраняется после обновлений и перезапуска. Экран заблокированного Mac не передаётся.")
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button("Закрыть доступ", role: .destructive) { host.stop() }
                .remoteSecondaryButton(destructive: true)
        }
        .padding(.top, 4)
    }

    private var closedSharingCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Button {
                host.start(lab: false)
            } label: {
                HStack(spacing: 8) {
                    if host.starting {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "dot.radiowaves.left.and.right")
                    }
                    Text(host.starting ? "Открываем доступ…" : "Открыть доступ к экрану")
                        .font(.system(size: 14, weight: .semibold))
                }
                .padding(.horizontal, 6)
            }
            .remoteAccentButton()
            .controlSize(.large)
            .disabled(host.starting || !host.screenAllowed)

            Text(host.independentPointerPreferred
                 ? "Независимая мышь включена — вы продолжаете свободно пользоваться своим указателем."
                 : "Общая мышь включена в настройках — удалённое управление перемещает ваш указатель.")
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if host.status != "Доступ закрыт" {
                Text(host.status)
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .remoteCard(cornerRadius: 22)
    }

    private var trustedPeersCard: some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 12) {
                Text("До конца срока эти устройства могут подключаться без нового приглашения.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .padding(.top, 8)
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    VStack(spacing: 10) {
                        ForEach(host.peers) { peer in
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(peer.name)
                                        .font(.system(size: 13, weight: .medium))
                                    HStack(spacing: 6) {
                                        Text(peer.permissions.control ? "Просмотр и управление" : "Только просмотр")
                                        Text("·")
                                        if let expiry = peer.expiresAt {
                                            Text(peer.isAuthorized(at: context.date)
                                                 ? "До \(expiry.formatted(date: .abbreviated, time: .shortened))"
                                                 : "Срок истёк")
                                                .foregroundStyle(peer.isAuthorized(at: context.date) ? Color.secondary : Color.orange)
                                        } else {
                                            Text("До отзыва")
                                        }
                                    }
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button("Отозвать доступ") { host.forget(peer.id) }
                                    .controlSize(.small)
                            }
                            if peer.id != host.peers.last?.id {
                                Divider().opacity(0.5)
                            }
                        }
                    }
                }
            }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "checkmark.shield")
                    .foregroundStyle(Brand.accent)
                Text("Разрешённые устройства (\(host.peers.count))")
                    .font(.system(size: 13, weight: .semibold))
            }
        }
        .padding(16)
        .remoteCard(cornerRadius: 18)
    }

    private func permissionRow(title: String, detail: String, granted: Bool, action: @escaping () -> Void) -> some View {
        HStack(spacing: 14) {
            Image(systemName: granted ? "checkmark.circle.fill" : "lock.open")
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(granted ? Brand.accent : .orange)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .semibold))
                Text(detail).font(.system(size: 11.5)).foregroundStyle(.secondary)
            }
            Spacer()
            if granted {
                Text("Разрешено")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Brand.accent)
            } else {
                Button("Разрешить…", action: action)
                    .remoteSecondaryButton()
            }
        }
        .padding(14)
        .remoteCard(cornerRadius: 16)
    }

    private func renameSheet(for computer: SavedComputer) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Название компьютера")
                .font(.title3.weight(.semibold))
            TextField("Например, Mac mini дома", text: $computerName)
                .textFieldStyle(.roundedBorder)
                .onSubmit {
                    viewer.rename(computer.id, name: computerName)
                    editing = nil
                }
            HStack {
                Button("Отмена") { editing = nil }
                Spacer()
                Button("Сохранить") {
                    viewer.rename(computer.id, name: computerName)
                    editing = nil
                }
                .remoteAccentButton()
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 360)
    }

    private var shareStatusBadge: (text: String, active: Bool)? {
        if host.suspended { return ("Приостановлено", false) }
        if host.connectedName != nil { return ("В эфире", true) }
        if host.sharing { return (host.registered ? "Готов к подключению" : "Подключение…", host.registered) }
        if host.reconnecting || (host.accessEnabled && !host.sharing) { return ("Восстановление…", false) }
        return nil
    }

    private var shareTitle: String {
        if host.suspended { return "Доступ приостановлен" }
        if host.pending != nil { return "Запрос подключения" }
        if host.connectedName != nil { return host.status }
        if host.reconnecting || host.accessEnabled && !host.sharing { return "Восстанавливаем соединение" }
        if host.starting { return "Открываем доступ" }
        if host.sharing { return host.registered ? "Доступ открыт" : "Подключаем сервер" }
        return "Поделиться экраном"
    }

    private var shareSubtitle: String {
        if host.suspended { return "Продолжим автоматически после разблокировки Mac." }
        if host.pending != nil || host.connectedName != nil { return "" }
        if host.reconnecting || host.accessEnabled && !host.sharing { return "Разрешение сохранено. Соединение восстановится автоматически." }
        if host.sharing {
            return host.registered
                ? "Разрешённые устройства могут подключаться до конца своего срока доступа."
                : "Проверяем связь. Разрешённые устройства смогут подключиться после подтверждения сервера."
        }
        return "Отправьте приглашение человеку или откройте этот Mac со своего iPhone."
    }
}

private struct SavedComputerRow: View {
    let computer: SavedComputer
    let disabled: Bool
    let onConnect: () -> Void
    let onRename: () -> Void
    let onForget: () -> Void

    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 14) {
            Button(action: onConnect) {
                HStack(spacing: 14) {
                    Image(systemName: "display")
                        .font(.system(size: 19, weight: .medium))
                        .foregroundStyle(Brand.mint)
                        .frame(width: 44, height: 44)
                        .background(Brand.forest, in: RoundedRectangle(cornerRadius: 13, style: .continuous))

                    VStack(alignment: .leading, spacing: 2) {
                        Text(computer.name)
                            .font(.system(size: 14.5, weight: .semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .help(computer.name)
                        Text(hovering ? "Открыть экран" : "Сохранённый Mac")
                            .font(.system(size: 11.5))
                            .foregroundStyle(hovering ? Brand.accent : .secondary)
                    }

                    Spacer(minLength: 8)

                    BrandArrow()
                        .stroke(hovering ? Brand.accent : Color.secondary.opacity(0.65),
                                style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                        .frame(width: 11, height: 11)
                        .offset(x: hovering && !reduceMotion ? 2 : 0, y: hovering && !reduceMotion ? -2 : 0)
                        .padding(.trailing, 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(TactileRowStyle())
            .disabled(disabled)
            .accessibilityHint("Подключиться к \(computer.name)")

            Menu {
                Button("Подключиться", systemImage: "arrow.up.right") { onConnect() }
                    .disabled(disabled)
                Divider()
                Button("Переименовать…", systemImage: "pencil") { onRename() }
                Button("Забыть этот Mac", systemImage: "trash", role: .destructive) { onForget() }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 28, height: 28)
                    .contentShape(Circle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .frame(width: 28)
            .accessibilityLabel("Действия с компьютером «\(computer.name)»")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .remoteCard(cornerRadius: 18, highlighted: hovering)
        .onHover { over in
            withAnimation(reduceMotion ? .none : .spring(duration: 0.22, bounce: 0.15)) {
                hovering = over
            }
        }
    }
}

private struct TactileRowStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.985 : 1)
            .animation(reduceMotion ? .none : .spring(duration: 0.22, bounce: 0.3), value: configuration.isPressed)
    }
}

private enum ApprovalDuration: String, CaseIterable, Identifiable {
    case hour, day, untilRevoked
    var id: Self { self }
    var title: String {
        switch self {
        case .hour: "1 час"
        case .day: "24 часа"
        case .untilRevoked: "До отзыва"
        }
    }
    func expiresAt(from now: Date = Date()) -> Date? {
        switch self {
        case .hour: now.addingTimeInterval(3_600)
        case .day: now.addingTimeInterval(86_400)
        case .untilRevoked: nil
        }
    }
}
