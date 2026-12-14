//
//  FuzzTests.swift
//
//
//  Damaged input must make CompressedRtf throw or return nil, never crash or hang. Compressed RTF comes from a message's
//  PidTagRtfCompressed property, so any byte of it can be wrong.
//
//  Mutated compressed data usually fails the CRC check before the decompressor runs, so most mutations here fix up COMPSIZE
//  and the CRC afterwards: the decompressor then sees the damage.
//
//  Each run is the same. The default takes a second or two; set FUZZ_ITERATIONS for a long run, for example
//  FUZZ_ITERATIONS=100000 swift test --filter FuzzTests.
//

@testable import CompressedRtf
import Foundation
import XCTest

final class FuzzTests: XCTestCase {
    /// SplitMix64: the same sequence on every platform, so a failure can be reproduced.
    struct Generator: RandomNumberGenerator {
        var state: UInt64

        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    private static var iterations: Int {
        return ProcessInfo.processInfo.environment["FUZZ_ITERATIONS"].flatMap(Int.init) ?? 3_000
    }

    /// [MS-OXRTFCP] 3.1.1.1: "{\rtf1\ansi\ansicpg1252\pard hello world}\r\n", compressed.
    private static let helloWorld: [UInt8] = [
        0x2D, 0x00, 0x00, 0x00, 0x2B, 0x00, 0x00, 0x00, 0x4C, 0x5A, 0x46, 0x75, 0xF1, 0xC5, 0xC7, 0xA7,
        0x03, 0x00, 0x0A, 0x00, 0x72, 0x63, 0x70, 0x67, 0x31, 0x32, 0x35, 0x42, 0x32, 0x0A, 0xF3, 0x20,
        0x68, 0x65, 0x6C, 0x09, 0x00, 0x20, 0x62, 0x77, 0x05, 0xB0, 0x6C, 0x64, 0x7D, 0x0A, 0x80, 0x0F, 0xA0,
    ]

    /// RTF bodies as Outlook writes them: HTML and text encapsulated in RTF, and plain RTF.
    private static let rtfSamples: [String] = [
        "{\\rtf1\\ansi\\ansicpg1252\\fromhtml1 \\deff0{\\fonttbl{\\f0\\fswiss Arial;}{\\f1\\fcharset204 Arial Cyr;}}" +
            "{\\*\\htmltag19 <html>}{\\*\\htmltag34 <head>}{\\*\\htmltag241 <meta charset=\"utf-8\">}{\\*\\htmltag50 <body>}" +
            "\\htmlrtf {\\pard\\plain\\f0\\fs24 \\htmlrtf0 Caf\\'e9 \\u8364?\\uc2\\u20013\\'a3\\'a4 {\\f1 \\'c0\\'c1}" +
            "{\\*\\htmltag84 &nbsp;}{\\*\\htmltag148 <a href=\"x\">}link{\\*\\htmltag156 </a>}\\htmlrtf }\\htmlrtf0 " +
            "{\\*\\htmltag58 </body>}{\\*\\htmltag27 </html>}}",
        "{\\rtf1\\ansi\\ansicpg1251\\fromtext \\deff0{\\fonttbl{\\f0\\fswiss\\fcharset204 Arial;}}\\par \\'cf\\'f0\\'e8\\'e2\\'e5\\'f2 \\tab world\\line}",
        "{\\rtf1\\ansi\\deff0{\\fonttbl{\\f0 Times;}}{\\*\\generator Riched20;}\\viewkind4\\pard hello \\b bold\\b0  {\\pict\\bin4 \u{0}\u{1}\u{2}\u{3}}\\par}",
    ]

    /// Pieces of RTF, joined at random: control words with extreme parameters, unbalanced groups, bad escapes.
    private static let tokens: [String] = [
        "{", "}", "{\\*\\htmltag84 ", "{\\*\\htmltag241 <p>", "\\htmlrtf ", "\\htmlrtf0 ", "\\htmlrtf1 ", "\\fromhtml1 ", "\\fromtext ",
        "\\'e9", "\\'", "\\'g", "\\'0", "\\u8364?", "\\u-10000?", "\\u99999999999999999999 ", "\\uc0", "\\uc9", "\\uc-1",
        "\\ansicpg1251", "\\ansicpg65001", "\\ansicpg99999999999", "\\ansicpg-1", "\\fcharset204", "\\fcharset128", "\\f1", "\\f99999999999",
        "\\deff0", "{\\fonttbl", "{\\f1\\fcharset204 A;}", "\\par", "\\line", "\\tab", "\\bin5 ", "\\bin-1 ", "\\bin99999999999 ",
        "\\*", "\\\\", "\\{", "\\}", "\\", " ", "text", "<html>", "\r\n", "\u{0}", "é", "{\\pict ", "{\\*\\mhtmltag ",
    ]

