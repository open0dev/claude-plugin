// SPDX-License-Identifier: Apache-2.0
// open0-relay: what Claude starts for the Open0 plugin. It pipes stdin and stdout to the AI socket of the Open0 app
// running on this Mac and knows nothing about MCP: the tools, the policy and the person's consent all live in the app.
// The same relay is built into the app as `open0-host mcp` (Sources/PortholeHostKit/AI/AIRelay.swift in open0dev/open0).
// Darwin only, no Foundation, so the binary stays small and easy to review.

import Darwin

let notRunning = "Open0 isn't running on this Mac, or AI access is off. Install Open0 0.5 or later from https://open0.dev, "
    + "then open Open0 › Settings › AI and turn on “Let AI apps on this Mac use Open0”."

/// Where the app listens: next to its host.json, under the folder's old name (Porthole) that installed apps keep.
func socketPath() -> String {
    var home = getenv("HOME").map { String(cString: $0) } ?? ""
    if home.isEmpty, let pw = getpwuid(getuid()), let dir = pw.pointee.pw_dir { home = String(cString: dir) }
    return home + "/Library/Application Support/Porthole/ai.sock"
}

func connectSocket(_ path: String) -> Int32? {
    var addr = sockaddr_un()
    addr.sun_family = sa_family_t(AF_UNIX)
    guard path.utf8.count < MemoryLayout.size(ofValue: addr.sun_path) else { return nil }
    withUnsafeMutableBytes(of: &addr.sun_path) { raw in
        raw.copyBytes(from: path.utf8)
        raw[path.utf8.count] = 0
    }
    let fd = socket(AF_UNIX, SOCK_STREAM, 0)
    guard fd >= 0 else { return nil }
    var on: Int32 = 1
    setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
    let ok = withUnsafePointer(to: &addr) {
        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
    }
    guard ok == 0 else { close(fd); return nil }
    return fd
}

/// Copies bytes until `from` closes or either side fails.
func pump(from: Int32, to: Int32) {
    var buffer = [UInt8](repeating: 0, count: 64 * 1024)
    while true {
        let n = read(from, &buffer, buffer.count)
        if n < 0, errno == EINTR { continue }
        guard n > 0 else { return }
        var offset = 0
        while offset < n {
            let w = buffer.withUnsafeBytes { write(to, $0.baseAddress! + offset, n - offset) }
            if w < 0, errno == EINTR { continue }
            guard w > 0 else { return }
            offset += w
        }
    }
}

// MARK: - No app: answer each request with an error that says what to do

/// The raw `id` of a JSON-RPC request (a string or number, as sent), or nil for notifications, replies and anything
/// that isn't a JSON object. Only the top level is read; nested values are skipped.
func requestID(_ s: [UInt8]) -> ArraySlice<UInt8>? {
    var i = 0
    func ws() { while i < s.count, s[i] == 0x20 || s[i] == 0x09 || s[i] == 0x0A || s[i] == 0x0D { i += 1 } }
    func skipString() -> Bool {                          // at the opening quote
        i += 1
        while i < s.count {
            if s[i] == 0x5C { i += 2; continue }         // backslash escape
            if s[i] == 0x22 { i += 1; return true }
            i += 1
        }
        return false
    }
    func skipValue() -> Bool {
        guard i < s.count else { return false }
        if s[i] == 0x22 { return skipString() }
        if s[i] == 0x7B || s[i] == 0x5B {                // { or [: skip to the matching close
            var depth = 0
            while i < s.count {
                switch s[i] {
                case 0x22: if !skipString() { return false }; continue
                case 0x7B, 0x5B: depth += 1
                case 0x7D, 0x5D: depth -= 1; if depth == 0 { i += 1; return true }
                default: break
                }
                i += 1
            }
            return false
        }
        let start = i                                    // number, true, false, null
        while i < s.count, !(s[i] == 0x2C || s[i] == 0x7D || s[i] == 0x5D || s[i] == 0x20 || s[i] == 0x09 || s[i] == 0x0D) { i += 1 }
        return i > start
    }
    ws()
    guard i < s.count, s[i] == 0x7B else { return nil }
    i += 1
    var id: ArraySlice<UInt8>?
    var isRequest = false
    while true {
        ws()
        guard i < s.count else { return nil }
        if s[i] == 0x7D { break }
        guard s[i] == 0x22 else { return nil }
        let keyStart = i + 1
        guard skipString() else { return nil }
        let key = s[keyStart..<(i - 1)]
        ws()
        guard i < s.count, s[i] == 0x3A else { return nil }
        i += 1
        ws()
        let valueStart = i
        guard skipValue() else { return nil }
        if key.elementsEqual("id".utf8) { id = s[valueStart..<i] }
        if key.elementsEqual("method".utf8) { isRequest = true }
        ws()
        guard i < s.count else { return nil }
        if s[i] == 0x2C { i += 1; continue }
        guard s[i] == 0x7D else { return nil }
        break
    }
    guard isRequest, let id, let first = id.first else { return nil }
    let isString = first == 0x22, isNumber = first == 0x2D || (0x30...0x39).contains(first)
    return isString || isNumber ? id : nil
}

func writeAll(_ fd: Int32, _ bytes: [UInt8]) {
    var offset = 0
    while offset < bytes.count {
        let w = bytes.withUnsafeBytes { write(fd, $0.baseAddress! + offset, bytes.count - offset) }
        if w < 0, errno == EINTR { continue }
        guard w > 0 else { return }
        offset += w
    }
}

func answerNotRunning() -> Never {
    writeAll(STDERR_FILENO, Array((notRunning + "\n").utf8))
    let message = notRunning.replacingQuotes()
    while let line = readLine(strippingNewline: true) {
        guard let id = requestID(Array(line.utf8)) else { continue }
        let reply = Array(#"{"jsonrpc":"2.0","id":"#.utf8) + id
            + Array(#","error":{"code":-32000,"message":"\#(message)"}}"#.utf8) + [0x0A]
        writeAll(STDOUT_FILENO, reply)
    }
    exit(0)
}

extension String {
    /// JSON string escaping for our own fixed message (no control characters in it).
    func replacingQuotes() -> String {
        var out = ""
        for c in unicodeScalars {
            if c == "\"" || c == "\\" { out.unicodeScalars.append("\\") }
            out.unicodeScalars.append(c)
        }
        return out
    }
}

// MARK: - Main

signal(SIGPIPE, SIG_IGN)
guard let sock = connectSocket(socketPath()) else { answerNotRunning() }
let relaySocket = sock

var inbound: pthread_t?
pthread_create(&inbound, nil, { _ in
    pump(from: STDIN_FILENO, to: relaySocket)
    shutdown(relaySocket, SHUT_WR)                       // the client is done asking; answers may still come
    return nil
}, nil)
pump(from: sock, to: STDOUT_FILENO)
exit(0)
