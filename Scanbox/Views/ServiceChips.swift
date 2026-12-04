import SwiftUI

/// Simple wrapping layout for chips.
struct FlowLayout: Layout {
    var spacing: CGFloat = 4
    var lineSpacing: CGFloat = 4

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, lineHeight: CGFloat = 0, widest: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > maxWidth {
                y += lineHeight + lineSpacing
                x = 0
                lineHeight = 0
            }
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
            widest = max(widest, x - spacing)
        }
        return CGSize(width: min(widest, maxWidth), height: y + lineHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, lineHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX {
                y += lineHeight + lineSpacing
                x = bounds.minX
                lineHeight = 0
            }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
        }
    }
}

struct ServiceChip: View {
    let model: AppModel
    let service: ServiceEntry
    let device: DiscoveredDevice
    var compact = true
    @State private var hovering = false

    private var tint: Color {
        switch service.scheme {
        case .http, .https: .blue
        case .ssh, .telnet: .green
        case .rdp, .vnc: .purple
        case .smb, .afp, .ftp: .orange
        case .rtsp: .pink
        case nil: .gray
        }
    }

    private var symbol: String {
        switch service.scheme {
        case .http, .https: "globe"
        case .ssh, .telnet: "terminal"
        case .rdp, .vnc: "display"
        case .smb, .afp: "folder"
        case .ftp: "arrow.up.arrow.down"
        case .rtsp: "video"
        case nil: "circle.fill"
        }
    }

    private var label: String {
        guard let scheme = service.scheme else { return "\(service.name) \(service.port)" }
        let base = scheme == .https ? "HTTPS" : scheme == .http ? "HTTP" : service.name
        return service.port == scheme.defaultPort ? base : "\(base) :\(service.port)"
    }

    var body: some View {
        let linkable = service.scheme != nil
        Button {
            model.open(service, on: device)
        } label: {
            HStack(spacing: 3) {
                Image(systemName: symbol)
                    .font(.system(size: linkable ? 9 : 4, weight: .semibold))
                Text(label)
                    .font(.system(size: 10.5, weight: .medium, design: .rounded))
                    .underline(hovering && linkable)
                    .lineLimit(1)
                if !compact, let detail = service.detail {
                    Text(detail).font(.system(size: 10.5)).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 2.5)
            .foregroundStyle(linkable ? tint : Color.secondary)
            .background(Capsule().fill(tint.opacity(hovering ? 0.22 : 0.12)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0; if linkable { $0 ? NSCursor.pointingHand.push() : NSCursor.pop() } }
        .help(helpText)
    }

    private var helpText: String {
        var parts = ["\(service.name) — TCP \(service.port)"]
        if let detail = service.detail { parts.append(detail) }
        if let url = service.url(host: device.ipString) { parts.append(url.absoluteString) }
        return parts.joined(separator: "\n")
    }
}

/// Chips shown under the IP address: web links first, then other open services.
struct ServiceChipsRow: View {
    let model: AppModel
    let device: DiscoveredDevice
    var limit = 6

    var body: some View {
        let ordered = device.openPorts.sorted { lhs, rhs in
            let l = rank(lhs), r = rank(rhs)
            return l == r ? lhs.port < rhs.port : l < r
        }
        if !ordered.isEmpty {
            FlowLayout(spacing: 4, lineSpacing: 3) {
                ForEach(ordered.prefix(limit)) { ServiceChip(model: model, service: $0, device: device) }
                if ordered.count > limit {
                    Text("+\(ordered.count - limit)")
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6).padding(.vertical, 2.5)
                        .background(Capsule().fill(Color.gray.opacity(0.12)))
                        .help(ordered.dropFirst(limit).map { "\($0.name) \($0.port)" }.joined(separator: ", "))
                }
            }
        }
    }

    private func rank(_ service: ServiceEntry) -> Int {
        switch service.scheme {
        case .http, .https: 0
        case .some: 1
        case nil: 2
        }
    }
}