    private static func mutate(_ input: [UInt8], using g: inout Generator) -> [UInt8] {
        var d = input
        for _ in 0..<Int.random(in: 1...4, using: &g) {
            switch Int.random(in: 0..<8, using: &g) {
            case 0 where !d.isEmpty:
                d[Int.random(in: 0..<d.count, using: &g)] ^= UInt8(1) << UInt8.random(in: 0...7, using: &g)
            case 1 where !d.isEmpty:
                d[Int.random(in: 0..<d.count, using: &g)] = [0x00, 0x01, 0x0F, 0x7F, 0x80, 0xF0, 0xFF].randomElement(using: &g)!
            case 2 where !d.isEmpty:
                d.removeLast(Int.random(in: 1...d.count, using: &g))
            case 3:
                d += (0..<Int.random(in: 1...32, using: &g)).map { _ in UInt8.random(in: 0...255, using: &g) }
            case 4 where d.count >= 2:
                let i = Int.random(in: 0..<d.count, using: &g)
                d.removeSubrange(i..<min(d.count, i + Int.random(in: 1...16, using: &g)))
            case 5 where !d.isEmpty:
                let i = Int.random(in: 0..<d.count, using: &g)
                d.insert(contentsOf: d[i..<min(d.count, i + Int.random(in: 1...32, using: &g))], at: i)
            case 6 where d.count >= 4:
                let i = Int.random(in: 0...(d.count - 4), using: &g)
                let value = [UInt32(0), 1, 0x7FFF_FFFF, 0x8000_0000, 0xFFFF_FFFF, UInt32(d.count)].randomElement(using: &g)!
                for k in 0..<4 {
                    d[i + k] = UInt8(truncatingIfNeeded: value >> (8 * UInt32(k)))
                }
            default:
                if !d.isEmpty {
                    d[Int.random(in: 0..<d.count, using: &g)] = UInt8.random(in: 0...255, using: &g)
                }
            }
        }
        return d
    }

    /// Sets COMPSIZE to the length after it and recomputes the CRC, so the damage reaches the decompressor.
    private static func fixHeader(_ input: [UInt8], using g: inout Generator) -> [UInt8] {
        guard input.count >= 16 else {
            return input
        }

        var d = input
        if Bool.random(using: &g) {
            let size = UInt32(truncatingIfNeeded: d.count - 4)
            for k in 0..<4 {
                d[k] = UInt8(truncatingIfNeeded: size >> (8 * UInt32(k)))
            }
        }
        let crc = d[16...].withUnsafeBytes { CompressedRtfCrc.compute($0) }
        for k in 0..<4 {
            d[12 + k] = UInt8(truncatingIfNeeded: crc >> (8 * UInt32(k)))
        }
        return d
    }

    /// An uncompressed ("MELA") compressed-RTF blob holding `rtf`.
    private static func uncompressed(_ rtf: [UInt8]) -> [UInt8] {
        func little(_ value: UInt32) -> [UInt8] {
            return (0..<4).map { UInt8(truncatingIfNeeded: value >> (8 * UInt32($0))) }
        }
        return little(UInt32(rtf.count + 12)) + little(UInt32(rtf.count)) + little(0x414C_454D) + little(0) + rtf
    }

    private static func exercise(compressed: [UInt8]) {
        if let rtf = try? CompressedRtf.decompressBytes(data: Data(compressed)) {
            exercise(rtf: rtf)
        }
        _ = try? CompressedRtf.decompress(data: compressed)
    }

    private static func exercise(rtf: [UInt8]) {
        _ = EncapsulatedRtf.encapsulation(of: rtf)
        _ = EncapsulatedRtf.html(from: rtf)
        _ = EncapsulatedRtf.encapsulation(of: Data(rtf))
    }

    func testDamagedCompressedRtf() {
        var g = Generator(state: 0xC0FFEE)
        let seeds = [Self.helloWorld] + Self.rtfSamples.map { Self.uncompressed(Array($0.utf8)) }
        for _ in 0..<Self.iterations {
            let seed = seeds.randomElement(using: &g)!
            var input = Self.mutate(seed, using: &g)
            if Int.random(in: 0..<5, using: &g) != 0 {
                input = Self.fixHeader(input, using: &g)
            }
            Self.exercise(compressed: input)
        }
    }

    func testDamagedRtf() {
        var g = Generator(state: 0xBADC0DE)
        let seeds = Self.rtfSamples.map { Array($0.utf8) }
        for _ in 0..<Self.iterations {
            Self.exercise(rtf: Self.mutate(seeds.randomElement(using: &g)!, using: &g))
        }
    }

    func testRandomRtfTokens() {
        var g = Generator(state: 0x5EED)
        for _ in 0..<Self.iterations {
            let count = Int.random(in: 0...64, using: &g)
            let rtf = (0..<count).map { _ in Self.tokens.randomElement(using: &g)! }.joined()
            Self.exercise(rtf: Array(("{\\rtf1\\ansi" + (Bool.random(using: &g) ? "\\fromhtml1 " : "\\fromtext ") + rtf).utf8))
        }
    }

    /// The seeds themselves still read, so the mutations start from valid input.
    func testSeedsAreValid() throws {
        XCTAssertEqual("{\\rtf1\\ansi\\ansicpg1252\\pard hello world}\r\n", try CompressedRtf.decompress(data: Self.helloWorld))
        for sample in Self.rtfSamples {
            XCTAssertEqual(Array(sample.utf8), try CompressedRtf.decompressBytes(data: Data(Self.uncompressed(Array(sample.utf8)))))
        }
        XCTAssertEqual(.html, EncapsulatedRtf.encapsulation(of: Array(Self.rtfSamples[0].utf8)))
        XCTAssertEqual(.text, EncapsulatedRtf.encapsulation(of: Array(Self.rtfSamples[1].utf8)))
    }
}
