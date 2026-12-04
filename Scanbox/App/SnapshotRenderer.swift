import AppKit
import SwiftUI
import SwiftData

/// Diagnostics: renders the main window off-screen to a PNG (no Screen Recording permission needed).
/// `Scanbox --snapshot out.png [--target 192.168.1.0/24] [--dark] [--inspector] [--empty]`
@MainActor
enum SnapshotRenderer {
    static func run(output: String, target: String, dark: Bool, inspector: Bool, empty: Bool) {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        let model = AppModel()
        model.targetText = target
        model.showInspector = inspector
        let container = try! ModelContainer(for: ScanRecord.self, DeviceNote.self,
                                            configurations: ModelConfiguration(isStoredInMemoryOnly: true))

        func renderParts() {
            guard let device = model.liveDevices.first(where: { $0.kind == .printer }) ?? model.liveDevices.first else { exit(1) }
            let root = HStack(alignment: .top, spacing: 0) {
                SidebarView().frame(width: 240, height: 700)
                Divider()
                DeviceInspector(model: model, device: device).frame(width: 320, height: 700)
            }
            .environment(model)
            .modelContainer(container)
            .background(Color(nsColor: .windowBackgroundColor))
            .environment(\.colorScheme, dark ? .dark : .light)
            let window = NSWindow(contentRect: NSRect(x: -4000, y: -4000, width: 561, height: 700),
                                  styleMask: [.borderless], backing: .buffered, defer: false)
            window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            window.contentView = NSHostingView(rootView: root)
            window.orderFrontRegardless()
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
                guard let view = window.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { exit(1) }
                view.cacheDisplay(in: view.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: output))
                print("wrote \(output)")
                exit(0)
            }
        }

        func render() {
            if CommandLine.arguments.contains("--parts") { renderParts(); return }
            let root = ContentView()
                .environment(model)
                .modelContainer(container)
                .environment(\.colorScheme, dark ? .dark : .light)
            let window = NSWindow(contentRect: NSRect(x: -4000, y: -4000, width: 1280, height: 780),
                                  styleMask: [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView],
                                  backing: .buffered, defer: false)
            window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            window.contentView = NSHostingView(rootView: root)
            window.orderFrontRegardless()
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
                if inspector, let first = model.filteredDevices.first(where: { !$0.openPorts.isEmpty }) {
                    model.selectedDeviceIDs = [first.id]
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                    guard let view = window.contentView?.superview ?? window.contentView,
                          let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { exit(1) }
                    view.cacheDisplay(in: view.bounds, to: rep)
                    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: output))
                    print("wrote \(output)")
                    exit(0)
                }
            }
        }

        if empty {
            DispatchQueue.main.async { render() }
        } else {
            Task { @MainActor in
                let parsed = try TargetParser.parse(target)
                let engine = ScanEngine(targets: parsed.addresses, options: ScanOptions(mode: .normal))
                var devices: [DiscoveredDevice] = []
                for await snapshot in engine.run() { devices = snapshot.devices }
                model.liveDevices = devices
                model.liveTitle = target
                if let printer = devices.first(where: { $0.kind == .printer }) {
                    model.attach(container.mainContext)
                    model.setNote("Demo note", for: printer)
                    let record = ScanRecord(name: target, targets: target, mode: .normal, duration: 25, devices: devices)
                    container.mainContext.insert(record)
                    let older = ScanRecord(name: "Demo scan", targets: "10.0.0.0/24", mode: .arpOnly, duration: 4, devices: Array(devices.prefix(5)))
                    older.date = Date().addingTimeInterval(-86_400)
                    container.mainContext.insert(older)
                    try? container.mainContext.save()
                }
                render()
            }
        }
        app.run()
    }
}
