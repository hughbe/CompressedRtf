//
//  EncapsulatedRtfTests.swift
//
//
//  Created by Hugh Bellamy on 13/12/2026.
//

@testable import CompressedRtf
import Foundation
import XCTest

final class EncapsulatedRtfTests: XCTestCase {
    private func html(_ rtf: String) -> String? {
        return EncapsulatedRtf.html(from: Array(rtf.utf8))
    }

    private func encapsulated(_ body: String, header: String = "\\ansi\\ansicpg1252\\fromhtml1 \\deff0") -> String {
        return "{\\rtf1\(header){\\fonttbl{\\f0\\fswiss Arial;}{\\f1\\fcharset204 Arial Cyr;}}" +
            "{\\colortbl\\red0\\green0\\blue0;}\\uc1\\pard\\plain\\f0\\fs20 \(body)}"
    }

    // MARK: - A message body

    func testHtmlFromACompressedRtfBody() throws {
        // PidTagRtfCompressed of an HTML message that Outlook stored only as RTF.
        let compressed = Data(base64Encoded:
            "FQEAAPoBAABMWkZ17crQCgMACgByY3BnMTI1gjIDQ2h0bWwxAzH4YmlkBAADMAEDAfcKgP8CpAPkBxMCgBCDAFAEVghVnweyEbUO" +
            "UQMBAgBjaArAcHNldDIGAAbDEbUzewRGFEcwErwRwwjvCfc72xivDjA1EbIMYGMAUAsJmQFkMzYW4AulNCAQggwqXA6yAZBnOTYg" +
            "EjwPUHYgD1ByPSKAYXV0byI+fR3TPQAhIAAAH6UW4B2pNjQjH48gkkp1cwVAYSDOdAeQBUAfQCBnFLAjMB0DoGUAwAMRA/B0aCBB" +
            "AiBlIGNjIBiwY/cFIAiQAjAuHakBwCGnCqInIacKcR2LMTAdYDwv/x6RH3knuB18HNEKshfALJA=")!
        let rtf = try CompressedRtf.decompressBytes(data: compressed)
        XCTAssertEqual(.html, EncapsulatedRtf.encapsulation(of: rtf))
        XCTAssertEqual(.html, EncapsulatedRtf.encapsulation(of: Data(rtf)))
        let html = "<div dir=\"auto\">Just a test to get an email with one cc recipient.</div>\r\n"
        XCTAssertEqual(html, EncapsulatedRtf.html(from: rtf))
        XCTAssertEqual(html, EncapsulatedRtf.html(from: Data(rtf)))
    }

    // MARK: - [MS-OXRTFEX] 2.2.3.1 Recognizing RTF Containing Encapsulation

    func testRecognizesEncapsulation() {
        XCTAssertEqual(.html, EncapsulatedRtf.encapsulation(of: Array("{\\rtf1\\ansi\\fromhtml1 \\deff0}".utf8)))
        XCTAssertEqual(.text, EncapsulatedRtf.encapsulation(of: Array("{\\rtf1\\ansi\\ansicpg1252\\fromtext \\deff0}".utf8)))

        // 2.1.3.1.2 This control word MUST be \fromhtml1. Any other form will not be considered encapsulated.
        XCTAssertNil(EncapsulatedRtf.encapsulation(of: Array("{\\rtf1\\ansi\\fromhtml \\deff0}".utf8)))
        XCTAssertNil(EncapsulatedRtf.encapsulation(of: Array("{\\rtf1\\ansi\\fromhtml0 \\deff0}".utf8)))

        // There are any RTF tokens besides "{" or a control word within the first 10 tokens.
        XCTAssertNil(EncapsulatedRtf.encapsulation(of: Array("{\\rtf1 Hello\\fromhtml1}".utf8)))

        // There is no FROMHTML or FROMTEXT control word within the first 10 tokens.
        let late = "{\\rtf1" + String(repeating: "\\ansi", count: 10) + "\\fromhtml1}"
        XCTAssertNil(EncapsulatedRtf.encapsulation(of: Array(late.utf8)))

        // The document must start with "{\rtf1".
        XCTAssertNil(EncapsulatedRtf.encapsulation(of: Array("{\\rtf\\fromhtml1}".utf8)))
        XCTAssertNil(EncapsulatedRtf.encapsulation(of: []))
    }

    // MARK: - [MS-OXRTFEX] 2.2.3.2 Extracting Encapsulated HTML from RTF

