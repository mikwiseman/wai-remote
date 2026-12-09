import AppKit
import SwiftUI
import RemoteCore

struct HomeView: View {
    @ObservedObject var host: HostModel
    @ObservedObject var viewer: MacViewerModel
    let connect: () -> Void

    @State private var sharingTab = false
    @State private var addingComputer = false
    @State private var copied = false
    @State private var editing: SavedComputer?
    @State private var computerName = ""
    @State private var scanningQR = false
    @State private var heroReached = false
    @FocusState private var inviteFocused: Bool
    @Namespace private var tabSelection
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private func connectInvitation() {
        let trimmed = viewer.invitationDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        viewer.invitation = trimmed
        addingComputer = false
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
        reduceMotion ? .easeInOut(duration: 0.12) : animation
    }

    var body: some View {
        ZStack {
            RemoteBackdrop()

            VStack(spacing: 0) {
                topBar
                    .padding(.top, 24)
                    .padding(.bottom, 8)

                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        if sharingTab {
                            shareContent
                                .transition(.opacity)
                        } else {
                            connectContent
                                .transition(.opacity)
                        }
                    }
                    .frame(maxWidth: 540, alignment: .leading)
                    .padding(.horizontal, 28)
                    .padding(.top, 16)
                    .padding(.bottom, 32)
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .frame(minWidth: 560, maxWidth: .infinity, minHeight: 480, maxHeight: .infinity, alignment: .top)
        .tint(Bauspiel.Palette.ink)
        .animation(motion(Bauspiel.Motion.slide), value: sharingTab)
        .animation(motion(Bauspiel.Motion.slide), value: addingComputer)
        .animation(motion(Bauspiel.Motion.quick), value: host.sharing)
        .animation(motion(Bauspiel.Motion.quick), value: host.pending?.id)
        .animation(motion(Bauspiel.Motion.quick), value: viewer.computers.map(\.id))
        .onAppear {
            if host.pending != nil || (viewer.computers.isEmpty && (host.starting || host.sharing || host.accessEnabled || host.permissionRequested)) {
                sharingTab = true
            }
            if reduceMotion {
                heroReached = true
            } else {
                withAnimation(Bauspiel.Motion.move.delay(0.05)) { heroReached = true }
            }
        }
        .onChange(of: host.pending?.id) { _, pending in
            if pending != nil { sharingTab = true }
        }
        .onChange(of: viewer.invitationDraft) { _, draft in
            if !draft.isEmpty && !viewer.computers.isEmpty {
                sharingTab = false
                addingComputer = true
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

    // MARK: - Top Liquid Glass Navigation Capsule

    private var topBar: some View {
        GlassGroup(spacing: 8) {
            HStack(spacing: 2) {
                tabButton("Подключиться", sharing: false)
                tabButton("Этот Mac", sharing: true)
            }
            .padding(3)
            .background(Bauspiel.Palette.soft.opacity(0.45), in: Capsule(style: .continuous))
            .glassBlock(.capsule, interactive: true)
        }
    }

    private func tabButton(_ title: String, sharing: Bool) -> some View {
        let selected = sharingTab == sharing
        return Button {
            withAnimation(motion(Bauspiel.Motion.slide)) { sharingTab = sharing }
        } label: {
            HStack(spacing: 6) {
                if sharing && host.sharing && !selected {
                    LiveSign(color: Bauspiel.Palette.green, size: 7)
                }
                LabelText(title, role: Bauspiel.Typography.labelCompact)
            }
            .foregroundStyle(selected ? Bauspiel.Palette.ink : Bauspiel.Palette.grey)
            .padding(.horizontal, 16)
            .frame(height: 28)
            .background {
                if selected {
                    Capsule(style: .continuous)
                        .fill(Bauspiel.Palette.page)
                        .matchedGeometryEffect(id: "tabSelection", in: tabSelection)
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier(sharing ? "shareTab" : "connectTab")
    }

    // MARK: - Connect Tab

    private var connectContent: some View {
        VStack(alignment: .leading, spacing: 20) {
            if viewer.computers.isEmpty {
                emptyHero
                invitationComposer
            } else {
                HStack(alignment: .firstTextBaseline) {
                    LabelText("Компьютеры", role: Bauspiel.Typography.display)
                        .foregroundStyle(Bauspiel.Palette.ink)
                    Spacer()
                    Button {
                        withAnimation(motion(Bauspiel.Motion.slide)) {
                            addingComputer.toggle()
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: addingComputer ? "xmark" : "plus")
                                .font(.system(size: 11, weight: .bold))
                            LabelText(addingComputer ? "Скрыть" : "Добавить")
                        }
                    }
                    .remoteSoftButton()
                    .accessibilityIdentifier("toggleAddComputer")
                }

                VStack(spacing: 0) {
                    ForEach(Array(viewer.computers.enumerated()), id: \.element.id) { index, computer in
                        if index > 0 {
                            BlockDivider(inset: 52)
                        }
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
                .groupedBlock()

                if addingComputer {
                    invitationComposer
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
        }
    }

    private var emptyHero: some View {
        VStack(alignment: .leading, spacing: 12) {
            RemoteBrandMark(size: 48, progress: heroReached ? 1 : 0)
                .padding(.bottom, 4)

            LabelText("Ваш Mac. Под рукой.", role: Bauspiel.Typography.display)
                .foregroundStyle(Bauspiel.Palette.ink)

            Text("Подключитесь один раз — потом достаточно одного нажатия.")
                .bauspiel(Bauspiel.Typography.body)
                .foregroundStyle(Bauspiel.Palette.grey)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 8)
    }

    private var invitationComposer: some View {
        HStack(spacing: 8) {
            FieldBlock(focused: inviteFocused) {
                TextField("Вставьте ссылку приглашения", text: $viewer.invitationDraft)
                    .textFieldStyle(.plain)
                    .bauspiel(Bauspiel.Typography.body)
                    .focused($inviteFocused)
                    .onSubmit(connectInvitation)
                    .accessibilityIdentifier("connectionInvitation")
                if !viewer.invitationDraft.isEmpty {
                    Button {
                        viewer.invitationDraft = ""
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(Bauspiel.Palette.grey)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Очистить")
                }
                Button(action: pasteInvitation) {
                    Image(systemName: "doc.on.clipboard")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Bauspiel.Palette.grey)
                        .frame(width: 22, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(viewer.connecting)
                .help("Вставить из буфера обмена")
                .accessibilityLabel("Вставить ссылку из буфера обмена")
            }

            Button {
                scanningQR = true
            } label: {
                Image(systemName: "qrcode.viewfinder")
                    .font(.system(size: 14, weight: .semibold))
            }
            .remoteIconBlock()
            .disabled(viewer.connecting)
            .help("Сканировать QR-код")
            .accessibilityLabel("Подключиться по QR-коду")
            .accessibilityIdentifier("scanInvitationQR")

            Button(action: connectInvitation) {
                LabelText("Подключиться")
            }
            .remotePrimaryButton()
            .disabled(viewer.invitationDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || viewer.connecting)
        }
        .contentBlock(padding: 12)
    }

    // MARK: - Share ("Этот Mac") Tab

    private var shareContent: some View {
        VStack(alignment: .leading, spacing: 16) {
            shareHeader

            if (!host.sharing || !host.isLab) && (!host.screenAllowed || !host.controlAllowed) {
                VStack(spacing: 0) {
                    permissionRow(
                        title: "Запись экрана",
                        detail: "Нужно, чтобы передавать экран.",
                        granted: host.screenAllowed,
                        action: host.requestScreen
                    )
                    BlockDivider(inset: 48)
                    permissionRow(
                        title: "Универсальный доступ",
                        detail: "Нужно для мыши, клавиатуры и Dock.",
                        granted: host.controlAllowed,
                        action: host.requestControl
                    )
                    if host.permissionRequested && !host.screenAllowed {
                        BlockDivider(inset: 16)
                        HStack(spacing: 12) {
                            Text("Перезапустите приложение после выдачи разрешения.")
                                .bauspiel(Bauspiel.Typography.note)
                                .foregroundStyle(Bauspiel.Palette.grey)
                            Spacer()
                            Button { host.restartForPermissions() } label: {
                                LabelText("Перезапустить")
                            }
                            .remoteSoftButton()
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                    }
                }
                .groupedBlock()
            }

            if let pending = host.pending {
                pendingApprovalBlock(pending)
            }

            if let notice = host.backgroundNotice {
                HStack(spacing: 10) {
                    NeedsSign(size: 18)
                    Text(notice)
                        .bauspiel(Bauspiel.Typography.note)
                        .foregroundStyle(Bauspiel.Palette.ink)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentBlock(padding: 14)
            }

            if host.sharing {
                activeSharingBody
            } else if host.accessEnabled {
                HStack(spacing: 12) {
                    if host.suspended {
                        NeedsSign(size: 18)
                    } else {
                        WorkingDots(dotSize: 5)
                    }
                    Text(host.suspended ? "Доступ возобновится после разблокировки Mac." : "Восстанавливаем соединение…")
                        .bauspiel(Bauspiel.Typography.body)
                        .foregroundStyle(Bauspiel.Palette.ink)
                    Spacer()
                }
                .contentBlock(padding: 16)
            }

            if host.sharedWindowName == nil {
                pointerModeBlock
            }

            if !host.peers.isEmpty {
                trustedPeersBlock
            }
        }
    }

    private var shareHeader: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 10) {
                    if host.pending != nil || host.suspended {
                        NeedsSign(size: 20)
                    } else if host.starting || host.reconnecting || (host.sharing && !host.registered) || (host.accessEnabled && !host.sharing) {
                        WorkingDots(dotSize: 6)
                    } else if host.sharing {
                        DoneSign(size: 20)
                    }
                    LabelText(shareTitle, role: Bauspiel.Typography.display)
                        .foregroundStyle(Bauspiel.Palette.ink)
                        .lineLimit(1)
                }
                if !shareSubtitle.isEmpty {
                    Text(shareSubtitle)
                        .bauspiel(Bauspiel.Typography.note)
                        .foregroundStyle(Bauspiel.Palette.grey)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Spacer(minLength: 8)

            if host.sharing || host.accessEnabled {
                Button { host.stop() } label: {
                    LabelText("Закрыть")
                }
                .remoteQuietButton()
            } else {
                Button {
                    host.start(lab: false)
                } label: {
                    if host.starting {
                        WorkingDots(dotSize: 5)
                    } else {
                        LabelText("Открыть доступ")
                    }
                }
                .remotePrimaryButton()
                .disabled(host.starting || !host.screenAllowed)
            }
        }
    }

    private func pendingApprovalBlock(_ pending: PendingPeer) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                NeedsSign(size: 22)
                    .padding(.top, 2)
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(pending.offer.name) хочет подключиться")
                        .bauspiel(Bauspiel.Typography.heading)
                        .foregroundStyle(Bauspiel.Palette.ink)
                    Text("После одобрения это устройство сможет подключаться в один клик, пока вы не отзовёте доступ.")
                        .bauspiel(Bauspiel.Typography.note)
                        .foregroundStyle(Bauspiel.Palette.grey)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            HStack(spacing: 10) {
                Button { host.reject() } label: {
                    LabelText("Отклонить")
                }
                .remoteQuietButton()

                Menu {
                    Button("Только просмотр") {
                        host.approve(control: false, expiresAt: nil)
                    }
                    Divider()
                    Button("Полный доступ на 1 час") {
                        host.approve(control: true, expiresAt: Date().addingTimeInterval(3_600))
                    }
                    .disabled(!host.controlAllowed && !host.isLab)
                    Button("Полный доступ на 24 часа") {
                        host.approve(control: true, expiresAt: Date().addingTimeInterval(86_400))
                    }
                    .disabled(!host.controlAllowed && !host.isLab)
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(Bauspiel.Palette.ink)
                        .frame(width: 28, height: 28)
                        .background(Bauspiel.Palette.page, in: RoundedRectangle(cornerRadius: Bauspiel.Radius.block, style: .continuous))
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .frame(width: 28)
                .help("Ограниченный доступ")
                .accessibilityLabel("Параметры доступа")

                Spacer()

                Button {
                    host.approve(control: true, expiresAt: nil)
                } label: {
                    LabelText("Разрешить")
                }
                .remotePrimaryButton()
                .disabled(!host.controlAllowed && !host.isLab)
            }
        }
        .contentBlock(padding: 16)
    }

    @ViewBuilder
    private var activeSharingBody: some View {
        if let name = host.connectedName {
            HStack(spacing: 12) {
                DoneSign(size: 20)
                VStack(alignment: .leading, spacing: 2) {
                    Text(name)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Bauspiel.Palette.ink)
                    Text("Активная сессия")
                        .bauspiel(Bauspiel.Typography.note)
                        .foregroundStyle(Bauspiel.Palette.grey)
                }
                Spacer()

                if host.sharedWindowName == nil {
                    Menu {
                        Button(host.localDrawing ? "Закончить рисование" : "Рисовать поверх экрана",
                               systemImage: "pencil.tip") {
                            host.toggleLocalDraw()
                        }
                        Button("Очистить рисунки", systemImage: "trash") {
                            host.clearInk()
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(Bauspiel.Palette.ink)
                            .frame(width: 28, height: 28)
                            .background(Bauspiel.Palette.page, in: RoundedRectangle(cornerRadius: Bauspiel.Radius.block, style: .continuous))
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .frame(width: 28)
                    .help("Дополнительно")
                    .accessibilityLabel("Дополнительные действия")
                }

                Button {
                    host.disconnectViewer()
                } label: {
                    LabelText("Отключить")
                }
                .remoteQuietButton()
            }
            .contentBlock(padding: 16)
        } else if host.pending == nil && !host.invite.isEmpty {
            HStack(alignment: .center, spacing: 20) {
                InvitationCodeView(invitation: host.invite, size: 136)

                VStack(alignment: .leading, spacing: 10) {
                    LabelText("Новое устройство", role: Bauspiel.Typography.heading)
                        .foregroundStyle(Bauspiel.Palette.ink)
                    Text("Отсканируйте QR или отправьте ссылку один раз — дальше подключение по кнопке.")
                        .bauspiel(Bauspiel.Typography.note)
                        .foregroundStyle(Bauspiel.Palette.grey)
                        .fixedSize(horizontal: false, vertical: true)

                    HStack(spacing: 8) {
                        Button {
                            host.copyInvite()
                            withAnimation(motion(Bauspiel.Motion.doneIn)) { copied = true }
                            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
                                withAnimation(motion(Bauspiel.Motion.quick)) { copied = false }
                            }
                        } label: {
                            HStack(spacing: 6) {
                                if copied {
                                    DoneSign(size: 14)
                                } else {
                                    Image(systemName: "doc.on.doc")
                                        .font(.system(size: 12, weight: .semibold))
                                }
                                LabelText(copied ? "Скопировано" : "Скопировать ссылку")
                            }
                        }
                        .remotePrimaryButton()

                        Button {
                            host.newInvite()
                        } label: {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 13, weight: .semibold))
                        }
                        .remoteIconBlock()
                        .help("Создать новую ссылку")
                        .accessibilityLabel("Создать новую ссылку")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .contentBlock(padding: 16)
        } else if host.pending == nil && !host.starting {
            HStack {
                Text("Создайте приглашение для нового устройства.")
                    .bauspiel(Bauspiel.Typography.body)
                    .foregroundStyle(Bauspiel.Palette.grey)
                Spacer()
                Button { host.newInvite() } label: {
                    LabelText("Создать ссылку")
                }
                .remotePrimaryButton()
            }
            .contentBlock(padding: 16)
        }
    }

    private var pointerModeBlock: some View {
        HStack(spacing: 12) {
            BlockIconBadge(symbol: "cursorarrow.motionlines")
            VStack(alignment: .leading, spacing: 2) {
                Text("Независимая мышь")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Bauspiel.Palette.ink)
                Text(host.independentPointerPreferred
                     ? "Отдельный курсор гостя — ваша мышь остаётся на месте."
                     : "Выключена — полный доступ к Dock, меню и всем приложениям.")
                    .bauspiel(Bauspiel.Typography.note)
                    .foregroundStyle(Bauspiel.Palette.grey)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            Toggle("Независимая мышь", isOn: $host.independentPointerPreferred)
                .toggleStyle(BlockSwitchStyle())
                .accessibilityIdentifier("homeIndependentPointer")
        }
        .contentBlock(padding: 14)
    }

    private var trustedPeersBlock: some View {
        DisclosureGroup {
            TimelineView(.periodic(from: .now, by: 10)) { context in
                VStack(spacing: 0) {
                    ForEach(Array(host.peers.enumerated()), id: \.element.id) { index, peer in
                        if index > 0 {
                            BlockDivider(inset: 0)
                        }
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(peer.name)
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(Bauspiel.Palette.ink)
                                HStack(spacing: 6) {
                                    Text(peer.permissions.control ? "Полный доступ" : "Только просмотр")
                                    if let expiry = peer.expiresAt {
                                        Text("·")
                                        Text(peer.isAuthorized(at: context.date)
                                             ? "До \(expiry.formatted(date: .abbreviated, time: .shortened))"
                                             : "Истёк")
                                    }
                                }
                                .bauspiel(Bauspiel.Typography.meta)
                                .foregroundStyle(Bauspiel.Palette.grey)
                            }
                            Spacer()
                            Button { host.forget(peer.id) } label: {
                                LabelText("Отозвать")
                            }
                            .remoteQuietButton()
                        }
                        .padding(.vertical, 10)
                    }
                }
                .padding(.top, 8)
            }
        } label: {
            HStack(spacing: 8) {
                DoneSign(size: 15)
                LabelText("Разрешённые устройства (\(host.peers.count))")
                    .foregroundStyle(Bauspiel.Palette.ink)
            }
        }
        .contentBlock(padding: 14)
    }

    private func permissionRow(title: String, detail: String, granted: Bool, action: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            if granted {
                DoneSign(size: 18)
                    .frame(width: 24)
            } else {
                NeedsSign(size: 18)
                    .frame(width: 24)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Bauspiel.Palette.ink)
                Text(detail)
                    .bauspiel(Bauspiel.Typography.note)
                    .foregroundStyle(Bauspiel.Palette.grey)
            }
            Spacer()
            if granted {
                LabelText("Готово", role: Bauspiel.Typography.smallLabel)
                    .foregroundStyle(Bauspiel.Palette.grey)
            } else {
                Button(action: action) {
                    LabelText("Разрешить")
                }
                .remoteSoftButton()
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private func renameSheet(for computer: SavedComputer) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            LabelText("Название компьютера", role: Bauspiel.Typography.title)
                .foregroundStyle(Bauspiel.Palette.ink)
            FieldBlock(focused: true) {
                TextField("Например, Mac mini дома", text: $computerName)
                    .textFieldStyle(.plain)
                    .bauspiel(Bauspiel.Typography.body)
                    .onSubmit {
                        viewer.rename(computer.id, name: computerName)
                        editing = nil
                    }
            }
            HStack {
                Button { editing = nil } label: {
                    LabelText("Отмена")
                }
                .remoteQuietButton()
                Spacer()
                Button {
                    viewer.rename(computer.id, name: computerName)
                    editing = nil
                } label: {
                    LabelText("Сохранить")
                }
                .remotePrimaryButton()
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 360)
        .background(Bauspiel.Palette.page)
    }

    private var shareTitle: String {
        if host.suspended { return "На паузе" }
        if host.pending != nil { return "Запрос доступа" }
        if host.connectedName != nil { return "Подключено" }
        if host.reconnecting || (host.accessEnabled && !host.sharing) { return "Восстанавливаем" }
        if host.starting { return "Открываем" }
        if host.sharing { return host.registered ? "Доступ открыт" : "Подключаемся" }
        return "Этот Mac"
    }

    private var shareSubtitle: String {
        if host.suspended { return "Продолжим после разблокировки Mac." }
        if host.pending != nil || host.connectedName != nil { return "" }
        if host.sharing { return "Разрешённые устройства подключаются без подтверждения." }
        if host.accessEnabled { return "Соединение восстановится автоматически." }
        return "Откройте доступ, чтобы управлять этим Mac с других устройств."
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
        HStack(spacing: 12) {
            Button(action: onConnect) {
                HStack(spacing: 12) {
                    BlockIconBadge(symbol: "display", size: 32, inverted: hovering)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(computer.name)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Bauspiel.Palette.ink)
                            .lineLimit(1)
                            .help(computer.name)
                        Text(hovering ? "Подключиться" : "Доступ сохранён")
                            .bauspiel(Bauspiel.Typography.note)
                            .foregroundStyle(hovering ? Bauspiel.Palette.ink : Bauspiel.Palette.grey)
                    }

                    Spacer(minLength: 8)

                    BrandArrow()
                        .stroke(
                            hovering ? Bauspiel.Palette.ink : Bauspiel.Palette.grey,
                            style: StrokeStyle(lineWidth: 2, lineCap: .square, lineJoin: .miter)
                        )
                        .frame(width: 11, height: 11)
                        .offset(x: hovering && !reduceMotion ? 2 : 0, y: hovering && !reduceMotion ? -2 : 0)
                        .padding(.trailing, 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(RowPressStyle())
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
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Bauspiel.Palette.grey)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .frame(width: 28)
            .accessibilityLabel("Действия с компьютером «\(computer.name)»")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(hovering ? Bauspiel.Palette.soft2 : Color.clear)
        .overlay(alignment: .leading) {
            if hovering {
                Rectangle()
                    .fill(Bauspiel.Palette.ink)
                    .frame(width: Bauspiel.Line.selectionBar)
            }
        }
        .onHover { over in
            withAnimation(reduceMotion ? .none : Bauspiel.Motion.quick) {
                hovering = over
            }
        }
    }
}

private struct RowPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .offset(y: configuration.isPressed && !reduceMotion ? Bauspiel.Motion.flatTravel : 0)
            .animation(configuration.isPressed ? Bauspiel.Motion.press : Bauspiel.Motion.release, value: configuration.isPressed)
    }
}
