import SwiftUI

struct DeviceInspector: View {
    @Environment(AppModel.self) private var model
    let device: DiscoveredDevice?

    var body: some View {
        if let device {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    header(device)
                    section(String(localized: "Device")) {
                        row(String(localized: "IP Address"), device.ipString, mono: true)
                        row(String(localized: "MAC Address"), device.mac?.uppercased(), mono: true,
                            badge: device.macIsRandomized ? String(localized: "Private") : nil)
                        row(String(localized: "Manufacturer"), device.vendorDisplay.isEmpty ? nil : device.vendorDisplay)
                        row(String(localized: "Model"), device.model ?? device.upnpModel)
                        row(String(localized: "Type"), device.kind.label)
                        if let ttl = device.ttl { row("TTL", "\(ttl)") }
                        if let rtt = device.rtt, rtt > 0 { row(String(localized: "Response"), String(format: "%.0f ms", rtt * 1000)) }
                    }
                    section(String(localized: "Names")) {
                        row("mDNS", device.mdnsName)
                        row("DNS", device.dnsName)
                        row("NetBIOS", device.netbiosName)
                        row(String(localized: "Workgroup"), device.workgroup)
                        row("UPnP", device.upnpName)
                    }
                    if !device.openPorts.isEmpty {
                        section(String(localized: "Open Services (\(device.openPorts.count))")) {
                            ForEach(device.openPorts) { service in
                                HStack(alignment: .firstTextBaseline, spacing: 8) {
                                    Text(String(service.port))
                                        .font(.system(.callout, design: .monospaced).weight(.semibold))
                                        .frame(width: 48, alignment: .trailing)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(service.name).font(.callout)
                                        if let detail = service.detail {
                                            Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                                        }
                                    }
                                    Spacer(minLength: 4)
                                    if service.scheme != nil {
                                        Button(String(localized: "Open")) { model.open(service, on: device) }
                                            .controlSize(.small)
                                    }
                                }
                            }
                        }
                    }
                    if !device.bonjourServices.isEmpty {
                        section(String(localized: "Bonjour Services")) {
                            ForEach(device.bonjourServices, id: \.self) { service in
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(service.instance).font(.callout)
                                    Text("\(service.type) · \(String(service.port))").font(.caption.monospaced()).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    section(String(localized: "Note")) {
                        InspectorNoteEditor(device: device)
                    }
                    if !device.sources.isEmpty {
                        Text(String(localized: "Found via: \(device.sources.joined(separator: ", "))"))
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                }
                .padding(16)
            }
        } else {
            ContentUnavailableView(String(localized: "No Selection"), systemImage: "sidebar.right",
                                   description: Text(String(localized: "Select a device to see its details.")))
        }
    }

    private func header(_ device: DiscoveredDevice) -> some View {
        HStack(spacing: 14) {
            DeviceIcon(kind: device.kind, online: device.isOnline, size: 56)
            VStack(alignment: .leading, spacing: 3) {
                Text(device.displayName.isEmpty ? device.ipString : device.displayName)
                    .font(.title3.weight(.semibold))
                    .lineLimit(2)
                HStack(spacing: 5) {
                    Circle().fill(device.isOnline ? Color.green : Color.secondary).frame(width: 7, height: 7)
                    Text(device.isOnline ? String(localized: "Online") : String(localized: "Offline"))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    if !device.isOnline {
                        Text("· \(device.lastSeen.formatted(date: .abbreviated, time: .shortened))")
                            .font(.callout).foregroundStyle(.tertiary)
                    }
                }
            }
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title.uppercased())
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
                .tracking(0.6)
            VStack(alignment: .leading, spacing: 6) { content() }
        }
    }

    @ViewBuilder
    private func row(_ label: String, _ value: String?, mono: Bool = false, badge: String? = nil) -> some View {
        if let value, !value.isEmpty {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(label)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(width: 92, alignment: .leading)
                Text(value)
                    .font(mono ? .system(.callout, design: .monospaced) : .callout)
                    .textSelection(.enabled)
                    .lineLimit(3)
                if let badge {
                    Text(badge).font(.caption2.weight(.semibold))
                        .padding(.horizontal, 5).padding(.vertical, 1)
                        .background(Capsule().fill(Color.secondary.opacity(0.15)))
                }
            }
        }
    }
}

private struct InspectorNoteEditor: View {
    @Environment(AppModel.self) private var model
    let device: DiscoveredDevice
    @State private var text = ""

    var body: some View {
        TextEditor(text: $text)
            .font(.callout)
            .scrollContentBackground(.hidden)
            .padding(6)
            .frame(minHeight: 70)
            .background(RoundedRectangle(cornerRadius: 7).fill(Color(nsColor: .textBackgroundColor)))
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Color.secondary.opacity(0.25)))
            .onAppear { text = model.note(for: device) }
            .onChange(of: device.noteKey) { text = model.note(for: device) }
            .onChange(of: text) { _, newValue in model.setNote(newValue, for: device) }
    }
}
