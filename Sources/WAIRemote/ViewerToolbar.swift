import AppKit
import Combine
import SwiftUI

/// Standard toolbar items inherit macOS materials, contrast and accessibility.
@MainActor
final class ViewerToolbar: NSObject, NSToolbarDelegate {
    private let model: MacViewerModel
    private weak var window: NSWindow?
    private let toolbar = NSToolbar(identifier: "remoteViewer")
    private var observation: AnyCancellable?
    private var qualityPopover: NSPopover?
    private weak var qualityButton: NSButton?
    private weak var zoomButton: NSButton?

    private static let quality = NSToolbarItem.Identifier("connectionQuality")
    private static let zoom = NSToolbarItem.Identifier("viewportZoom")
    private static let draw = NSToolbarItem.Identifier("draw")
    private static let undo = NSToolbarItem.Identifier("undoInk")
    private static let disconnect = NSToolbarItem.Identifier("disconnect")

    init(model: MacViewerModel, window: NSWindow) {
        self.model = model; self.window = window
        super.init()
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
        if model.connected, model.quality != nil {
            items.append(Self.quality)
        }
        if model.connected, model.viewportZoom > 1.01 {
            items.append(Self.zoom)
        }
        if model.connected, model.session.state?.permissions.annotate == true {
            items.append(Self.draw)
            if model.mode == .draw { items.append(Self.undo) }
            items.append(.space)
        }
        if model.connected || model.connecting { items.append(Self.disconnect) }
        if toolbar.itemIdentifiers != items { toolbar.itemIdentifiers = items }

        let subtitle = !model.connected ? ""
            : model.connectionInterrupted ? "Соединение прервано"
            : model.mode == .paused ? "Управление приостановлено"
            : model.session.state?.permissions.control != true ? "Только просмотр"
            : model.session.state?.surface.id.hasPrefix("window:") == true ? "Отдельное окно"
            : ""
        if window?.subtitle != subtitle { window?.subtitle = subtitle }

        if let quality = model.quality, let button = qualityButton {
            let label = quality.shortLabel
            if button.title != label {
                button.title = label
                button.sizeToFit()
            }
            let tint: NSColor = (quality.rttMs ?? 0) > 120 ? .systemOrange : NSColor(red: 0.16, green: 0.62, blue: 0.44, alpha: 1)
            button.contentTintColor = tint
        } else if model.quality == nil {
            qualityPopover?.performClose(nil)
        }

        if model.viewportZoom > 1.01, let button = zoomButton {
            let pct = "\(Int((model.viewportZoom * 100).rounded()))%"
            if button.title != pct {
                button.title = pct
                button.sizeToFit()
            }
        }

        for item in toolbar.items where item.itemIdentifier == Self.draw {
            let drawing = model.mode == .draw
            let title = drawing
                ? (model.session.state?.permissions.control == true ? "Завершить рисование" : "Вернуться к просмотру")
                : "Рисовать"
            if item.label != title {
                item.label = title; item.toolTip = title
                item.image = NSImage(systemSymbolName: drawing ? (model.session.state?.permissions.control == true ? "cursorarrow" : "eye") : "pencil.tip", accessibilityDescription: title)
            }
            item.isEnabled = model.mode != .paused && !model.session.invalidated
        }
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { [.flexibleSpace] }
    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.flexibleSpace, Self.quality, Self.zoom, Self.draw, Self.undo, .space, Self.disconnect]
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier identifier: NSToolbarItem.Identifier, willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        if identifier == Self.quality {
            let item = NSToolbarItem(itemIdentifier: identifier)
            let button = NSButton(title: model.quality?.shortLabel ?? "HD", target: self, action: #selector(toggleQualityPopover(_:)))
            button.bezelStyle = .toolbar
            button.image = NSImage(systemSymbolName: "dot.radiowaves.left.and.right", accessibilityDescription: "Качество соединения")
            button.imagePosition = .imageLeading
            button.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
            button.toolTip = "Качество видео и задержка"
            qualityButton = button
            item.view = button
            item.label = "Качество"
            item.paletteLabel = "Качество соединения"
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

        let item = NSToolbarItem(itemIdentifier: identifier)
        let title: String, symbol: String, action: Selector
        switch identifier {
        case Self.draw: title = "Рисовать"; symbol = "pencil.tip"; action = #selector(toggleDrawing)
        case Self.undo: title = "Отменить рисунок"; symbol = "arrow.uturn.backward"; action = #selector(undoDrawing)
        case Self.disconnect: title = "Отключиться"; symbol = "xmark"; action = #selector(disconnect)
        default: return nil
        }
        item.label = title; item.paletteLabel = title; item.toolTip = title
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
        item.target = self; item.action = action; item.isBordered = true
        item.autovalidates = false
        return item
    }

    @objc private func toggleQualityPopover(_ sender: NSButton) {
        if let popover = qualityPopover, popover.isShown {
            popover.performClose(sender)
            return
        }
        let popover = NSPopover()
        popover.behavior = .transient
        popover.contentViewController = NSHostingController(rootView: ConnectionQualityPopover(model: model))
        popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .maxY)
        qualityPopover = popover
    }

    @objc private func resetZoom() { model.resetZoom() }
    @objc private func toggleDrawing() { model.changeMode(model.mode == .draw ? .control : .draw) }
    @objc private func undoDrawing() { model.editInk("undo") }
    @objc private func disconnect() { model.disconnect() }
}

private struct ConnectionQualityPopover: View {
    @ObservedObject var model: MacViewerModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "waveform.path.ecg")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Brand.accent)
                Text("Качество потока")
                    .font(.system(size: 13, weight: .semibold))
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
                Text("Собираем статистику…")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .frame(width: 244)
    }

    private func metric(_ title: String, value: String) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.system(size: 12, weight: .medium).monospacedDigit())
        }
    }
}
