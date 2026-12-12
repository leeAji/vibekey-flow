import Foundation
import Darwin

final class LocalAPIServer {
    let port: UInt16
    private var listenFD: Int32 = -1
    private var running = false
    private let queue = DispatchQueue(label: "dev.vibekeyflow.localapi", qos: .utility)

    var handler: ((LocalHTTPRequest) -> LocalHTTPResponse)?

    init(port: UInt16 = 41905) {
        self.port = port
    }

    var isRunning: Bool { running }

    @discardableResult
    func start() -> Bool {
        guard !running else { return true }
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return false }

        var yes: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        addr.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))

        let bindResult = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bindResult == 0, listen(fd, 16) == 0 else {
            close(fd)
            return false
        }

        listenFD = fd
        running = true

        queue.async { [weak self] in
            self?.acceptLoop()
        }
        return true
    }

    func stop() {
        guard running else { return }
        running = false
        if listenFD >= 0 {
            shutdown(listenFD, SHUT_RDWR)
            close(listenFD)
            listenFD = -1
        }
    }

    private func acceptLoop() {
        while running {
            var clientAddr = sockaddr_in()
            var clientLen = socklen_t(MemoryLayout<sockaddr_in>.size)
            let clientFD = withUnsafeMutablePointer(to: &clientAddr) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    accept(listenFD, $0, &clientLen)
                }
            }
            if clientFD < 0 {
                if !running { break }
                continue
            }
            handleClient(clientFD)
        }
    }

    private func handleClient(_ fd: Int32) {
        defer { close(fd) }
        var timeout = timeval(tv_sec: 1, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))

        var buffer = Data()
        var chunk = [UInt8](repeating: 0, count: 4096)
        while buffer.count < 65536 {
            let n = recv(fd, &chunk, chunk.count, 0)
            if n <= 0 { break }
            buffer.append(contentsOf: chunk[0..<n])
            if let sep = buffer.range(of: Data("\r\n\r\n".utf8)) {
                let headerText = String(data: buffer[..<sep.lowerBound], encoding: .utf8) ?? ""
                var expectedLen = 0
                for line in headerText.components(separatedBy: "\r\n").dropFirst() {
                    if let colon = line.firstIndex(of: ":"),
                       line[..<colon].trimmingCharacters(in: .whitespaces).lowercased() == "content-length" {
                        expectedLen = Int(line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)) ?? 0
                    }
                }
                let receivedBody = buffer.count - sep.upperBound
                if receivedBody >= expectedLen { break }
            }
        }

        let response: LocalHTTPResponse
        if let req = LocalHTTPParser.parse(buffer) {
            var res = LocalHTTPResponse.notFound(req.path)
            let sem = DispatchSemaphore(value: 0)
            DispatchQueue.main.async { [weak self] in
                if let handler = self?.handler {
                    res = handler(req)
                }
                sem.signal()
            }
            _ = sem.wait(timeout: .now() + 2.0)
            response = res
        } else {
            response = .badRequest("Malformed HTTP request")
        }

        let payload = response.serialize()
        payload.withUnsafeBytes { ptr in
            guard let base = ptr.baseAddress else { return }
            var sent = 0
            while sent < payload.count {
                let n = Darwin.send(fd, base.advanced(by: sent), payload.count - sent, 0)
                if n <= 0 { break }
                sent += n
            }
        }
    }
}
