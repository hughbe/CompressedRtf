//
//  EncapsulatedRtf.swift
//
//
//  Created by Hugh Bellamy on 13/12/2026.
//

import Foundation

/// What an RTF document was made from, according to [MS-OXRTFEX] 2.2.3.1.
public enum RtfEncapsulation: Equatable, Sendable {
    /// The RTF encapsulates HTML (\fromhtml1), which `EncapsulatedRtf.html(from:)` extracts.
    case html

    /// The RTF was made from plain text (\fromtext), which `EncapsulatedRtf.text(from:)` extracts.
    case text
}

/// [MS-OXRTFEX] 2.2 De-Encapsulating RTF Reader: finds and extracts the HTML or plain text that RTF encapsulates.
///
/// Outlook and Exchange often store an HTML or plain text message's body only as compressed RTF (PidTagRtfCompressed) made
/// from the original. Decompress it with `CompressedRtf.decompressBytes(data:)`, then extract the original here.
public enum EncapsulatedRtf {
    /// Whether RTF encapsulates HTML or plain text, or nil if it is a normal RTF document. See `encapsulation(of:)`.
    public static func encapsulation(of rtf: Data) -> RtfEncapsulation? {
        return encapsulation(of: [UInt8](rtf))
    }

    /// The HTML that RTF encapsulates, or nil unless the RTF encapsulates HTML. See `html(from:)`.
    public static func html(from rtf: Data) -> String? {
        return html(from: [UInt8](rtf))
    }

    /// The plain text that RTF was made from, or nil unless the RTF was made from plain text. See `text(from:)`.
    public static func text(from rtf: Data) -> String? {
        return text(from: [UInt8](rtf))
    }

    /// [MS-OXRTFEX] 2.2.3.1 Recognizing RTF Containing Encapsulation
    /// The reader SHOULD ensure that the document starts with "{\rtf1" and inspect no more than the first 10 RTF tokens (begin
    /// group marks and control words). A \fromhtml1 control word means encapsulated HTML; \fromtext means plain text. Any other
    /// token within those 10, or neither control word, means a normal RTF document.
    public static func encapsulation(of rtf: [UInt8]) -> RtfEncapsulation? {
        guard rtf.starts(with: Array("{\\rtf1".utf8)) else {
            return nil
        }

        var tokenizer = RtfTokenizer(rtf)
        for _ in 0..<10 {
            switch tokenizer.next() {
            case .groupStart:
                continue
            case let .controlWord(word, parameter):
                // [MS-OXRTFEX] 2.1.3.1.2 This control word MUST be \fromhtml1. Any other form, such as \fromhtml or
                // \fromhtml0, will not be considered encapsulated.
                if word == .fromhtml && parameter == 1 {
                    return .html
                }
                if word == .fromtext {
                    return .text
                }
            default:
                return nil
            }
        }

        return nil
    }

    /// [MS-OXRTFEX] 2.2.3.2 Extracting Encapsulated HTML from RTF. Returns nil unless the RTF encapsulates HTML.
    ///
    /// Text is decoded with the code page of the font it is in, or of the document (\ansicpgN). The HTML is the original
    /// text, apart from changes the RTF writer made: Outlook can drop a `<meta charset>` tag and change insignificant
    /// whitespace.
    public static func html(from rtf: [UInt8]) -> String? {
        guard encapsulation(of: rtf) == .html else {
            return nil
        }

        var extractor = ContentExtractor(rtf, original: .html)
        return extractor.extract()
    }

    /// [MS-OXRTFEX] 2.2.3.3 Extracting Original Plain Text from RTF. Returns nil unless the RTF was made from plain text.
    ///
    /// Each control word with a textual equivalent becomes that text, and the others are ignored: \par and \line become CRLF,
    /// and \tab a tab. Text is decoded with the code page of the font it is in, or of the document (\ansicpgN). The text is the
    /// original, apart from changes the RTF writer made, such as the line endings it used.
    public static func text(from rtf: [UInt8]) -> String? {
        guard encapsulation(of: rtf) == .text else {
            return nil
        }

        var extractor = ContentExtractor(rtf, original: .text)
        return extractor.extract()
    }
}

