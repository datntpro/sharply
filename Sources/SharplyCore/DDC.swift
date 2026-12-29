import Foundation

/// A raw two-way line to one monitor. The real one uses IOKit, tests use a simulated monitor.
public protocol DDCPort: Sendable {
    func write(_ bytes: [UInt8]) -> Bool
    func read(count: Int) -> [UInt8]?
}

public struct DDCValue: Equatable, Sendable {
    public let current: UInt16
    public let maximum: UInt16

    public init(current: UInt16, maximum: UInt16) {
        self.current = current
        self.maximum = maximum
    }
}

public enum DDCError: Error, Equatable {
    /// The monitor answered that it does not have this control.
    case unsupported
    case noAnswer
}

/// Control numbers from the VESA MCCS standard.
public enum DDCControl {
    public static let brightness: UInt8 = 0x10
    public static let input: UInt8 = 0x60
    public static let volume: UInt8 = 0x62
}

/// Speaks DDC/CI (VESA) over a port. Calls block for up to a second, so keep them off the main thread.
public struct DDCClient: Sendable {
    private let port: DDCPort
    private let attempts: Int
    private let pause: @Sendable (_ milliseconds: UInt32) -> Void

    public init(
        port: DDCPort, attempts: Int = 4,
        pause: @escaping @Sendable (UInt32) -> Void = { usleep($0 * 1000) }
    ) {
        self.port = port
        self.attempts = attempts
        self.pause = pause
    }

    public func value(of control: UInt8) throws -> DDCValue {
        try ask([0x01, control], replyLength: 11) { try Self.parseValue($0, control: control) }
    }

    public func set(_ control: UInt8, to value: UInt16) throws {
        let packet = Self.packet([0x03, control, UInt8(value >> 8), UInt8(value & 0xFF)])
        for _ in 0..<attempts {
            if send(packet) { return }
        }
        throw DDCError.noAnswer
    }

    /// The monitor's description of itself, sent in small pieces.
    public func capabilities() throws -> String {
        var text: [UInt8] = []
        while text.count < 4096 {
            let offset = text.count
            let piece = try ask([0xF3, UInt8(offset >> 8), UInt8(offset & 0xFF)], replyLength: 38) {
                Self.parseCapabilities($0, offset: offset)
            }
            if piece.isEmpty { break }
            text += piece
        }
        return String(decoding: text.filter { $0 != 0 }, as: UTF8.self)
    }

    private func ask<Answer>(
        _ request: [UInt8], replyLength: Int, parse: ([UInt8]) throws -> Answer?
    ) throws -> Answer {
        for attempt in 0..<attempts {
            // Some monitors expect the request checksum without the sender's address, so try both forms.
            let packet = Self.packet(request, countsSender: attempt % 2 == 0)
            if send(packet), let reply = port.read(count: replyLength), let answer = try parse(reply) {
                pause(20)
                return answer
            }
            pause(30)
        }
        throw DDCError.noAnswer
    }

    /// Sends the packet twice. Some monitors only wake up for the first one and act on the second.
    /// Repeating is harmless because every request here sets or reads an absolute value.
    private func send(_ packet: [UInt8]) -> Bool {
        let first = port.write(packet)
        pause(10)
        let second = port.write(packet)
        pause(50)
        return first || second
    }

    // MARK: Packets

    static func packet(_ payload: [UInt8], countsSender: Bool = true) -> [UInt8] {
        let bytes = [0x80 | UInt8(payload.count)] + payload
        return bytes + [bytes.reduce(countsSender ? 0x6E ^ 0x51 : 0x6E, ^)]
    }

    private static func isIntact(_ reply: [UInt8], payload: Int) -> Bool {
        let end = payload + 2
        return reply.count > end && reply[0] == 0x6E && reply[..<end].reduce(0x50, ^) == reply[end]
    }

    static func parseValue(_ reply: [UInt8], control: UInt8) throws -> DDCValue? {
        guard isIntact(reply, payload: 8), reply[1] == 0x88, reply[2] == 0x02, reply[4] == control else { return nil }
        guard reply[3] == 0 else { throw DDCError.unsupported }
        return DDCValue(
            current: UInt16(reply[8]) << 8 | UInt16(reply[9]),
            maximum: UInt16(reply[6]) << 8 | UInt16(reply[7]))
    }

    static func parseCapabilities(_ reply: [UInt8], offset: Int) -> [UInt8]? {
        guard reply.count > 2, reply[1] & 0x80 != 0 else { return nil }
        let payload = Int(reply[1] & 0x7F)
        guard payload >= 3, isIntact(reply, payload: payload), reply[2] == 0xE3,
              Int(reply[3]) << 8 | Int(reply[4]) == offset else { return nil }
        return Array(reply[5..<(payload + 2)])
    }
}

public enum MonitorInput {
    /// Offered when a monitor can switch inputs but does not list which ones it has.
    public static let common: [UInt8] = [0x0F, 0x10, 0x11, 0x12, 0x1B]

    /// Reads the list for control 60 out of text such as `(vcp(10 14(05 08) 60(0F 11 12)))`.
    public static func list(inCapabilities text: String) -> [UInt8] {
        guard let start = text.range(of: "vcp(", options: .caseInsensitive) else { return [] }
        var depth = 1
        var word = ""
        var isInputList = false
        var found: [UInt8] = []
        func finishWord() {
            if isInputList, depth == 2, let code = UInt8(word, radix: 16), !found.contains(code) { found.append(code) }
        }
        for character in text[start.upperBound...] {
            switch character {
            case "(":
                if depth == 1 { isInputList = word == "60" }
                depth += 1
                word = ""
            case ")":
                finishWord()
                word = ""
                depth -= 1
                if depth == 1 { isInputList = false }
                if depth == 0 { return found }
            case " ":
                finishWord()
                word = ""
            default:
                word.append(character)
                // Some monitors leave out the spaces between two-digit numbers.
                if word.count == 2 && isInputList { finishWord(); word = "" }
            }
        }
        return found
    }

    public static func name(_ code: UInt8) -> String {
        switch code {
        case 0x01, 0x02: "VGA \(code)"
        case 0x03, 0x04: "DVI \(code - 2)"
        case 0x0F, 0x10: "DisplayPort \(code - 0x0E)"
        case 0x11, 0x12: "HDMI \(code - 0x10)"
        case 0x1B, 0x1C: "USB-C \(code - 0x1A)"
        default: tr("Cổng số \(code)", "Input \(code)")
        }
    }
}
