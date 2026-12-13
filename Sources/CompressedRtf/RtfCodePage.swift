//
//  RtfCodePage.swift
//
//
//  Created by Hugh Bellamy on 13/12/2026.
//

import Foundation
#if canImport(Darwin)
import CoreFoundation
#endif

/// The string encodings of the Windows code pages that RTF names (\ansicpgN, \cpgN, and the code pages of \fcharsetN).
internal enum RtfCodePage {
    static func encoding(_ codePage: UInt32) -> String.Encoding? {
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
        case 1200, 1201:
            // RTF text is 8-bit: UTF-16 cannot be its code page.
            return nil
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
}
