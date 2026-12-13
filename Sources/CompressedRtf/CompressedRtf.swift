//
//  CompressedRtf.swift
//
//
//  Created by Hugh Bellamy on 12/10/2020.
//

import DataStream
import Foundation

public struct CompressedRtf: Sendable {
    private static let circularDictionaryMaxLength = 0x1000
    /// The initial dictionary, padded to its full size.
    private static let initialDictionary: [UInt8] = {
        var dictionary = [UInt8](repeating: 0, count: circularDictionaryMaxLength)
        dictionary.replaceSubrange(0..<initialDictionaryPrefix.count, with: initialDictionaryPrefix)
        return dictionary
    }()
    private static let initialDictionaryLength = initialDictionaryPrefix.count
    private static let initialDictionaryPrefix: [UInt8] = {
        /// [MS-OXRTFCP] 2.1.2 Initialization
        /// [MS-OXRTFCP] 2.1.2.1 Dictionary
        /// The writer MUST initialize the dictionary (starting at offset 0) with the following ASCII string:
        var s = ""
        s += #"{\rtf1\ansi\mac\deff0\deftab720{\fonttbl;}"#
        s += #"{\f0\fnil \froman \fswiss \fmodern \fscript "#
        s += #"\fdecor MS Sans SerifSymbolArialTimes New RomanCourier{\colortbl\red0\green0\blue0"#
        s += "\r\n"
        s += #"\par \pard\plain\f0\fs20\b\i\u\tab\tx"#
        return [UInt8](s.data(using: .ascii)!)
    }()
    
    public static func decompress(data: [UInt8]) throws -> String {
        return try decompress(data: Data(data))
    }

    public static func decompress(data: Data) throws -> String {
        let bytes = try decompressBytes(data: data)
        // RTF is meant to be 7-bit, but writers do emit raw 8-bit bytes in the document's
        // \ansicpg code page. Callers that need that code page should use decompressBytes(data:).
        return String(bytes: bytes, encoding: .ascii)
            ?? String(bytes: bytes, encoding: .windowsCP1252)
            // Latin-1 maps every byte, so this can't fail.
            ?? String(bytes.map { Character(Unicode.Scalar($0)) })
    }
    
    public static func decompressBytes(data: Data) throws -> [UInt8] {
        var dataStream = DataStream(data)
        let header = try CompressedRtfHeader(data: &dataStream)

        /// [MS-OXRTFCP] 2.2.3 Processing Rules
        /// If the decompression process, as defined in section 2.2, terminates prior to the end of the input, then
        /// the remainder of the input (the PADDING field, as specified in section 2.1.3.1.1,) MUST be included
        /// in the value of the CRC field, as specified in section 2.1.3.1.1. After this is done, if the computed value
        /// of the CRC field does not equal that which is specified in the CRC field of the header, then the reader
        /// MUST treat the input as corrupt.
        switch header.compType {
        case .uncompressed:
            /// [MS-OXRTFCP] 2.2.3.1 Decompressing Input of COMPTYPE UNCOMPRESSED
            /// When the COMPTYPE field is set to UNCOMPRESSED, the reader SHOULD read all bytes until the end
            /// of the stream is reached, regardless of the value of the RAWSIZE field. Or, the reader MAY read the
            /// number of bytes specified by the RAWSIZE field from the input (the Header field) and write them to
            /// the output. The COMPTYPE, RAWSIZE and Header fields are specified in section 2.1.3.1.1.
            /// The reader MUST NOT validate the value of the CRC field.
            return try dataStream.readBytes(count: dataStream.remainingCount)
        case .compressed:
            /// [MS-OXRTFCP] 2.2.3.2 Decompressing Input of COMPTYPE COMPRESSED
            /// If at any point during the steps specified in this section, the end of the input is reached before the
            /// termination of decompression, then the reader MUST treat the input as corrupt.
            /// When the COMPTYPE field is set to COMPRESSED, the decompression process is a straightforward
            /// loop, as follows:
            /// - Read the CONTROL field, as specified in section 2.1.3.1.1, from the input.
            /// - Starting with the  lowest bit (the 0x01 bit) in the CONTROL field, test each bit and carry out the
            /// actions as follows.
            /// - After all bits in the CONTROL field have been tested, read another value of a CONTROL field
            /// from the input and repeat the bit-testing process.
            /// For each bit, the reader MUST evaluate its value and complete the corresponding steps as specified in
            /// this section.
            /// [MS-OXRTFCP] 2.1.3.1.1: COMPSIZE is the size of the data after the COMPSIZE field, so the
            /// input ends COMPSIZE + 4 bytes from the start. Anything after that isn't part of it.
            let end = Int(header.compSize) + 4
            guard end <= data.count else {
                throw RtfDecompressorError.corrupted
            }

            /// [MS-OXRTFCP] 2.2.3: the CRC covers every byte after the header up to the end of the input,
            /// including any padding after the end of the compressed data. A mismatch MUST be treated as corrupt.
            return try data.withUnsafeBytes { (buffer: UnsafeRawBufferPointer) in
                let input = UnsafeRawBufferPointer(rebasing: buffer[CompressedRtfHeader.headerSize..<end])

                /// [MS-OXRTFCP] 2.2.3: the CRC covers every byte after the header up to the end of the input,
                /// including any padding after the end of the compressed data. A mismatch MUST be treated as corrupt.
                let crc = CompressedRtfCrc.compute(input)
                guard crc == header.crc else {
                    throw RtfDecompressorError.invalidCrc(expected: header.crc, actual: crc)
                }

                return try decompress(compressed: input, rawSize: Int(header.rawSize))
            }
        }
    }

