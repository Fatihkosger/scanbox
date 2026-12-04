import Foundation

struct HTTPInfo: Sendable, Equatable {
    var title: String?
    var server: String?
    var realm: String?
}

struct UPnPInfo: Sendable, Equatable {
    var friendlyName: String?
    var manufacturer: String?
    var modelName: String?
    var modelDescription: String?
    var deviceType: String?
    var server: String?
}

/// URLSession delegate that accepts self-signed certificates (routers, NAS, cameras…).
private final class TrustAllDelegate: NSObject, URLSessionDelegate, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        if challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
           let trust = challenge.protectionSpace.serverTrust {
            completionHandler(.useCredential, URLCredential(trust: trust))
        } else {
            completionHandler(.performDefaultHandling, nil)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        // Follow redirects only on the same host so the title reflects the device itself.
        if request.url?.host == task.originalRequest?.url?.host { completionHandler(request) } else { completionHandler(nil) }
    }
}

enum HTTPProbe {
    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 4
        config.timeoutIntervalForResource = 6
        config.httpMaximumConnectionsPerHost = 2
        config.httpAdditionalHeaders = ["User-Agent": "Mozilla/5.0 (Macintosh) Scanbox/0.0.1"]
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: config, delegate: TrustAllDelegate(), delegateQueue: nil)
    }()

    static func fetch(_ url: URL) async -> HTTPInfo? {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        guard let (data, response) = try? await session.data(for: request),
              let http = response as? HTTPURLResponse else { return nil }
        var info = HTTPInfo()
        info.server = http.value(forHTTPHeaderField: "Server")
        if let auth = http.value(forHTTPHeaderField: "WWW-Authenticate"),
           let range = auth.range(of: #"realm="([^"]*)""#, options: .regularExpression) {
            info.realm = String(auth[range]).replacingOccurrences(of: "realm=", with: "").trimmingCharacters(in: CharacterSet(charactersIn: "\""))
        }
        let body = String(decoding: data.prefix(256 * 1024), as: UTF8.self)
        info.title = extractTitle(body)
        return info
    }

    static func extractTitle(_ html: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: "<title[^>]*>(.*?)</title>", options: [.caseInsensitive, .dotMatchesLineSeparators]),
              let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
              let range = Range(match.range(at: 1), in: html) else { return nil }
        let title = decodeEntities(String(html[range]))
            .components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")
        return title.isEmpty ? nil : String(title.prefix(120))
    }

    private static func decodeEntities(_ text: String) -> String {
        var result = text
        for (entity, char) in [("&amp;", "&"), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"), ("&nbsp;", " ")] {
            result = result.replacingOccurrences(of: entity, with: char)
        }
        return result
    }

    static func fetchUPnP(_ location: String) async -> UPnPInfo? {
        guard let url = URL(string: location),
              let (data, _) = try? await session.data(from: url) else { return nil }
        let parser = UPnPDescriptionParser()
        return parser.parse(data)
    }
}

/// Extracts the root device fields from a UPnP device description XML.
private final class UPnPDescriptionParser: NSObject, XMLParserDelegate {
    private var info = UPnPInfo()
    private var current = ""
    private var text = ""
    private var deviceDepth = 0

    func parse(_ data: Data) -> UPnPInfo? {
        let parser = XMLParser(data: data)
        parser.delegate = self
        parser.shouldProcessNamespaces = true
        guard parser.parse() || info.friendlyName != nil else { return nil }
        return info
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        if elementName == "device" { deviceDepth += 1 }
        current = elementName
        text = ""
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        defer { if elementName == "device" { deviceDepth -= 1 } }
        guard deviceDepth == 1 else { return } // root device only
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        switch elementName {
        case "friendlyName": if info.friendlyName == nil { info.friendlyName = value }
        case "manufacturer": if info.manufacturer == nil { info.manufacturer = value }
        case "modelName": if info.modelName == nil { info.modelName = value }
        case "modelDescription": if info.modelDescription == nil { info.modelDescription = value }
        case "deviceType": if info.deviceType == nil { info.deviceType = value }
        default: break
        }
    }
}
