//
//  Windows1252.swift
//
//
//  Created by Hugh Bellamy on 13/12/2026.
//

/// Windows-1252, decoded here rather than by Foundation: swift-corelibs-foundation before Swift 6 decodes bytes 0x80-0x9F
/// wrongly on Linux.
internal enum Windows1252 {
    /// The characters of bytes 0x80-0x9F. The five bytes Windows-1252 leaves undefined (0x81, 0x8D, 0x8F, 0x90 and 0x9D) are read
    /// as ISO 8859-1 reads them, so that every byte decodes.
    private static let high: [UInt16] = [
        0x20AC, 0x0081, 0x201A, 0x0192, 0x201E, 0x2026, 0x2020, 0x2021, 0x02C6, 0x2030, 0x0160, 0x2039, 0x0152, 0x008D, 0x017D, 0x008F,
        0x0090, 0x2018, 0x2019, 0x201C, 0x201D, 0x2022, 0x2013, 0x2014, 0x02DC, 0x2122, 0x0161, 0x203A, 0x0153, 0x009D, 0x017E, 0x0178,
    ]

    /// Decodes any bytes.
    static func decode<Bytes: Collection>(_ bytes: Bytes) -> String where Bytes.Element == UInt8 {
        var scalars = String.UnicodeScalarView()
        for byte in bytes {
            if byte >= 0x80 && byte <= 0x9F {
                scalars.append(Unicode.Scalar(high[Int(byte - 0x80)])!)
            } else {
                scalars.append(Unicode.Scalar(byte))
            }
        }

        return String(scalars)
    }
}