    /// [MS-OXRTFCP] 2.2.3.2: decompresses the data after the header. The steps are numbered as in the spec.
    private static func decompress(compressed input: UnsafeRawBufferPointer, rawSize: Int) throws -> [UInt8] {
        let mask = circularDictionaryMaxLength - 1
        var dictionary = initialDictionary
        var writeOffset = initialDictionaryLength
        // The output, written through a pointer: appending to an array byte by byte is much slower.
        // RAWSIZE isn't validated, so start with no more than the input could expand to (each 2-byte
        // dictionary reference produces at most 17 bytes), and grow if RAWSIZE was too small.
        var capacity = max(17, min(rawSize, input.count * 9))
        var output = UnsafeMutablePointer<UInt8>.allocate(capacity: capacity)
        defer { output.deallocate() }
        var count = 0
        func reserve(_ needed: Int) {
            guard count + needed > capacity else {
                return
            }

            capacity = max(capacity * 2, count + needed)
            let grown = UnsafeMutablePointer<UInt8>.allocate(capacity: capacity)
            grown.moveInitialize(from: output, count: count)
            output.deallocate()
            output = grown
        }

        var position = 0
        let finished = try dictionary.withUnsafeMutableBufferPointer { dictionary -> Bool in
            // Read a CONTROL byte, then test each bit from the lowest. Reaching the end of the input
            // before the end-of-stream reference means the input is corrupt.
            while position < input.count {
                let control = input[position]
                position += 1

                for bit in 0..<8 {
                    if control & (1 << bit) == 0 {
                        // Bit 0:
                        // 1. Read a 1-byte literal from the input and write it to the output.
                        // 2. Set the byte in the dictionary at the current write offset to the literal from step 1.
                        // 3. Increment the write offset, wrapping as appropriate.
                        guard position < input.count else {
                            throw RtfDecompressorError.corrupted
                        }

                        let value = input[position]
                        position += 1
                        reserve(1)
                        output[count] = value
                        count += 1
                        dictionary[writeOffset] = value
                        writeOffset = (writeOffset + 1) & mask
                    } else {
                        // Bit 1:
                        // 1. Read a 16-bit dictionary reference from the input in big-endian byte-order.
                        guard position + 1 < input.count else {
                            throw RtfDecompressorError.corrupted
                        }

                        let token = Int(input[position]) << 8 | Int(input[position + 1])
                        position += 2

                        // 2. Extract the offset from the dictionary reference.
                        // 3. If it equals the dictionary's write offset, decompression is complete.
                        let offset = token >> 4
                        if offset == writeOffset {
                            return true
                        }

                        // 4. Set the dictionary's read offset to offset.
                        // 5. The actual length is the length in the reference plus 2.
                        // 6-10. Copy that many bytes from the read offset to the output and to the write offset,
                        // one at a time: the two ranges can overlap.
                        var readOffset = offset
                        let length = (token & 0xF) + 2
                        reserve(length)
                        for _ in 0..<length {
                            let byte = dictionary[readOffset]
                            output[count] = byte
                            count += 1
                            readOffset = (readOffset + 1) & mask
                            dictionary[writeOffset] = byte
                            writeOffset = (writeOffset + 1) & mask
                        }
                    }
                }
            }

            return false
        }

        guard finished else {
            throw RtfDecompressorError.corrupted
        }

        return Array(UnsafeBufferPointer(start: output, count: count))
    }
}
