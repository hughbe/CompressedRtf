//
//  RtfCodePage.swift
//
//
//  Created by Hugh Bellamy on 13/12/2026.
//

import Foundation
#if canImport(Glibc)
import Glibc
#elseif COMPRESSEDRTF_ICONV
import Darwin
#endif
#if canImport(Darwin)
import CoreFoundation
#endif

/// The Windows code pages that RTF names (\ansicpgN, \cpgN, and the code pages of \fcharsetN). Foundation decodes them on
/// Apple platforms. swift-corelibs-foundation on Linux decodes few of them, so there the C library's iconv does.
internal enum RtfCodePage {
    /// Whether text in the code page can be decoded.
    static func isSupported(_ codePage: UInt32) -> Bool {
        if codePage == 1200 || codePage == 1201 {
            // RTF text is 8-bit: UTF-16 cannot be its code page.
            return false
        }

        #if canImport(Glibc) || COMPRESSEDRTF_ICONV
        return iconvName(codePage) != nil
        #else
        return encoding(codePage) != nil
        #endif
    }

    /// The text of `bytes` in the code page, or nil if they aren't valid in it.
    static func decode(_ bytes: [UInt8], codePage: UInt32) -> String? {
        #if canImport(Glibc) || COMPRESSEDRTF_ICONV
        guard let name = iconvName(codePage) else {
            return nil
        }
        return iconvDecode(bytes, from: name)
        #else
        guard let encoding = encoding(codePage) else {
            return nil
        }
        return String(data: Data(bytes), encoding: encoding)
        #endif
    }

    #if canImport(Glibc) || COMPRESSEDRTF_ICONV
    /// iconv's names for a Windows code page, most specific first.
    private static func iconvNames(_ codePage: UInt32) -> [String] {
        switch codePage {
        case 20127: return ["ASCII"]
        case 28591...28599: return ["ISO-8859-\(codePage - 28590)"]
        case 28603: return ["ISO-8859-13"]
        case 28605: return ["ISO-8859-15"]
        case 932: return ["CP932", "SHIFT_JIS"]
        case 936: return ["CP936", "GBK"]
        case 949: return ["CP949", "UHC"]
        case 950: return ["CP950", "BIG5"]
        case 1361: return ["JOHAB", "CP1361"]
        case 50220, 50221, 50222: return ["ISO-2022-JP"]
        case 20932, 51932: return ["EUC-JP"]
        case 54936: return ["GB18030"]
        case 20866: return ["KOI8-R"]
        case 21866: return ["KOI8-U"]
        case 10000: return ["MACINTOSH", "MAC"]
        case 65001: return ["UTF-8"]
        default: return ["CP\(codePage)"]
        }
    }

    /// Whether iconv_open succeeded: it returns (iconv_t)-1 if it doesn't know an encoding. iconv_t is a raw pointer in
    /// Glibc and an opaque one in Darwin, so this compares its bits.
    private static func isOpen<Converter>(_ converter: Converter) -> Bool {
        let bits = unsafeBitCast(converter, to: Int.self)
        return bits != 0 && bits != -1
    }

    /// The first of the code page's names that iconv knows.
    private static func iconvName(_ codePage: UInt32) -> String? {
        for name in iconvNames(codePage) {
            let converter = iconv_open("UTF-8", name)
            if isOpen(converter) {
                iconv_close(converter)
                return name
            }
        }
        return nil
    }

    private static func iconvDecode(_ bytes: [UInt8], from name: String) -> String? {
        if bytes.isEmpty {
            return ""
        }

        let converter = iconv_open("UTF-8", name)
        guard isOpen(converter) else {
            return nil
        }
        defer { iconv_close(converter) }

        var input = bytes.map { CChar(bitPattern: $0) }
        // A byte, or two bytes of a double-byte code page, is at most three bytes of UTF-8.
        var output = [CChar](repeating: 0, count: bytes.count * 4 + 16)
        var inputLeft = input.count
        var outputLeft = output.count
        let capacity = output.count
        let failed: Bool = input.withUnsafeMutableBufferPointer { source in
            output.withUnsafeMutableBufferPointer { destination in
                var inputPointer: UnsafeMutablePointer<CChar>? = source.baseAddress
                var outputPointer: UnsafeMutablePointer<CChar>? = destination.baseAddress
                if iconv(converter, &inputPointer, &inputLeft, &outputPointer, &outputLeft) == -1 {
                    return true
                }
                // Ends any shift sequence, as stateful encodings such as ISO-2022-JP need.
                return iconv(converter, nil, nil, &outputPointer, &outputLeft) == -1
            }
        }
        guard !failed else {
            return nil
        }
        return String(decoding: output[0 ..< capacity - outputLeft].map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }
    #else
    private static func encoding(_ codePage: UInt32) -> String.Encoding? {
        switch codePage {
        case 1250: return .windowsCP1250
        case 1251: return .windowsCP1251
        case 1252: return .windowsCP1252
        case 1253: return .windowsCP1253
        case 1254: return .windowsCP1254
        case 932: return .shiftJIS
        case 10000: return .macOSRoman
        case 20127: return .ascii
        case 20932, 51932: return .japaneseEUC
        case 28591: return .isoLatin1
        case 28592: return .isoLatin2
        case 50220, 50221, 50222: return .iso2022JP
        case 65001: return .utf8
        default:
            #if canImport(Darwin)
            let encoding = CFStringConvertWindowsCodepageToEncoding(codePage)
            guard encoding != kCFStringEncodingInvalidId else {
                return nil
            }

            return String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(encoding))
            #else
            return nil
            #endif
        }
    }
    #endif
}
