# ``CompressedRtf``

Decompress the RTF body of an Outlook message, and extract the HTML or text it was made from.

## Overview

Outlook and Exchange store a message's formatted body as compressed RTF, the PidTagRtfCompressed property. ``CompressedRtf/CompressedRtf`` decompresses it, following [MS-OXRTFCP](https://learn.microsoft.com/en-us/openspecs/exchange_server_protocols/ms-oxrtfcp). An HTML or plain-text message's body is often stored only this way, with the original wrapped inside the RTF: ``EncapsulatedRtf`` extracts it, following [MS-OXRTFEX](https://learn.microsoft.com/en-us/openspecs/exchange_server_protocols/ms-oxrtfex).

```swift
let rtf = try CompressedRtf.decompressBytes(data: compressed)

switch EncapsulatedRtf.encapsulation(of: rtf) {
case .html?:
    print(EncapsulatedRtf.html(from: rtf)!)
case .text?:
    print(EncapsulatedRtf.text(from: rtf)!)
case nil:
    print("RTF")
}
```

## Topics

### Decompressing

- ``CompressedRtf/CompressedRtf``
- ``RtfDecompressorError``

### Extracting HTML and text

- ``EncapsulatedRtf``
- ``RtfEncapsulation``
