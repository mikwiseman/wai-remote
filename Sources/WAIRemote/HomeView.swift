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
    @Namespace private var tabSelection
    @Namespace private var glassSpace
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
        reduceMotion ? .easeInOut(duration: 0.16) : animation
    }

    var body: some View {
        ZStack {
            RemoteBackdrop()

            VStack(spacing: 0) {
                topBar
                    .padding(.top, 26)
                    .padding(.bottom, 6)

                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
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
                    .padding(.top, 14)
                    .padding(.bottom, 28)
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .frame(minWidth: 560, maxWidth: .infinity, minHeight: 480, maxHeight: .infinity, alignment: .top)
        .tint(Brand.accent)
        .animation(motion(.spring(duration: 0.34, bounce: 0.16)), value: sharingTab)
        .animation(motion(.spring(duration: 0.32, bounce: 0.14)), value: addingComputer)
        .animation(motion(.smooth(duration: 0.25)), value: host.sharing)
        .animation(motion(.smooth(duration: 0.25)), value: host.pending?.id)
        .animation(motion(.smooth(duration: 0.25)), value: viewer.computers.map(\.id))
        .onAppear {
            if host.pending != nil || (viewer.computers.isEmpty && (host.starting || host.sharing || host.accessEnabled || host.permissionRequested)) {
                sharingTab = true
            }
            if reduceMotion {
                heroReached = true
            } else {
                withAnimation(.spring(duration: 0.55, bounce: 0.2).delay(0.05)) { heroReached = true }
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

    // MARK: - Top Liquid Glass Navigation

    private var topBar: some View {
        GlassGroup(spacing: 8) {
            HStack(spacing: 4) {
                tabButton("Подключиться", symbol: "display", sharing: false)
                tabButton("Этот Mac", symbol: "dot.radiowaves.left.and.right", sharing: true)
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
            .foregroundStyle(selected ? Brand.onAccent : .primary)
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

    // MARK: - Connect Tab

    private var connectContent: some View {
        VStack(alignment: .leading, spacing: 20) {
            if viewer.computers.isEmpty {
                emptyHero
                invitationComposer
            } else {
                HStack(alignment: .center) {
                    Text("Компьютеры")
                        .font(.system(size: 30, weight: .bold))
                        .tracking(-0.6)
                    Spacer()
                    Button {
                        withAnimation(motion(.spring(duration: 0.3, bounce: 0.16))) {
                            addingComputer.toggle()
                        }
                    } label: {
                        Label(addingComputer ? "Скрыть" : "Добавить", systemImage: addingComputer ? "xmark" : "plus")
                            .font(.system(size: 12.5, weight: .semibold))
                    }
                    .remoteSecondaryButton()
                    .accessibilityIdentifier("toggleAddComputer")
                }

                GlassGroup(spacing: 10) {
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
                }

                if addingComputer {
                    invitationComposer
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
        }
    }

    private var emptyHero: some View {
        VStack(alignment: .leading, spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Brand.forest)
                    .frame(width: 56, height: 56)
                BrandArrow()
                    .trim(from: 0, to: heroReached ? 1 : 0)
                    .stroke(Brand.mint, style: StrokeStyle(lineWidth: 5.5, lineCap: .round, lineJoin: .round))
                    .frame(width: 23, height: 23)
            }
            .accessibilityHidden(true)

            Text("Ваш Mac. Под рукой.")
                .font(.system(size: 32, weight: .bold))
                .tracking(-0.7)

            Text("Подключитесь один раз — потом достаточно одного нажатия.")
                .font(.system(size: 14.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 8)
    }

    private var invitationComposer: some View {
        GlassGroup(spacing: 10) {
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
                        .accessibilityLabel("Очистить")
                    }
                    Button(action: pasteInvitation) {
                        Image(systemName: "doc.on.clipboard")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.secondary)
                            .frame(width: 24, height: 24)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(viewer.connecting)
                    .help("Вставить из буфера обмена")
                    .accessibilityLabel("Вставить ссылку из буфера обмена")
                }
                .padding(.horizontal, 12)
                .frame(height: 36)
                .background(.primary.opacity(0.05), in: Capsule())

                Button {
                    scanningQR = true
                } label: {
                    Image(systemName: "qrcode.viewfinder")
                        .font(.system(size: 14, weight: .medium))
                }
                .remoteSecondaryButton()
                .disabled(viewer.connecting)
                .help("Сканировать QR-код")
                .accessibilityLabel("Подключиться по QR-коду")
                .accessibilityIdentifier("scanInvitationQR")

                Button("Подключиться", action: connectInvitation)
                    .remoteAccentButton()
                    .disabled(viewer.invitationDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || viewer.connecting)
            }
            .padding(12)
            .remoteCard(cornerRadius: 20)
        }
    }

    // MARK: - Share ("Этот Mac") Tab

    private var shareContent: some View {
        VStack(alignment: .leading, spacing: 16) {
            shareHeader

            if (!host.sharing || !host.isLab) && (!host.screenAllowed || !host.controlAllowed) {
                VStack(spacing: 10) {
                    permissionRow(
                        title: "Запись экрана",
                        detail: "Нужно, чтобы передавать экран.",
                        granted: host.screenAllowed,
                        action: host.requestScreen
                    )
                    permissionRow(
                        title: "Универсальный доступ",
                        detail: "Нужно для мыши, клавиатуры и Dock.",
                        granted: host.controlAllowed,
                        action: host.requestControl
                    )
                    if host.permissionRequested && !host.screenAllowed {
                        HStack {
                            Text("Перезапустите приложение после выдачи разрешения.")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button("Перезапустить") { host.restartForPermissions() }
                                .remoteSecondaryButton()
                        }
                        .padding(.horizontal, 4)
                    }
                }
            }

            if let pending = host.pending {
                pendingApprovalCard(pending)
            }

            if let notice = host.backgroundNotice {
                HStack(spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text(notice)
                        .font(.system(size: 12.5))
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .remoteCard(cornerRadius: 16)
            }

            if host.sharing {
                activeSharingBody
            } else if host.accessEnabled {
                HStack(spacing: 12) {
                    ProgressView().controlSize(.small)
                    Text(host.suspended ? "Доступ возобновится после разблокировки Mac." : "Восстанавливаем соединение…")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(18)
                .remoteCard(cornerRadius: 20)
            }

            if host.sharedWindowName == nil {
                pointerModeCard
            }

            if !host.peers.isEmpty {
                trustedPeersCard
            }
        }
    }

    private var shareHeader: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    if host.sharing || host.accessEnabled {
                        Circle()
                            .fill(host.suspended || !host.registered ? Color.orange : Brand.accent)
                            .frame(width: 8, height: 8)
                    }
                    Text(shareTitle)
                        .font(.system(size: 28, weight: .bold))
                        .tracking(-0.5)
                        .lineLimit(1)
                }
                if !shareSubtitle.isEmpty {
                    Text(shareSubtitle)
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Spacer(minLength: 8)

            if host.sharing || host.accessEnabled {
                Button("Закрыть", role: .destructive) { host.stop() }
                    .remoteSecondaryButton(destructive: true)
            } else {
                Button {
                    host.start(lab: false)
                } label: {
                    if host.starting {
                        ProgressView().controlSize(.small)
                    } else {
                        Text("Открыть доступ")
                    }
                }
                .remoteAccentButton()
                .controlSize(.large)
                .disabled(host.starting || !host.screenAllowed)
            }
        }
    }

    private func pendingApprovalCard(_ pending: PendingPeer) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: "person.crop.circle.badge.questionmark")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(Brand.mint)
                    .frame(width: 42, height: 42)
                    .background(Brand.forest, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(pending.offer.name) хочет подключиться")
                        .font(.system(size: 15, weight: .semibold))
                    Text("После одобрения это устройство сможет подключаться в один клик, пока вы не отзовёте доступ.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            HStack(spacing: 10) {
                Button("Отклонить") { host.reject() }
                    .remoteSecondaryButton()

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
                        .font(.system(size: 13, weight: .semibold))
                        .frame(width: 28, height: 28)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .help("Ограниченный доступ")
                .accessibilityLabel("Параметры доступа")

                Spacer()

                Button("Разрешить") {
                    host.approve(control: true, expiresAt: nil)
                }
                .remoteAccentButton()
                .disabled(!host.controlAllowed && !host.isLab)
            }
        }
        .padding(18)
        .remoteCard(cornerRadius: 22, highlighted: true)
    }

    @ViewBuilder
    private var activeSharingBody: some View {
        if let name = host.connectedName {
            HStack(spacing: 14) {
                Image(systemName: "display")
                    .font(.system(size: 19, weight: .medium))
                    .foregroundStyle(Brand.mint)
                    .frame(width: 44, height: 44)
                    .background(Brand.forest, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(name)
                        .font(.system(size: 15, weight: .semibold))
                    Text("Активная сессия")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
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
                            .font(.system(size: 13, weight: .semibold))
                            .frame(width: 28, height: 28)
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .help("Дополнительно")
                    .accessibilityLabel("Дополнительные действия")
                }

                Button("Отключить") {
                    host.disconnectViewer()
                }
                .remoteSecondaryButton(destructive: true)
            }
            .padding(16)
            .remoteCard(cornerRadius: 20, highlighted: true)
        } else if host.pending == nil && !host.invite.isEmpty {
            HStack(alignment: .center, spacing: 20) {
                InvitationCodeView(invitation: host.invite, size: 144)

                VStack(alignment: .leading, spacing: 10) {
                    Text("Подключить новое устройство")
                        .font(.system(size: 15.5, weight: .semibold))
                    Text("Отсканируйте QR или отправьте ссылку один раз — дальше подключение по кнопке.")
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    HStack(spacing: 8) {
                        Button {
                            host.copyInvite()
                            withAnimation(motion(.spring(duration: 0.25))) { copied = true }
                            DispatchQueue.main.asyncAfter(deadline: .now() + 2.4) {
                                withAnimation(motion(.smooth(duration: 0.2))) { copied = false }
                            }
                        } label: {
                            Label(copied ? "Скопировано" : "Скопировать ссылку",
                                  systemImage: copied ? "checkmark" : "doc.on.doc")
                        }
                        .remoteAccentButton()
                        .controlSize(.large)

                        Button {
                            host.newInvite()
                        } label: {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 13, weight: .medium))
                        }
                        .remoteSecondaryButton()
                        .controlSize(.large)
                        .help("Создать новую ссылку")
                        .accessibilityLabel("Создать новую ссылку")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(16)
            .remoteCard(cornerRadius: 22)
        } else if host.pending == nil && !host.starting {
            HStack {
                Text("Создайте приглашение для нового устройства.")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Создать ссылку") { host.newInvite() }
                    .remoteAccentButton()
            }
            .padding(16)
            .remoteCard(cornerRadius: 20)
        }
    }

    private var pointerModeCard: some View {
        HStack(spacing: 12) {
            Image(systemName: "cursorarrow.motionlines")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(Brand.accent)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text("Независимая мышь")
                    .font(.system(size: 13.5, weight: .semibold))
                Text(host.independentPointerPreferred
                     ? "Отдельный курсор гостя — ваша мышь остаётся на месте."
                     : "Выключена — полный доступ к Dock, меню и всем приложениям.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Toggle("Независимая мышь", isOn: $host.independentPointerPreferred)
                .toggleStyle(.switch)
                .labelsHidden()
                .accessibilityIdentifier("homeIndependentPointer")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        .remoteCard(cornerRadius: 18)
    }

    private var trustedPeersCard: some View {
        DisclosureGroup {
            TimelineView(.periodic(from: .now, by: 10)) { context in
                VStack(spacing: 10) {
                    ForEach(host.peers) { peer in
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(peer.name)
                                    .font(.system(size: 13, weight: .medium))
                                HStack(spacing: 6) {
                                    Text(peer.permissions.control ? "Полный доступ" : "Только просмотр")
                                    if let expiry = peer.expiresAt {
                                        Text("·")
                                        Text(peer.isAuthorized(at: context.date)
                                             ? "До \(expiry.formatted(date: .abbreviated, time: .shortened))"
                                             : "Истёк")
                                            .foregroundStyle(peer.isAuthorized(at: context.date) ? Color.secondary : Color.orange)
                                    }
                                }
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Отозвать", role: .destructive) { host.forget(peer.id) }
                                .remoteSecondaryButton(destructive: true)
                                .controlSize(.small)
                        }
                        if peer.id != host.peers.last?.id {
                            Divider().opacity(0.4)
                        }
                    }
                }
                .padding(.top, 10)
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
        HStack(spacing: 12) {
            Image(systemName: granted ? "checkmark.circle.fill" : "lock.open")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(granted ? Brand.accent : .orange)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .semibold))
                Text(detail).font(.system(size: 11.5)).foregroundStyle(.secondary)
            }
            Spacer()
            if granted {
                Text("Готово")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Brand.accent)
            } else {
                Button("Разрешить", action: action)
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
                    .remoteSecondaryButton()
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

    private var shareTitle: String {
        if host.suspended { return "На паузе" }
        if host.pending != nil { return "Запрос доступа" }
        if host.connectedName != nil { return "Подключено" }
        if host.reconnecting || (host.accessEnabled && !host.sharing) { return "Восстанавливаем" }
        if host.starting { return "Открываем…" }
        if host.sharing { return host.registered ? "Доступ открыт" : "Подключаемся…" }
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
        HStack(spacing: 14) {
            Button(action: onConnect) {
                HStack(spacing: 14) {
                    Image(systemName: "display")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(Brand.mint)
                        .frame(width: 42, height: 42)
                        .background(Brand.forest, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                    VStack(alignment: .leading, spacing: 2) {
                        Text(computer.name)
                            .font(.system(size: 14.5, weight: .semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .help(computer.name)
                        Text(hovering ? "Подключиться" : "Доступ сохранён")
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
        .remoteCard(cornerRadius: 18, highlighted: hovering, interactive: true)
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
