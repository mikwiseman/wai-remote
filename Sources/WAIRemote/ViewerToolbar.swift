import AppKit
import Combine
import SwiftUI

/// Minimal native unified toolbar: macOS 26+ renders every item in system Liquid Glass.
@MainActor
final class ViewerToolbar: NSObject, NSToolbarDelegate, NSMenuDelegate {
    private let model: MacViewerModel
    private weak var window: NSWindow?
    private let toolbar = NSToolbar(identifier: "remoteViewer")
    private var observation: AnyCancellable?
    private var qualityPopover: NSPopover?
    private weak var zoomButton: NSButton?
    private let actionsMenu = NSMenu()

    private static let actions = NSToolbarItem.Identifier("remoteActions")
    private static let zoom = NSToolbarItem.Identifier("viewportZoom")
    private static let disconnect = NSToolbarItem.Identifier("disconnect")

    init(model: MacViewerModel, window: NSWindow) {
        self.model = model; self.window = window
        super.init()
        actionsMenu.delegate = self
        actionsMenu.autoenablesItems = false
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        toolbar.allowsUserCustomization = false
        window.toolbar = toolbar
        window.toolbarStyle = .unified
        window.titlebarSeparatorStyle = .none
        observation = model.objectWillChange.receive(on: RunLoop.main).sink { [weak self] in self?.refresh() }
        refresh()
    }