    func testHtmlTagGroups() {
        // The HTMLTagParameter is ignored, and the CONTENT is copied.
        XCTAssertEqual("<p>Hi</p>", html(encapsulated("{\\*\\htmltag64}{\\*\\htmltag84 <p>}Hi{\\*\\htmltag92 </p>}")))
        // CONTENT that starts with a digit is separated from the parameter by a space.
        XCTAssertEqual("1 &lt; 2", html(encapsulated("{\\*\\htmltag 1 &lt; 2}")))
    }

    func testHtmlRtfRegionsAreNotCopied() {
        XCTAssertEqual("<b>bold</b>", html(encapsulated("{\\*\\htmltag84 <b>}\\htmlrtf {\\b \\htmlrtf0 bold\\htmlrtf }\\htmlrtf0 {\\*\\htmltag92 </b>}")))
        // \htmlrtf1 is the same as \htmlrtf.
        XCTAssertEqual("a", html(encapsulated("a\\htmlrtf1 b\\htmlrtf0 ")))
    }

    func testHtmlRtfStateIsScopedToGroups() {
        // 2.1.3.1.3 The state MUST transfer when entering groups and be restored when exiting groups.
        XCTAssertEqual("acd", html(encapsulated("a{\\htmlrtf b}c\\htmlrtf {\\htmlrtf0 d}e\\htmlrtf0 ")))
    }

    func testHtmlTagContentIsCopiedInsideHtmlRtf() {
        // HTMLRTF suppresses text outside HTMLTAG groups.
        XCTAssertEqual("<br>", html(encapsulated("\\htmlrtf x{\\*\\htmltag116 <br>}y\\htmlrtf0 ")))
    }

    func testOtherDestinationsAreSkipped() {
        // 2.1.3.1.5 The MHTMLTAG destination group SHOULD be skipped; so are other ignorable destinations and standard
        // destinations without visible text.
        XCTAssertEqual("<img src=\"cid:a\">",
                       html(encapsulated("{\\*\\mhtmltag84 <img src=\"cid:a\">}{\\*\\htmltag84 <img src=\"cid:a\">}" +
                                         "{\\*\\generator Writer;}{\\*\\unknown text}{\\info{\\title T}}")))
    }

    func testControlWords() {
        // Outside HTMLTAG groups, \par and \line become CRLF and \tab a tab; other control words are ignored.
        XCTAssertEqual("a\r\nb\r\nc\td", html(encapsulated("a\\par b\\line c\\tab d\\b\\i\\fs24 ")))
        // In HTMLTAG groups, 2.1.3.1.4.2 maps \par to CRLF and \tab to a tab; \line is ignored.
        XCTAssertEqual("<a\r\n\tb>", html(encapsulated("{\\*\\htmltag0 <a\\par \\tab b\\line >}")))
    }

    func testEscapes() {
        // 2.1.3.1.4.2: \{ \} \\, the quote and dash control words, \~ and \_.
        XCTAssertEqual("{}\\\u{2018}\u{2019}\u{201C}\u{201D}\u{2022}\u{2013}\u{2014}\u{00A0}\u{00AD}",
                       html(encapsulated("\\{\\}\\\\\\lquote \\rquote \\ldblquote \\rdblquote \\bullet \\endash \\emdash \\~\\_")))
        // An optional hyphen is not text, and line breaks in the RTF source are ignored.
        XCTAssertEqual("ab", html(encapsulated("a\\-\r\nb")))
    }

    func testHexEscapesUseTheCodePage() {
        // In HTMLTAG groups, the default code page (\ansicpg).
        XCTAssertEqual("é", html(encapsulated("{\\*\\htmltag0 \\'e9}")))
        // Windows-1252's 0x80-0x9F, which are not ISO 8859-1.
        XCTAssertEqual("\u{201C}5 \u{20AC}\u{201D}", html(encapsulated("{\\*\\htmltag0 \\'935 \\'80\\'94}")))
        XCTAssertEqual("й", html(encapsulated("{\\*\\htmltag0 \\'e9}", header: "\\ansi\\ansicpg1251\\fromhtml1 \\deff0")))
        // Outside them, the current font's code page: \f1 is \fcharset204, Windows-1251.
        XCTAssertEqual("Пр", html(encapsulated("{\\f1 \\'cf\\'f0}")))
        // \fN is tracked even inside HTMLRTF.
        XCTAssertEqual("Пр", html(encapsulated("\\htmlrtf \\f1 \\htmlrtf0 \\'cf\\'f0")))
    }