/// The control words the reader acts on. Recognized from the RTF's bytes, so that the many it ignores cost no allocation.
internal enum RtfKeyword: Equatable {
    case fromhtml, fromtext, bin, htmltag, fonttbl, ansicpg, mac, deff, f, fcharset, cpg, htmlrtf, uc
    case par, line, tab, lquote, rquote, ldblquote, rdblquote, bullet, endash, emdash, u
    /// [MS-OXRTFEX] 2.2.3.2 A standard destination that does not produce visible text, such as \colortbl.
    case skippedDestination
    /// Any other control word.
    case other

    /// The keywords, by the length of their control word.
    private static let byLength: [[(word: [UInt8], keyword: RtfKeyword)]] = {
        var words: [(String, RtfKeyword)] = [
            ("fromhtml", .fromhtml),
            ("fromtext", .fromtext),
            ("bin", .bin),
            ("htmltag", .htmltag),
            ("fonttbl", .fonttbl),
            ("ansicpg", .ansicpg),
            ("mac", .mac),
            ("deff", .deff),
            ("f", .f),
            ("fcharset", .fcharset),
            ("cpg", .cpg),
            ("htmlrtf", .htmlrtf),
            ("uc", .uc),
            ("par", .par),
            ("line", .line),
            ("tab", .tab),
            ("lquote", .lquote),
            ("rquote", .rquote),
            ("ldblquote", .ldblquote),
            ("rdblquote", .rdblquote),
            ("bullet", .bullet),
            ("endash", .endash),
            ("emdash", .emdash),
            ("u", .u),
        ]
        for destination in ["colortbl", "stylesheet", "info", "pict", "object", "objdata",
                           "listtable", "listoverridetable", "revtbl", "rsidtbl", "generator", "xmlnstbl",
                           "themedata", "colorschememapping", "latentstyles", "datastore", "filetbl", "header",
                           "headerl", "headerr", "headerf", "footer", "footerl", "footerr",
                           "footerf", "fldinst", "bkmkstart", "bkmkend", "nonshppict"] {
            words.append((destination, .skippedDestination))
        }

        var byLength = [[(word: [UInt8], keyword: RtfKeyword)]](repeating: [], count: 33)
        for (word, keyword) in words {
            byLength[word.utf8.count].append((Array(word.utf8), keyword))
        }
        return byLength
    }()

    static func recognize(_ word: ArraySlice<UInt8>) -> RtfKeyword {
        guard word.count < byLength.count else {
            return .other
        }

        for candidate in byLength[word.count] where word.elementsEqual(candidate.word) {
            return candidate.keyword
        }

        return .other
    }
}

/// An RTF token, as [MSFT-RTF] defines them.
internal enum RtfToken: Equatable {
    case groupStart
    case groupEnd
    /// A control word, such as \par or \ansicpg1252, with its numeric parameter if it has one.
    case controlWord(RtfKeyword, Int?)
    /// A control symbol other than \' and \*, such as \{ or \~.
    case controlSymbol(UInt8)
    /// \*: the group is an ignorable destination.
    case ignorableDestination
    /// \'hh: a byte given in hexadecimal.
    case hexByte(UInt8)
    /// A run of text: bytes other than "\\", "{", "}" and line breaks, at these positions in the RTF.
    case text(Range<Int>)
    /// The bytes of a \binN control word.
    case binary
    case end
}

/// Splits RTF into tokens. Line breaks in the RTF source are not text and are skipped.
internal struct RtfTokenizer {
    let bytes: [UInt8]
    private var position = 0

    init(_ bytes: [UInt8]) {
        self.bytes = bytes
    }

    private static func isLetter(_ byte: UInt8) -> Bool {
        return (byte >= 0x61 && byte <= 0x7A) || (byte >= 0x41 && byte <= 0x5A)
    }

    private static func isDigit(_ byte: UInt8) -> Bool {
        return byte >= 0x30 && byte <= 0x39
    }

