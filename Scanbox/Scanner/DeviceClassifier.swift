import Foundation

/// Combines vendor, Bonjour, UPnP, open ports, hostnames and TTL into a device type guess.
enum DeviceClassifier {
    static func classify(_ device: DiscoveredDevice) -> DeviceKind {
        var score: [DeviceKind: Int] = [:]
        func add(_ kind: DeviceKind, _ points: Int) { score[kind, default: 0] += points }

        if device.isGateway { add(.router, 60) }

        // 1. Model strings (Bonjour device-info / TXT records) are the strongest signal.
        if let model = device.model?.lowercased() {
            if model.contains("iphone") || model.contains("pixel") || model.contains("galaxy s") { add(.phone, 80) }
            else if model.contains("ipad") { add(.tablet, 80) }
            else if model.contains("macbook") { add(.laptop, 80) }
            else if model.hasPrefix("imac") || model.contains("macmini") || model.contains("macpro") || model.contains("mac studio") || model.hasPrefix("mac") { add(.desktop, 50) }
            else if model.contains("appletv") || model.contains("chromecast") || model.contains("tv") || model.contains("shield") { add(.tv, 70) }
            else if model.contains("audioaccessory") || model.contains("homepod") || model.contains("sonos") || model.contains("speaker") || model.contains("nest") { add(.iot, 60) }
            else if model.contains("watch") { add(.phone, 40) }
            else if model.contains("laserjet") || model.contains("officejet") || model.contains("deskjet") || model.contains("printer") || model.contains("mfc") || model.contains("ecotank") || model.contains("pixma") { add(.printer, 70) }
        }

        // 2. Bonjour service types.
        let types = Set(device.bonjourServices.map(\.type))
        if types.contains(where: { ["_ipp._tcp", "_ipps._tcp", "_printer._tcp", "_pdl-datastream._tcp", "_uscan._tcp", "_scanner._tcp"].contains($0) }) { add(.printer, 50) }
        if types.contains("_googlecast._tcp") || types.contains("_androidtvremote2._tcp") || types.contains("_mediaremotetv._tcp") || types.contains("_viziocast._tcp") || types.contains("_amzn-wplay._tcp") { add(.tv, 45) }
        if types.contains("_airplay._tcp") && !types.contains("_companion-link._tcp") { add(.tv, 20) }
        if types.contains("_hap._tcp") || types.contains("_hap._udp") || types.contains("_matter._tcp") || types.contains("_hue._tcp") || types.contains("_esphomelib._tcp") || types.contains("_miio._udp") { add(.iot, 45) }
        if types.contains("_sonos._tcp") || types.contains("_spotify-connect._tcp") { add(.iot, 25) }
        if types.contains("_apple-mobdev2._tcp") { add(.phone, 35) }
        if types.contains("_axis-video._tcp") || types.contains("_rtsp._tcp") { add(.camera, 40) }
        if types.contains("_adisk._tcp") || types.contains("_afpovertcp._tcp") { add(.nas, 15) }
        if types.contains("_rfb._tcp") || types.contains("_ssh._tcp") || types.contains("_smb._tcp") || types.contains("_workstation._tcp") { add(.desktop, 15) }
        if types.contains("_airport._tcp") { add(.router, 50) }

        // 3. UPnP device type / description.
        let upnp = [device.upnpDeviceType, device.upnpModel, device.upnpName, device.upnpManufacturer].compactMap { $0?.lowercased() }.joined(separator: " ")
        if !upnp.isEmpty {
            if upnp.contains("internetgatewaydevice") || upnp.contains("wanconnection") || upnp.contains("router") || upnp.contains("access point") { add(.router, 45) }
            if upnp.contains("mediarenderer") || upnp.contains(" tv") || upnp.contains("[tv]") || upnp.contains("television") || upnp.contains("bravia") || upnp.contains("webos") || upnp.contains("roku") { add(.tv, 40) }
            if upnp.contains("printer") { add(.printer, 40) }
            if upnp.contains("camera") || upnp.contains("ipc") || upnp.contains("nvr") || upnp.contains("dvr") { add(.camera, 40) }
            if upnp.contains("mediaserver") || upnp.contains("nas") || upnp.contains("diskstation") || upnp.contains("synology") { add(.nas, 35) }
            if upnp.contains("sonos") || upnp.contains("zoneplayer") { add(.iot, 40) }
        }

        // 4. Open ports.
        let ports = Set(device.openPorts.map(\.port))
        if ports.contains(62078) { add(.phone, 45) }
        if ports.contains(9100) || ports.contains(515) || ports.contains(631) { add(.printer, 35) }
        if ports.contains(3389) { add(.desktop, 30) }
        if ports.contains(135) && ports.contains(445) { add(.desktop, 25) }
        if ports.contains(554) || ports.contains(8554) || ports.contains(37777) || ports.contains(34567) { add(.camera, 30) }
        if ports.contains(8008) || ports.contains(8009) || ports.contains(8060) || ports.contains(8001) && ports.contains(8002) || ports.contains(6466) { add(.tv, 35) }
        if ports.contains(5000) && ports.contains(5001) { add(.nas, 20) }
        if ports.contains(8291) || ports.contains(8728) || ports.contains(7547) || (ports.contains(53) && (ports.contains(80) || ports.contains(443))) { add(.router, 30) }
        if ports.contains(1883) || ports.contains(8883) || ports.contains(8123) { add(.iot, 20) }
        if ports.contains(1400) { add(.iot, 25) }
        if ports.contains(5555) { add(.tv, 10) }
        if ports.contains(23) && (ports.contains(80) || ports.contains(443)) { add(.router, 20) }
        if ports.contains(22) && !ports.contains(62078) { add(.nas, 15); add(.desktop, 8) }
        if ports.count >= 3 && !ports.contains(62078) { add(.nas, 8) }

        // 5. Hostnames.
        let names = [device.mdnsName, device.netbiosName, device.dnsName, device.upnpName].compactMap { $0?.lowercased() }.joined(separator: " ")
        if !names.isEmpty {
            if names.contains("iphone") || names.contains("android") || names.contains("galaxy") || names.contains("pixel") || names.contains("redmi") || names.contains("oneplus") || names.contains("huawei-p") { add(.phone, 50) }
            if names.contains("ipad") || names.contains("tab-") || names.contains("-tab") { add(.tablet, 50) }
            if names.contains("macbook") || names.contains("laptop") || names.contains("notebook") || names.contains("thinkpad") { add(.laptop, 50) }
            if names.contains("imac") || names.contains("mac-mini") || names.contains("macmini") || names.contains("mac-studio") || names.contains("desktop") || names.contains("-pc") || names.hasPrefix("pc-") { add(.desktop, 40) }
            if names.contains("tv") || names.contains("bravia") || names.contains("webos") || names.contains("chromecast") || names.contains("roku") || names.contains("firestick") || names.contains("shield") { add(.tv, 40) }
            if names.contains("printer") || names.contains("epson") || names.contains("canon") || names.contains("brother") || names.contains("laserjet") || names.contains("hp") && names.contains("print") { add(.printer, 40) }
            if names.contains("cam") || names.contains("ipc") || names.contains("nvr") || names.contains("dvr") { add(.camera, 30) }
            if names.contains("nas") || names.contains("diskstation") || names.contains("synology") || names.contains("qnap") || names.contains("server") { add(.nas, 30) }
            if names.contains("router") || names.contains("gateway") || names.contains("modem") || names.contains("fritz") || names.contains("switch") || names.contains("-ap") || names.contains("unifi") { add(.router, 35) }
            if names.contains("esp") || names.contains("tasmota") || names.contains("shelly") || names.contains("sonoff") || names.contains("tuya") || names.contains("echo") || names.contains("homepod") || names.contains("hue") || names.contains("nest") { add(.iot, 35) }
        }

        // 6. Vendor (OUI).
        let vendor = (device.vendor ?? device.upnpManufacturer ?? "").lowercased()
        if !vendor.isEmpty {
            let table: [(DeviceKind, Int, [String])] = [
                (.camera, 35, ["hikvision", "dahua", "axis comm", "reolink", "uniview", "ezviz", "hanwha", "vivotek", "foscam", "amcrest", "wyze", "arlo", "zhejiang uniview", "tvt digital", "milesight"]),
                (.printer, 35, ["hewlett", "hp inc", "canon", "seiko epson", "epson", "brother", "kyocera", "xerox", "lexmark", "ricoh", "konica", "sharp", "oki electric", "zebra"]),
                (.nas, 35, ["synology", "qnap", "western digital", "buffalo", "asustor", "terramaster", "drobo", "netapp"]),
                (.router, 30, ["tp-link", "ubiquiti", "netgear", "cisco", "mikrotik", "routerboard", "zyxel", "avm", "linksys", "aruba", "ruckus", "juniper", "fortinet", "draytek", "sagemcom", "technicolor", "arcadyan", "airties", "zte", "tenda", "d-link", "huawei technologies", "keenetic", "cambium", "eero", "meraki", "sophos", "palo alto", "watchguard", "wireless-tek", "ip-com", "allied telesis", "hpe", "aruba networks", "extreme networks", "edgecore", "grandstream", "teltonika", "peplink"]),
                (.iot, 35, ["espressif", "tuya", "shelly", "allterco", "sonoff", "itead", "signify", "philips lighting", "nest labs", "ecobee", "amazon technologies", "sonos", "ring", "xiaomi communications", "lumi united", "silicon labs", "texas instruments", "nordic semi", "murata", "azurewave", "particle", "belkin", "lifx", "meross", "broadlink", "roborock", "ezviz", "irobot", "tado", "netatmo", "bosch"]),
                (.tv, 30, ["lg electronics", "sony", "tcl", "vizio", "hisense", "roku", "vestel", "skyworth", "funai", "panasonic", "sharp", "philips", "nvidia", "nintendo", "valve", "microsoft xbox", "arcelik", "beko"]),
                (.phone, 30, ["oneplus", "oppo", "vivo mobile", "motorola mobility", "nokia", "huawei device", "honor device", "realme", "fairphone", "htc", "zte mobile", "xiaomi"]),
                (.desktop, 20, ["dell", "lenovo", "micro-star", "asrock", "gigabyte", "intel corporate", "intel", "hon hai", "liteon", "pegatron", "quanta", "compal", "wistron", "fujitsu", "acer", "asustek", "realtek", "elitegroup", "super micro", "vmware", "parallels", "proxmox", "cloud network technology", "chicony", "universal global scientific", "rivet networks", "killer"]),
                (.iot, 20, ["raspberry pi"])
            ]
            for (kind, points, keywords) in table where keywords.contains(where: { vendor.contains($0) }) {
                add(kind, points)
            }
            if vendor.contains("samsung") { add(.phone, 12); add(.tv, 10) }
            if vendor.contains("apple") { add(.phone, 6); add(.laptop, 5) }
            if vendor.contains("google") { add(.tv, 10); add(.iot, 10); add(.phone, 5) }
        }

        // 7. Randomised MACs are almost always phones/tablets/laptops with "private Wi-Fi address".
        if device.macIsRandomized { add(.phone, 18); add(.laptop, 6) }

        // 8. TTL fingerprint: 128 → Windows, 255 → network gear.
        if let ttl = device.ttl {
            if ttl > 64 && ttl <= 128 { add(.desktop, 15) }
            if ttl > 128 { add(.router, 12) }
        }

        guard let best = score.max(by: { $0.value < $1.value }), best.value >= 10 else { return .unknown }
        // Disambiguate desktop vs laptop for Windows defaults.
        if best.key == .desktop, names.contains("laptop") { return .laptop }
        return best.key
    }
}
