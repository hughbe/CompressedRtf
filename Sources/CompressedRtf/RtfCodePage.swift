//
//  RtfCodePage.swift
//
//
//  Created by Hugh Bellamy on 13/12/2026.
//

import CodePages

/// The Windows code pages that RTF names (\ansicpgN, \cpgN, and the code pages of \fcharsetN). CodePages decodes them, so they
/// decode the same way on every platform.
internal enum RtfCodePage {
    /// Whether text in the code page can be decoded.
    static func isSupported(_ codePage: UInt32) -> Bool {
        switch codePage {
        case 1200, 1201, 12000, 12001:
            // RTF text is 8-bit: UTF-16 and UTF-32 cannot be its code page.
            return false
        default:
            return CodePages.isSupported(codePage: codePage)
        }
    }

    /// The text of `bytes` in the code page, or nil if they aren't valid in it.
    static func decode(_ bytes: [UInt8], codePage: UInt32) -> String? {
        return CodePages.decode(bytes, codePage: codePage)
    }
}