    private static func hexValue(_ byte: UInt8) -> UInt8? {
        switch byte {
        case 0x30...0x39: return byte - 0x30
        case 0x41...0x46: return byte - 0x41 + 10
        case 0x61...0x66: return byte - 0x61 + 10
        default: return nil
        }
    }

    mutating func next() -> RtfToken {
        while position < bytes.count {
            let byte = bytes[position]
            position += 1
            switch byte {
            case UInt8(ascii: "{"):
                return .groupStart
            case UInt8(ascii: "}"):
                return .groupEnd
            case UInt8(ascii: "\r"), UInt8(ascii: "\n"):
                continue
            case UInt8(ascii: "\\"):
                return controlToken()
            default:
                let start = position - 1
                while position < bytes.count {
                    switch bytes[position] {
                    case UInt8(ascii: "{"), UInt8(ascii: "}"), UInt8(ascii: "\\"), UInt8(ascii: "\r"), UInt8(ascii: "\n"):
                        return .text(start..<position)
                    default:
                        position += 1
                    }
                }
                return .text(start..<position)
            }
        }

        return .end
    }

    private mutating func controlToken() -> RtfToken {
        guard position < bytes.count else {
            return .end
        }

        let first = bytes[position]
        guard RtfTokenizer.isLetter(first) else {
            position += 1
            switch first {
            case UInt8(ascii: "'"):
                guard position + 1 < bytes.count, let high = RtfTokenizer.hexValue(bytes[position]),
                      let low = RtfTokenizer.hexValue(bytes[position + 1]) else {
                    return .controlSymbol(first)
                }

                position += 2
                return .hexByte(high << 4 | low)
            case UInt8(ascii: "*"):
                return .ignorableDestination
            case UInt8(ascii: "\r"), UInt8(ascii: "\n"):
                // [MSFT-RTF] A backslash before a line break is the same as \par.
                return .controlWord(.par, nil)
            default:
                return .controlSymbol(first)
            }
        }

        // [MSFT-RTF] A control word is up to 32 letters, then an optional parameter of an optional hyphen and up to 10 digits,
        // then a delimiter. A space delimiter is part of the control word.
        let start = position
        while position < bytes.count && position - start < 32 && RtfTokenizer.isLetter(bytes[position]) {
            position += 1
        }
        let word = RtfKeyword.recognize(bytes[start..<position])

        var parameter: Int?
        let negative = position < bytes.count && bytes[position] == UInt8(ascii: "-") && position + 1 < bytes.count &&
            RtfTokenizer.isDigit(bytes[position + 1])
        if negative {
            position += 1
        }
        var digits = 0
        var value = 0
        while position < bytes.count && digits < 10 && RtfTokenizer.isDigit(bytes[position]) {
            value = value * 10 + Int(bytes[position] - 0x30)
            digits += 1
            position += 1
        }
        if digits > 0 {
            parameter = negative ? -value : value
        }

        if position < bytes.count && bytes[position] == UInt8(ascii: " ") {
            position += 1
        }

        // [MSFT-RTF] \binN is followed by N bytes of binary data.
        if word == .bin, let count = parameter, count > 0 {
            position = min(bytes.count, position + count)
            return .binary
        }

        return .controlWord(word, parameter)
    }
}

/// [MS-OXRTFEX] 2.2.3.2 Extracting Encapsulated HTML from RTF, and 2.2.3.3 Extracting Original Plain Text from RTF.
private struct ContentExtractor {
    /// What a group is, by its first control word.
    private enum Destination {
        /// Text that can be copied, if HTMLRTF does not suppress it.
        case normal
        /// [MS-OXRTFEX] 2.1.3.1.4 An \*\htmltag group, whose text is always copied.
        case htmlTag
        /// The font table, read for each font's code page.
        case fontTable
        /// A destination whose text is not copied.
        case skipped
    }