    func testUnicodeEscapes() {
        // \uN with \uc1 skips one following character, which can be a \'hh.
        XCTAssertEqual("\u{2019}s", html(encapsulated("\\u8217\\'92s")))
        XCTAssertEqual("\u{2019}s", html(encapsulated("\\u8217?s")))
        // \uc0 skips nothing, \uc2 two.
        XCTAssertEqual("\u{2019}?s", html(encapsulated("{\\uc0\\u8217?s}")))
        XCTAssertEqual("\u{2019}s", html(encapsulated("{\\uc2\\u8217??s}")))
        // A negative N is a 16-bit value, and a surrogate pair is one character.
        XCTAssertEqual("\u{FFFD}", html(encapsulated("\\u-3?")))
        XCTAssertEqual("😇", html(encapsulated("\\u-10179?\\u-8697?")))
        // An unpaired surrogate becomes U+FFFD.
        XCTAssertEqual("\u{FFFD}a", html(encapsulated("\\u-10179?a")))
        XCTAssertEqual("\u{FFFD}a\u{2019}", html(encapsulated("\\u-10179?a\\u8217?")))
    }

    func testBinaryData() {
        // \binN is followed by N bytes that are not text, even if they look like RTF.
        XCTAssertEqual("ab", html(encapsulated("a{\\pict\\bin3 }{x}b")))
        XCTAssertEqual("ab", html(encapsulated("a\\htmlrtf {\\bin2 {{}\\htmlrtf0 b")))
    }

    func testNotEncapsulated() {
        XCTAssertNil(html("{\\rtf1\\ansi\\deff0 Hello}"))
        XCTAssertNil(html(encapsulated("x", header: "\\ansi\\fromtext \\deff0")))
    }

    func testDamagedRtf() {
        // Unbalanced groups, a truncated escape and a control word at the end do not stop extraction.
        XCTAssertEqual("ab", html("{\\rtf1\\fromhtml1 a}}}b"))
        XCTAssertEqual("a", html("{\\rtf1\\fromhtml1 a\\'"))
        XCTAssertEqual("a", html("{\\rtf1\\fromhtml1 a\\"))
        XCTAssertEqual("", html("{\\rtf1\\fromhtml1 {{{{"))
    }

    // MARK: - [MS-OXRTFEX] 2.2.3.3 Extracting Original Plain Text from RTF

    private func text(_ rtf: String) -> String? {
        return EncapsulatedRtf.text(from: Array(rtf.utf8))
    }

    private func fromText(_ body: String, header: String = "\\ansi\\fbidis\\ansicpg1252\\deff0\\deftab720\\fromtext") -> String {
        return "{\\rtf1\(header){\\fonttbl{\\f0\\fswiss\\fcharset0 Times New Roman;}{\\f1\\fswiss\\fcharset204 Arial Cyr;}}\r\n" +
            "{\\colortbl;\\red192\\green192\\blue192;}\r\n{\\*\\generator Microsoft Exchange Server;}\r\n" +
            "{\\*\\formatConverter converted from text;}\r\n\\viewkind5\\viewscale100\r\n" +
            "{\\*\\bkmkstart BM_BEGIN}\\pard\\plain\\f0 \(body)}"
    }

    func testTextFromAnRtfBody() {
        // The RTF body of a message Aspose.Email wrote, whose PidTagBody is "This message is created by Aspose.Email\r\n".
        // The writer did not end the RTF with \par, which 2.2.3.3 allows: the text is the original apart from the writer's
        // changes.
        let rtf = "{\\rtf1\\ansi\\fbidis\\ansicpg1252\\deff0\\deftab720\\fromtext{\\fonttbl{\\f0\\fswiss\\fcharset0 Times New Roman;}" +
            "{\\f1\\fswiss\\fcharset2\r\nSymbol;}}\r\n{\\colortbl;\\red192\\green192\\blue192;}\r\n\\viewkind5\\viewscale100\r\n" +
            "{\\*\\bkmkstart BM_BEGIN}\\pard\\ql\\plain\\fs20\\f0{This message is created by Aspose.Email}}"
        XCTAssertEqual(.text, EncapsulatedRtf.encapsulation(of: Array(rtf.utf8)))
        XCTAssertEqual("This message is created by Aspose.Email", EncapsulatedRtf.text(from: Array(rtf.utf8)))
        XCTAssertEqual("This message is created by Aspose.Email", EncapsulatedRtf.text(from: Data(rtf.utf8)))
        XCTAssertNil(EncapsulatedRtf.html(from: Array(rtf.utf8)))

        // An empty body, as Exchange writes it.
        XCTAssertEqual("", text(fromText("")))
    }