    private func refresh() {
        var items: [NSToolbarItem.Identifier] = [.flexibleSpace]
        if model.connected, model.viewportZoom > 1.01 {
            items.append(Self.zoom)
        }
        if model.connected {
            items.append(Self.actions)
        }
        if model.connected || model.connecting || model.connectionBusy {
            items.append(Self.disconnect)
        }
        if toolbar.itemIdentifiers != items { toolbar.itemIdentifiers = items }

        let subtitle = !model.connected ? ""
            : model.connectionInterrupted ? "Соединение прервано"
            : model.mode == .paused ? "Пауза на Mac"
            : model.session.state?.permissions.control != true ? "Только просмотр"
            : model.session.state?.surface.id.hasPrefix("window:") == true ? "Отдельное окно"
            : model.hostIndependentPointer ? "Независимая мышь"
            : ""
        if window?.subtitle != subtitle { window?.subtitle = subtitle }

        if model.quality == nil {
            qualityPopover?.performClose(nil)
        }

        if model.viewportZoom > 1.01, let button = zoomButton {
            let pct = "\(Int((model.viewportZoom * 100).rounded()))%"
            if button.title != pct {
                button.title = pct
                button.sizeToFit()
            }
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let control = model.canControl

        func addAction(_ title: String, symbol: String, hint: String = "", selector: Selector, represented: Any? = nil, enabled: Bool = true, checked: Bool = false) {
            let item = NSMenuItem(title: hint.isEmpty ? title : "\(title)  (\(hint))", action: selector, keyEquivalent: "")
            item.target = self
            item.representedObject = represented
            item.isEnabled = enabled
            item.state = checked ? .on : .off
            item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
            menu.addItem(item)
        }

        if model.session.state?.permissions.control == true {
            addAction("Spotlight", symbol: "magnifyingglass", hint: "⌃⌥Space", selector: #selector(runSystemAction(_:)), represented: "spotlight", enabled: control)
            addAction("Показать / скрыть Dock", symbol: "dock.rectangle", hint: "⌃⌥D", selector: #selector(runSystemAction(_:)), represented: "dock", enabled: control)
            addAction("Mission Control", symbol: "rectangle.3.group", hint: "⌃⌥↑", selector: #selector(runSystemAction(_:)), represented: "missionControl", enabled: control)
            addAction("Предыдущее приложение", symbol: "macwindow.on.rectangle", selector: #selector(runSystemAction(_:)), represented: "appSwitcher", enabled: control)
            addAction("Пространство влево", symbol: "arrow.left.square", hint: "⌃⌥←", selector: #selector(runSystemAction(_:)), represented: "spaceLeft", enabled: control)
            addAction("Пространство вправо", symbol: "arrow.right.square", hint: "⌃⌥→", selector: #selector(runSystemAction(_:)), represented: "spaceRight", enabled: control)
        }

        if model.displays.count > 1 {
            menu.addItem(.separator())
            for (index, display) in model.displays.enumerated() {
                let label = display.name.isEmpty ? "Монитор \(index + 1)" : display.name
                let current = model.currentDisplayID == display.id
                addAction(label, symbol: "display", selector: #selector(selectDisplay(_:)), represented: display.id, enabled: control, checked: current)
            }
        }

        if model.canSwitchPointerMode {
            menu.addItem(.separator())
            addAction("Независимая мышь", symbol: "cursorarrow.motionlines", selector: #selector(togglePointerMode), enabled: control, checked: model.hostIndependentPointer)
        }

        if model.session.state?.permissions.annotate == true {
            menu.addItem(.separator())
            let drawing = model.mode == .draw
            addAction(drawing ? "Закончить рисование" : "Рисовать поверх экрана",
                      symbol: drawing ? "cursorarrow" : "pencil.tip",
                      selector: #selector(toggleDrawing),
                      enabled: model.mode != .paused && !model.session.invalidated,
                      checked: drawing)
        }

        menu.addItem(.separator())
        let qualityLabel = model.quality.map { "Качество: \($0.shortLabel)" } ?? "Качество потока…"
        addAction(qualityLabel, symbol: "waveform.path.ecg", selector: #selector(showQualityPopover), enabled: model.connected)
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { [.flexibleSpace] }
    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.flexibleSpace, Self.zoom, Self.actions, Self.disconnect]
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier identifier: NSToolbarItem.Identifier, willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        if identifier == Self.actions {
            let item = NSMenuToolbarItem(itemIdentifier: identifier)
            item.label = "Действия"
            item.paletteLabel = "Действия на Mac"
            item.toolTip = "Spotlight, Dock, мониторы и режим мыши"
            item.image = NSImage(systemSymbolName: "command", accessibilityDescription: "Действия на Mac")
            item.showsIndicator = false
            item.menu = actionsMenu
            return item
        }
        if identifier == Self.zoom {
            let item = NSToolbarItem(itemIdentifier: identifier)
            let button = NSButton(title: "\(Int((model.viewportZoom * 100).rounded()))%", target: self, action: #selector(resetZoom))
            button.bezelStyle = .toolbar
            button.image = NSImage(systemSymbolName: "arrow.down.right.and.arrow.up.left", accessibilityDescription: "Вписать экран")
            button.imagePosition = .imageLeading
            button.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
            button.toolTip = "Вернуть масштаб 100%"
            zoomButton = button
            item.view = button
            item.label = "Масштаб"
            item.paletteLabel = "Вписать экран"
            return item
        }
        if identifier == Self.disconnect {
            let item = NSToolbarItem(itemIdentifier: identifier)
            item.label = "Отключиться"
            item.paletteLabel = "Отключиться"
            item.toolTip = "Отключиться"
            item.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: "Отключиться")
            item.target = self
            item.action = #selector(disconnect)
            item.isBordered = true
            item.autovalidates = false
            return item
        }
        return nil
    }

    @objc private func runSystemAction(_ sender: NSMenuItem) {
        guard let action = sender.representedObject as? String else { return }
        model.systemAction(action)
    }
    @objc private func selectDisplay(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        model.switchDisplay(id)
    }
    @objc private func togglePointerMode() {
        model.setHostIndependentPointer(!model.hostIndependentPointer)
    }
    @objc private func toggleDrawing() {
        model.changeMode(model.mode == .draw ? .control : .draw)
    }
    @objc private func resetZoom() { model.resetZoom() }
    @objc private func disconnect() { model.disconnect() }

    @objc private func showQualityPopover() {
        if let popover = qualityPopover, popover.isShown {
            popover.performClose(nil)
            return
        }
        guard let contentView = window?.contentView else { return }
        let popover = NSPopover()
        popover.behavior = .transient
        popover.contentViewController = NSHostingController(rootView: ConnectionQualityPopover(model: model))
        let anchor = NSRect(x: contentView.bounds.maxX - 48, y: contentView.bounds.maxY - 4, width: 1, height: 1)
        popover.show(relativeTo: anchor, of: contentView, preferredEdge: .minY)
        qualityPopover = popover
    }
}

private struct ConnectionQualityPopover: View {
    @ObservedObject var model: MacViewerModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                LiveSign(color: model.quality?.direct == true ? Bauspiel.Palette.green : Bauspiel.Palette.blue, size: 8)
                LabelText("Качество потока", role: Bauspiel.Typography.heading)
                    .foregroundStyle(Bauspiel.Palette.ink)
            }
            if let q = model.quality {
                VStack(spacing: 7) {
                    metric("Разрешение", value: "\(q.width) × \(q.height)")
                    metric("Частота", value: "\(q.fps) кадр/с")
                    if let rtt = q.rttMs {
                        metric("Задержка", value: "\(rtt) мс")
                    }
                    metric("Маршрут", value: q.routeLabel)
                    metric("Кодек", value: q.codec)
                }
            } else {
                HStack(spacing: 8) {
                    WorkingDots(dotSize: 5)
                    Text("Собираем статистику…")
                        .bauspiel(Bauspiel.Typography.note)
                        .foregroundStyle(Bauspiel.Palette.grey)
                }
            }
        }
        .padding(16)
        .frame(width: 248)
        .background(Bauspiel.Palette.page)
    }

    private func metric(_ title: String, value: String) -> some View {
        HStack {
            Text(title)
                .bauspiel(Bauspiel.Typography.note)
                .foregroundStyle(Bauspiel.Palette.grey)
            Spacer()
            Text(value)
                .bauspiel(Bauspiel.Typography.meta)
                .foregroundStyle(Bauspiel.Palette.ink)
        }
    }
}