    private struct GroupState {
        var destination = Destination.normal
        /// [MS-OXRTFEX] 2.1.3.1.3 The state of the HTMLRTF control word transfers into groups and is restored when they end.
        var suppressed = false
        var font: Int?
        /// [MSFT-RTF] \ucN: how many characters follow a \uN for readers that cannot read it.
        var unicodeSkipCount = 1
        /// Whether no control word or text has been read in the group yet, so the next control word names its destination.
        var atStart = true
        /// Whether the group started with \*.
        var ignorable = false
    }

    private var tokenizer: RtfTokenizer
    /// What the RTF was made from. Only HTML has HTMLTAG groups and HTMLRTF regions: [MS-OXRTFEX] 2.1.3.3 RTF made from
    /// plain text MUST NOT use them.
    private let original: RtfEncapsulation
    private var stack = [GroupState()]
    private var defaultEncoding = String.Encoding.windowsCP1252
    private var fontCharsets = [Int: Int]()
    private var fontCodePages = [Int: Int]()
    private var definingFont: Int?
    /// [MSFT-RTF] \deffN: the font of text before any \fN.
    private var defaultFont: Int?
    private var skipRemaining = 0
    private var highSurrogate: UInt16?
    /// The font `cachedEncoding` is for (nil for the default code page), while `encodingCacheValid` is true.
    private var cachedFont: Int?
    private var cachedEncoding = String.Encoding.windowsCP1252
    private var encodingCacheValid = false

    private var output = ""
    private var pendingBytes = [UInt8]()
    private var pendingEncoding = String.Encoding.windowsCP1252

    init(_ rtf: [UInt8], original: RtfEncapsulation) {
        tokenizer = RtfTokenizer(rtf)
        self.original = original
    }

    mutating func extract() -> String {
        loop: while true {
            let token = tokenizer.next()
            switch token {
            case .end:
                break loop
            case .groupStart:
                var state = stack[stack.count - 1]
                state.atStart = true
                state.ignorable = false
                if state.destination == .fontTable {
                    definingFont = nil
                }
                stack.append(state)
                skipRemaining = 0
            case .groupEnd:
                if stack.count > 1 {
                    stack.removeLast()
                }
                skipRemaining = 0
            case .ignorableDestination:
                stack[stack.count - 1].ignorable = true
            case let .controlWord(word, parameter):
                controlWord(word, parameter)
            case let .controlSymbol(symbol):
                startGroupContent()
                if consumeSkip() {
                    continue
                }
                controlSymbol(symbol)
            case let .hexByte(byte):
                startGroupContent()
                if consumeSkip() {
                    continue
                }
                appendByte(byte)
            case var .text(range):
                startGroupContent()
                if skipRemaining > 0 {
                    let skipped = min(skipRemaining, range.count)
                    skipRemaining -= skipped
                    range = range.lowerBound + skipped..<range.upperBound
                }
                if !range.isEmpty && stack[stack.count - 1].destination != .fontTable {
                    appendBytes(tokenizer.bytes[range])
                }
            case .binary:
                startGroupContent()
            }
        }

        flush()
        return output
    }

    /// Ends a group's first token: a group whose first token is \* and not a known destination is skipped.
    private mutating func startGroupContent() {
        let state = stack[stack.count - 1]
        if state.atStart && state.ignorable {
            stack[stack.count - 1].destination = .skipped
        }
        stack[stack.count - 1].atStart = false
    }

    /// Whether this character is one of those that follow a \uN for readers that cannot read it.
    private mutating func consumeSkip() -> Bool {
        guard skipRemaining > 0 else {
            return false
        }

        skipRemaining -= 1
        return true
    }

    private var isCopying: Bool {
        let state = stack[stack.count - 1]
        switch state.destination {
        case .htmlTag:
            return true
        case .normal:
            return !state.suppressed
        case .fontTable, .skipped:
            return false
        }
    }