    func testTextControlWords() {
        // \par and \line become CRLF and \tab a tab. Formatting control words, which have no textual representation, are ignored.
        XCTAssertEqual("a\r\nb\r\nc\td", text(fromText("a\\par b\\line c\\tab d\\b\\i\\fs24 \\ql\\pard ")))
        // So are the font table, the color table and ignorable destinations such as \*\generator and \*\bkmkstart.
        XCTAssertEqual("x", text(fromText("{\\*\\bkmkend BM_BEGIN}{\\info{\\title T}}x")))
        // A backslash before a line break in the RTF source is a \par; a bare line break is not text.
        XCTAssertEqual("a\r\nb", text(fromText("a\\\r\nb")))
        XCTAssertEqual("ab", text(fromText("a\r\nb")))
    }

    func testTextEscapes() {
        // \{ \} \\ are text, as are the quote and dash control words, \~ and \_.
        XCTAssertEqual("{}\\\u{2018}\u{2019}\u{201C}\u{201D}\u{2022}\u{2013}\u{2014}\u{00A0}\u{00AD}",
                       text(fromText("\\{\\}\\\\\\lquote \\rquote \\ldblquote \\rdblquote \\bullet \\endash \\emdash \\~\\_")))
        // \'hh is in the current font's code page, or the document's.
        XCTAssertEqual("é", text(fromText("\\'e9")))
        XCTAssertEqual("Пр", text(fromText("{\\f1 \\'cf\\'f0}")))
        XCTAssertEqual("й", text(fromText("\\'e9", header: "\\ansi\\ansicpg1251\\fromtext")))
        // \uN is a UTF-16 code unit, followed by \ucN characters for readers that cannot read it.
        XCTAssertEqual("\u{2019}s 😇", text(fromText("\\u8217?s \\u-10179?\\u-8697?")))
    }

    /// Double-byte and other code pages that Foundation decodes on Apple platforms and iconv on Linux.
    func testEastAsianAndOtherCodePages() {
        XCTAssertEqual("详细", text(fromText("\\'cf\\'ea\\'cf\\'b8", header: "\\ansi\\ansicpg936\\fromtext")))
        XCTAssertEqual("日本", text(fromText("\\'93\\'fa\\'96\\'7b", header: "\\ansi\\ansicpg932\\fromtext")))
        XCTAssertEqual("한국", text(fromText("\\'c7\\'d1\\'b1\\'b9", header: "\\ansi\\ansicpg949\\fromtext")))
        XCTAssertEqual("台灣", text(fromText("\\'a5\\'78\\'c6\\'57", header: "\\ansi\\ansicpg950\\fromtext")))
        XCTAssertEqual("Ελλάδα", text(fromText("\\'c5\\'eb\\'eb\\'dc\\'e4\\'e1", header: "\\ansi\\ansicpg1253\\fromtext")))
        XCTAssertEqual("שלום", text(fromText("\\'f9\\'ec\\'e5\\'ed", header: "\\ansi\\ansicpg1255\\fromtext")))
        XCTAssertEqual("<p>详细</p>", html(encapsulated("{\\*\\htmltag0 <p>}\\'cf\\'ea\\'cf\\'b8{\\*\\htmltag0 </p>}",
                                                     header: "\\ansi\\ansicpg936\\fromhtml1 \\deff0")))
        // A font's \\fcharset134 is code page 936, whatever the default code page.
        let rtf = "{\\rtf1\\ansi\\ansicpg1252\\fromtext \\deff0{\\fonttbl{\\f0\\fswiss Arial;}{\\f1\\fcharset134 SimSun;}}" +
            "a{\\f1 \\'cf\\'ea}b}"
        XCTAssertEqual("a详b", text(rtf))
    }

    func testTextHasNoHtmlTagsOrHtmlRtf() {
        // 2.1.3.3 RTF made from plain text MUST NOT use HTMLTAG groups. An ignorable \*\htmltag group is skipped like any
        // other, and \htmlrtf, which only has meaning in encapsulated HTML, is a control word without text.
        XCTAssertEqual("ab", text(fromText("a{\\*\\htmltag84 <p>}\\htmlrtf b\\htmlrtf0 ")))
    }

    func testTextIsOnlyExtractedFromRtfMadeFromText() {
        XCTAssertNil(text("{\\rtf1\\ansi\\deff0 Hello}"))
        XCTAssertNil(text(encapsulated("<p>x</p>")))
        XCTAssertNil(text("{\\rtf1 Hello\\fromtext}"))
        XCTAssertNil(EncapsulatedRtf.text(from: [UInt8]()))
    }

    func testDamagedTextRtf() {
        XCTAssertEqual("ab", text("{\\rtf1\\fromtext a}}}b"))
        XCTAssertEqual("a", text("{\\rtf1\\fromtext a\\'"))
        XCTAssertEqual("", text("{\\rtf1\\fromtext {{{{"))
    }
}
