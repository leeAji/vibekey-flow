import Foundation

public struct LocalHTTPRequest: Equatable {
    public let method: String
    public let path: String
    public let body: Data

    public init(method: String, path: String, body: Data = Data()) {
        self.method = method
        self.path = path
        self.body = body
    }

    public func jsonObject() -> [String: Any]? {
        guard !body.isEmpty,
              let obj = try? JSONSerialization.jsonObject(with: body) as? [String: Any] else {
            return nil
        }
        return obj
    }
}

public struct LocalHTTPResponse: Equatable {
    public let statusCode: Int
    public let statusText: String
    public let body: Data

    public init(statusCode: Int, statusText: String, json: [String: Any]) {
        self.statusCode = statusCode
        self.statusText = statusText
        self.body = (try? JSONSerialization.data(withJSONObject: json, options: [.sortedKeys])) ?? Data("{}".utf8)
    }

    public static func ok(_ json: [String: Any]) -> LocalHTTPResponse {
        LocalHTTPResponse(statusCode: 200, statusText: "OK", json: json)
    }

    public static func badRequest(_ message: String) -> LocalHTTPResponse {
        LocalHTTPResponse(statusCode: 400, statusText: "Bad Request", json: ["ok": false, "error": message])
    }

    public static func notFound(_ path: String) -> LocalHTTPResponse {
        LocalHTTPResponse(statusCode: 404, statusText: "Not Found", json: ["ok": false, "error": "Unknown route: \(path)"])
    }

    public func serialize() -> Data {
        let header = "HTTP/1.1 \(statusCode) \(statusText)\r\n"
            + "Content-Type: application/json; charset=utf-8\r\n"
            + "Content-Length: \(body.count)\r\n"
            + "Connection: close\r\n\r\n"
        var out = Data(header.utf8)
        out.append(body)
        return out
    }
}

public enum LocalHTTPParser {
    public static func parse(_ raw: Data) -> LocalHTTPRequest? {
        guard let separator = raw.range(of: Data("\r\n\r\n".utf8)) else { return nil }
        let headerData = raw[..<separator.lowerBound]
        guard let headerText = String(data: headerData, encoding: .utf8) else { return nil }
        let lines = headerText.components(separatedBy: "\r\n")
        guard let requestLine = lines.first else { return nil }
        let parts = requestLine.split(separator: " ")
        guard parts.count >= 2 else { return nil }
        let method = String(parts[0]).uppercased()
        let fullTarget = String(parts[1])
        let path = fullTarget.split(separator: "?", maxSplits: 1).first.map(String.init) ?? fullTarget

        var contentLength = 0
        for line in lines.dropFirst() {
            if let colon = line.firstIndex(of: ":") {
                let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
                if key == "content-length" {
                    let val = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                    contentLength = Int(val) ?? 0
                }
            }
        }
        let bodyStart = separator.upperBound
        let available = raw[bodyStart...]
        let body = contentLength > 0 ? Data(available.prefix(contentLength)) : Data(available)
        return LocalHTTPRequest(method: method, path: path, body: body)
    }
}