    private mutating func controlWord(_ word: RtfKeyword, _ parameter: Int?) {
        var state = stack[stack.count - 1]
        if state.atStart {
            state.atStart = false
            if state.ignorable {
                // [MS-OXRTFEX] 2.2.3.2 Ignore any ignorable destination groups other than the HTMLTAG destination group.
                // 2.1.3.1.5 The MHTMLTAG destination group SHOULD be skipped on de-encapsulation. Plain text has neither.
                let isHtmlTag = original == .html && word == .htmltag && state.destination != .skipped
                state.destination = isHtmlTag ? .htmlTag : .skipped
            } else if word == .fonttbl {
                state.destination = .fontTable
            } else if word == .skippedDestination {
                state.destination = .skipped
            }
            stack[stack.count - 1] = state
            if state.destination == .htmlTag {
                // [MS-OXRTFEX] 2.2.3.2 The reader SHOULD ignore any HTMLTagParameter fragment in an HTMLTAG control word.
                return
            }
        }

        switch word {
        case .ansicpg:
            if let parameter = parameter, let encoding = RtfCodePage.encoding(UInt32(truncatingIfNeeded: parameter)) {
                defaultEncoding = encoding
                encodingCacheValid = false
            }
            return
        case .mac:
            defaultEncoding = .macOSRoman
            encodingCacheValid = false
            return
        case .deff:
            defaultFont = parameter
            return
        case .f:
            if state.destination == .fontTable {
                definingFont = parameter
            } else {
                // [MS-OXRTFEX] 2.2.3.2 The reader SHOULD track the current font even when \fN is suppressed by HTMLRTF.
                stack[stack.count - 1].font = parameter
            }
            return
        case .fcharset:
            if let font = definingFont, let parameter = parameter {
                fontCharsets[font] = parameter
                encodingCacheValid = false
            }
            return
        case .cpg:
            if let font = definingFont, let parameter = parameter {
                fontCodePages[font] = parameter
                encodingCacheValid = false
            }
            return
        case .htmlrtf:
            // [MS-OXRTFEX] 2.1.3.1.3 \htmlrtf and \htmlrtf1 begin a region not copied; \htmlrtf0 ends it. In RTF made from
            // plain text it is a control word without a textual representation, which 2.2.3.3 ignores.
            if original == .html {
                stack[stack.count - 1].suppressed = parameter != 0
            }
            return
        case .uc:
            stack[stack.count - 1].unicodeSkipCount = max(0, parameter ?? 1)
            return
        default:
            break
        }

        if consumeSkip() {
            return
        }
        guard isCopying else {
            return
        }

        let inHtmlTag = stack[stack.count - 1].destination == .htmlTag
        switch word {
        case .par:
            appendText("\r\n")
        case .line:
            // [MS-OXRTFEX] 2.2.3.2 Outside an HTMLTAG group, \par and \line become CRLF. 2.1.3.1.4.2 lists only \par for
            // HTMLTAG groups, and other control words there SHOULD be ignored.
            if !inHtmlTag {
                appendText("\r\n")
            }
        case .tab:
            appendText("\t")
        case .lquote:
            appendText("\u{2018}")
        case .rquote:
            appendText("\u{2019}")
        case .ldblquote:
            appendText("\u{201C}")
        case .rdblquote:
            appendText("\u{201D}")
        case .bullet:
            appendText("\u{2022}")
        case .endash:
            appendText("\u{2013}")
        case .emdash:
            appendText("\u{2014}")
        case .u:
            if let parameter = parameter {
                appendUnicode(UInt16(truncatingIfNeeded: parameter))
                skipRemaining = stack[stack.count - 1].unicodeSkipCount
            }
        default:
            // [MS-OXRTFEX] 2.2.3.2 Any other RTF control words SHOULD be ignored.
            break
        }
    }

    private mutating func controlSymbol(_ symbol: UInt8) {
        guard isCopying else {
            return
        }

        switch symbol {
        case UInt8(ascii: "{"), UInt8(ascii: "}"), UInt8(ascii: "\\"):
            appendByte(symbol)
        case UInt8(ascii: "~"):
            appendText("\u{00A0}")
        case UInt8(ascii: "_"):
            appendText("\u{00AD}")
        default:
            // \- (an optional hyphen) and \: (an index subentry) are not text.
            break
        }
    }

