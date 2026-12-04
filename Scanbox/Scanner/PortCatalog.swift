import Foundation

/// How an open service can be opened from the UI.
enum LinkScheme: String, Codable, Hashable, Sendable {
    case http, https, ssh, telnet, ftp, smb, afp, vnc, rdp, rtsp

    func url(host: String, port: UInt16, defaultPort: UInt16) -> URL? {
        let portSuffix = port == defaultPort ? "" : ":\(port)"
        switch self {
        default:
            return URL(string: "\(rawValue)://\(host)\(portSuffix)")
        }
    }

    var defaultPort: UInt16 {
        switch self {
        case .http: 80
        case .https: 443
        case .ssh: 22
        case .telnet: 23
        case .ftp: 21
        case .smb: 445
        case .afp: 548
        case .vnc: 5900
        case .rdp: 3389
        case .rtsp: 554
        }
    }

    var isWeb: Bool { self == .http || self == .https }
}

struct KnownPort: Sendable {
    let port: UInt16
    let name: String
    let scheme: LinkScheme?

    init(_ port: UInt16, _ name: String, _ scheme: LinkScheme? = nil) {
        self.port = port
        self.name = name
        self.scheme = scheme
    }
}

/// Well-known TCP service ports used by the normal scan.
enum PortCatalog {
    static let known: [KnownPort] = [
        KnownPort(7, "Echo"),
        KnownPort(20, "FTP-Data"),
        KnownPort(21, "FTP", .ftp),
        KnownPort(22, "SSH", .ssh),
        KnownPort(23, "Telnet", .telnet),
        KnownPort(25, "SMTP"),
        KnownPort(37, "Time"),
        KnownPort(43, "WHOIS"),
        KnownPort(49, "TACACS"),
        KnownPort(53, "DNS"),
        KnownPort(70, "Gopher"),
        KnownPort(79, "Finger"),
        KnownPort(80, "HTTP", .http),
        KnownPort(81, "HTTP", .http),
        KnownPort(82, "HTTP", .http),
        KnownPort(88, "Kerberos"),
        KnownPort(102, "Siemens S7"),
        KnownPort(106, "POP3PW"),
        KnownPort(110, "POP3"),
        KnownPort(111, "RPCbind"),
        KnownPort(113, "Ident"),
        KnownPort(119, "NNTP"),
        KnownPort(135, "MS-RPC"),
        KnownPort(139, "NetBIOS"),
        KnownPort(143, "IMAP"),
        KnownPort(179, "BGP"),
        KnownPort(199, "SMUX"),
        KnownPort(389, "LDAP"),
        KnownPort(427, "SLP"),
        KnownPort(443, "HTTPS", .https),
        KnownPort(444, "SNPP"),
        KnownPort(445, "SMB", .smb),
        KnownPort(465, "SMTPS"),
        KnownPort(500, "IKE"),
        KnownPort(502, "Modbus"),
        KnownPort(512, "rexec"),
        KnownPort(513, "rlogin"),
        KnownPort(514, "rsh"),
        KnownPort(515, "LPD (Printer)"),
        KnownPort(543, "Kerberos Login"),
        KnownPort(544, "Kerberos Shell"),
        KnownPort(548, "AFP", .afp),
        KnownPort(554, "RTSP", .rtsp),
        KnownPort(587, "SMTP Submission"),
        KnownPort(593, "RPC over HTTP"),
        KnownPort(631, "IPP (Printer)", .http),
        KnownPort(636, "LDAPS"),
        KnownPort(646, "LDP"),
        KnownPort(873, "rsync"),
        KnownPort(902, "VMware"),
        KnownPort(990, "FTPS"),
        KnownPort(993, "IMAPS"),
        KnownPort(995, "POP3S"),
        KnownPort(1025, "MS-RPC"),
        KnownPort(1080, "SOCKS"),
        KnownPort(1194, "OpenVPN"),
        KnownPort(1352, "Lotus Notes"),
        KnownPort(1400, "Sonos", .http),
        KnownPort(1433, "MS SQL"),
        KnownPort(1521, "Oracle DB"),
        KnownPort(1701, "L2TP"),
        KnownPort(1723, "PPTP"),
        KnownPort(1883, "MQTT"),
        KnownPort(1900, "UPnP"),
        KnownPort(2000, "Cisco SCCP"),
        KnownPort(2049, "NFS"),
        KnownPort(2082, "cPanel", .http),
        KnownPort(2083, "cPanel", .https),
        KnownPort(2121, "FTP", .ftp),
        KnownPort(2181, "ZooKeeper"),
        KnownPort(2222, "SSH", .ssh),
        KnownPort(2375, "Docker"),
        KnownPort(2376, "Docker TLS"),
        KnownPort(2379, "etcd"),
        KnownPort(2869, "UPnP (SSDP)"),
        KnownPort(3000, "HTTP", .http),
        KnownPort(3001, "HTTP", .http),
        KnownPort(3128, "Squid Proxy"),
        KnownPort(3260, "iSCSI"),
        KnownPort(3268, "LDAP GC"),
        KnownPort(3306, "MySQL"),
        KnownPort(3389, "RDP", .rdp),
        KnownPort(3478, "STUN"),
        KnownPort(3483, "Squeezebox"),
        KnownPort(3689, "DAAP (iTunes)"),
        KnownPort(3690, "SVN"),
        KnownPort(4000, "HTTP", .http),
        KnownPort(4070, "Spotify"),
        KnownPort(4369, "Erlang EPMD"),
        KnownPort(4443, "HTTPS", .https),
        KnownPort(4840, "OPC UA"),
        KnownPort(4848, "GlassFish", .http),
        KnownPort(5000, "HTTP / UPnP", .http),
        KnownPort(5001, "HTTPS (Synology)", .https),
        KnownPort(5004, "RTP"),
        KnownPort(5060, "SIP"),
        KnownPort(5061, "SIP TLS"),
        KnownPort(5222, "XMPP"),
        KnownPort(5269, "XMPP Server"),
        KnownPort(5357, "WSD"),
        KnownPort(5432, "PostgreSQL"),
        KnownPort(5555, "Android ADB"),
        KnownPort(5601, "Kibana", .http),
        KnownPort(5672, "AMQP"),
        KnownPort(5800, "VNC HTTP", .http),
        KnownPort(5900, "VNC", .vnc),
        KnownPort(5901, "VNC", .vnc),
        KnownPort(5938, "TeamViewer"),
        KnownPort(5984, "CouchDB", .http),
        KnownPort(5985, "WinRM"),
        KnownPort(5986, "WinRM HTTPS"),
        KnownPort(6000, "X11"),
        KnownPort(6379, "Redis"),
        KnownPort(6443, "Kubernetes API", .https),
        KnownPort(6466, "Android TV Remote"),
        KnownPort(6467, "Android TV Pairing"),
        KnownPort(6667, "IRC"),
        KnownPort(7000, "AirPlay"),
        KnownPort(7001, "WebLogic", .http),
        KnownPort(7070, "RealServer / AnyDesk"),
        KnownPort(7100, "AirPlay Mirroring"),
        KnownPort(7443, "HTTPS", .https),
        KnownPort(7547, "TR-069 (CWMP)"),
        KnownPort(8000, "HTTP", .http),
        KnownPort(8001, "HTTP", .http),
        KnownPort(8002, "HTTPS (Samsung TV)", .https),
        KnownPort(8008, "HTTP (Cast)", .http),
        KnownPort(8009, "Google Cast"),
        KnownPort(8010, "HTTP", .http),
        KnownPort(8060, "Roku ECP", .http),
        KnownPort(8080, "HTTP Proxy", .http),
        KnownPort(8081, "HTTP", .http),
        KnownPort(8082, "HTTP", .http),
        KnownPort(8083, "HTTP", .http),
        KnownPort(8086, "InfluxDB", .http),
        KnownPort(8088, "HTTP", .http),
        KnownPort(8090, "HTTP", .http),
        KnownPort(8096, "Jellyfin / Emby", .http),
        KnownPort(8123, "Home Assistant", .http),
        KnownPort(8181, "HTTP", .http),
        KnownPort(8200, "DLNA"),
        KnownPort(8291, "MikroTik Winbox"),
        KnownPort(8384, "Syncthing", .http),
        KnownPort(8443, "HTTPS", .https),
        KnownPort(8444, "HTTPS", .https),
        KnownPort(8554, "RTSP", .rtsp),
        KnownPort(8728, "MikroTik API"),
        KnownPort(8729, "MikroTik API TLS"),
        KnownPort(8834, "Nessus", .https),
        KnownPort(8843, "HTTPS (UniFi)", .https),
        KnownPort(8880, "HTTP", .http),
        KnownPort(8883, "MQTT TLS"),
        KnownPort(8888, "HTTP", .http),
        KnownPort(8889, "HTTP", .http),
        KnownPort(9000, "HTTP", .http),
        KnownPort(9001, "HTTP", .http),
        KnownPort(9042, "Cassandra"),
        KnownPort(9080, "HTTP", .http),
        KnownPort(9090, "HTTP (Cockpit/Prometheus)", .http),
        KnownPort(9091, "Transmission", .http),
        KnownPort(9100, "JetDirect (Printer)"),
        KnownPort(9200, "Elasticsearch", .http),
        KnownPort(9300, "Elasticsearch Node"),
        KnownPort(9418, "Git"),
        KnownPort(9443, "HTTPS", .https),
        KnownPort(9981, "TVHeadend", .http),
        KnownPort(9999, "HTTP", .http),
        KnownPort(10000, "Webmin", .https),
        KnownPort(10001, "Ubiquiti Discovery"),
        KnownPort(10243, "WMP Network Sharing"),
        KnownPort(11211, "Memcached"),
        KnownPort(15672, "RabbitMQ", .http),
        KnownPort(17500, "Dropbox LAN Sync"),
        KnownPort(20000, "DNP3"),
        KnownPort(25565, "Minecraft"),
        KnownPort(27017, "MongoDB"),
        KnownPort(32400, "Plex", .http),
        KnownPort(34567, "DVR (XMEye)"),
        KnownPort(37777, "Dahua DVR"),
        KnownPort(44818, "EtherNet/IP"),
        KnownPort(49152, "UPnP"),
        KnownPort(49153, "UPnP"),
        KnownPort(50000, "SAP / HTTP"),
        KnownPort(55443, "HTTPS", .https),
        KnownPort(62078, "Apple iPhone Sync")
    ]

    private static let byPort: [UInt16: KnownPort] = Dictionary(known.map { ($0.port, $0) }, uniquingKeysWith: { a, _ in a })

    static var normalPorts: [UInt16] { known.map(\.port) }

    static func info(for port: UInt16) -> KnownPort? { byPort[port] }

    static func name(for port: UInt16) -> String { byPort[port]?.name ?? "TCP \(port)" }

    /// Small set used during discovery to detect hosts that drop ICMP.
    static let discoveryPorts: [UInt16] = [80, 443, 22, 445, 139, 62078, 8080, 3389, 554, 5000]
    static let discoveryPortsLarge: [UInt16] = [80, 443, 445]
}
