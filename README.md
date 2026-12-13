# CompressedRtf

Swift implementations of the two algorithms for the RTF body of an Outlook or Exchange message (PidTagRtfCompressed):

- RTF decompression, [MS-OXRTFCP](https://learn.microsoft.com/en-us/openspecs/exchange_server_protocols/ms-oxrtfcp).
- Extracting the HTML or plain text that the RTF was made from, [MS-OXRTFEX](https://learn.microsoft.com/en-us/openspecs/exchange_server_protocols/ms-oxrtfex). Outlook often stores an HTML message's body only this way.

## Installation

```swift
.package(url: "https://github.com/hughbe/CompressedRtf", from: "1.3.0")
```

## Usage

```swift
import CompressedRtf

// PidTagRtfCompressed, from a .msg or .pst file.
let rtf = try CompressedRtf.decompressBytes(data: compressed)

switch EncapsulatedRtf.encapsulation(of: rtf) {
case .html?:
    // The original HTML, decoded with the RTF's code pages.
    print(EncapsulatedRtf.html(from: rtf)!)
case .text?:
    // The original plain text, decoded with the RTF's code pages.
    print(EncapsulatedRtf.text(from: rtf)!)
case nil:
    print("RTF")
}
```

`CompressedRtf.decompress(data:)` returns the RTF as a string instead of bytes. Decompression throws `RtfDecompressorError` for data that is not compressed RTF or is damaged ([MS-OXRTFCP] 2.2.3).

HTML extraction follows [MS-OXRTFEX] 2.2.3: it reads `\htmltag` groups and text outside `\htmlrtf` regions, skips `\mhtmltag` and other destinations, and decodes `\'hh` escapes with the code page of the current font or the document. The result is the original HTML, apart from changes the RTF writer made: Outlook can drop a `<meta charset>` tag and change insignificant whitespace.

Plain text extraction follows [MS-OXRTFEX] 2.2.3.3: it copies the text, turns `\par` and `\line` into CRLF and `\tab` into a tab, ignores formatting control words and destinations such as the font table, and decodes escapes the same way. The result is the original text, apart from changes the RTF writer made: Exchange and Aspose.Email leave out the final line break, so a message whose PidTagBody ends with CRLF gives text without it.