    /// The encoding of text in the current group: [MS-OXRTFEX] 2.2.3.2 an HTMLTAG group's text is in the default code page,
    /// and other text is in the code page of the current font.
    private mutating func currentEncoding() -> String.Encoding {
        let state = stack[stack.count - 1]
        let font = state.destination == .htmlTag ? nil : state.font ?? defaultFont
        if encodingCacheValid && font == cachedFont {
            return cachedEncoding
        }

        cachedFont = font
        cachedEncoding = encoding(font: font)
        encodingCacheValid = true
        return cachedEncoding
    }

    private func encoding(font: Int?) -> String.Encoding {
        guard let font = font else {
            return defaultEncoding
        }

        if let codePage = fontCodePages[font], let encoding = RtfCodePage.encoding(UInt32(codePage)) {
            return encoding
        }
        if let charset = fontCharsets[font], let codePage = ContentExtractor.codePage(charset: charset),
           let encoding = RtfCodePage.encoding(codePage) {
            return encoding
        }

        return defaultEncoding
    }

    /// [MSFT-RTF] The code page of a \fcharsetN font, or nil to use the default code page.
    private static func codePage(charset: Int) -> UInt32? {
        switch charset {
        case 77: return 10000
        case 128: return 932
        case 129: return 949
        case 130: return 1361
        case 134: return 936
        case 136: return 950
        case 161: return 1253
        case 162: return 1254
        case 163: return 1258
        case 177: return 1255
        case 178: return 1256
        case 186: return 1257
        case 204: return 1251
        case 222: return 874
        case 238: return 1250
        case 254: return 437
        case 255: return 850
        default: return nil
        }
    }

    private mutating func appendByte(_ byte: UInt8) {
        appendBytes(CollectionOfOne(byte))
    }

    private mutating func appendBytes<Bytes: Collection>(_ bytes: Bytes) where Bytes.Element == UInt8 {
        guard isCopying else {
            return
        }

        if highSurrogate != nil {
            flush()
        }
        let encoding = currentEncoding()
        if encoding != pendingEncoding {
            flush()
            pendingEncoding = encoding
        }
        pendingBytes.append(contentsOf: bytes)
    }

    private mutating func appendText(_ text: String) {
        flush()
        output += text
    }

    /// Decodes the bytes read so far. Bytes not valid in their code page are read as Windows-1252, which decodes any bytes.
    private mutating func flushBytes() {
        guard !pendingBytes.isEmpty else {
            return
        }

        // Every code page here but ISO-2022-JP reads bytes below 0x80 as ASCII, which is also UTF-8.
        if pendingEncoding != .iso2022JP && !pendingBytes.contains(where: { $0 >= 0x80 }) {
            output += String(decoding: pendingBytes, as: UTF8.self)
        } else if pendingEncoding == .windowsCP1252 {
            output += Windows1252.decode(pendingBytes)
        } else {
            output += String(data: Data(pendingBytes), encoding: pendingEncoding) ?? Windows1252.decode(pendingBytes)
        }
        pendingBytes.removeAll(keepingCapacity: true)
    }

    /// Appends a \uN character. N is a signed 16-bit UTF-16 code unit, and a character outside the Basic Multilingual Plane
    /// is a surrogate pair of two \uN.
    private mutating func appendUnicode(_ unit: UInt16) {
        flushBytes()
        if highSurrogate != nil && !UTF16.isTrailSurrogate(unit) {
            output += "\u{FFFD}"
            highSurrogate = nil
        }
        if UTF16.isLeadSurrogate(unit) {
            highSurrogate = unit
            return
        }

        if let high = highSurrogate, UTF16.isTrailSurrogate(unit) {
            output += String(decoding: [high, unit], as: UTF16.self)
        } else {
            output += String(decoding: [unit], as: UTF16.self)
        }
        highSurrogate = nil
    }

    /// Decodes the bytes read so far, and ends an unpaired high surrogate.
    private mutating func flush() {
        if highSurrogate != nil {
            output += "\u{FFFD}"
            highSurrogate = nil
        }
        flushBytes()
    }
}
