//
//  CompressedRtf.swift
//
//
//  Created by Hugh Bellamy on 12/10/2020.
//

import DataStream
import Foundation
import BitField

public struct CompressedRtf {
    private static let circularDictionaryMaxLength = 0x1000
    private static var initialDictionary: [UInt8] = {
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
            let crc = CompressedRtfCrc.compute(data.prefix(end).dropFirst(CompressedRtfHeader.headerSize))
            guard crc == header.crc else {
                throw RtfDecompressorError.invalidCrc(expected: header.crc, actual: crc)
            }

            dataStream = DataStream(Data(data.prefix(end)))
            dataStream.position = CompressedRtfHeader.headerSize

            var dictionary = [UInt8](repeating: 0, count: circularDictionaryMaxLength)
            let initialLength = initialDictionary.count
            dictionary.replaceSubrange(0..<initialLength, with: initialDictionary)
            
            var writeOffset = initialLength
            var result = [UInt8]()

            while dataStream.remainingCount > 0 {
                guard var controlByte = try? dataStream.readBits() as BitFieldReader<UInt8> else {
                    throw RtfDecompressorError.corrupted
                }
                
                for _ in 0..<8 {
                    // If the value of the bit is zero:
                    // 1. Read a 1-byte literal from the input and write it to the output.
                    // 2. Set the byte in the dictionary at the current write offset to the literal from step 1.
                    // 3. Increment the write offset and update the end offset, as appropriate, as specified in section 2.1.3.1.4.
                    if !controlByte.readBit() {
                        guard let value = try? dataStream.read() as UInt8 else {
                            throw RtfDecompressorError.corrupted
                        }
    
                        result.append(value)
                        dictionary[writeOffset] = value
                        writeOffset = (writeOffset + 1) % circularDictionaryMaxLength
                    } else {
                        // If the value of the bit is 1:
                        // 1. Read a 16-bit dictionary reference from the input in big-endian byte-order.
                        guard let loWord = try? dataStream.read() as UInt8, let hiWord = try? dataStream.read() as UInt8 else {
                            throw RtfDecompressorError.corrupted
                        }
                        
                        let token = Int(loWord) << 8 | Int(hiWord)
                        
                        // 2. Extract the offset from the dictionary reference, as specified in section 2.1.3.1.5.
                        let offset = (token >> 4) & 0b111111111111
                        
                        // 3. Compare the offset to the dictionary's write offset. If they are equal, then the decompression is
                        // complete; exit the decompression loop. If they are not equal, continue to the next step.
                        if offset == writeOffset {
                            return result
                        }
                        
                        // 4. Set the dictionary's read offset to offset.
                        var readOffset = offset
                        
                        // 5. Extract the length from the dictionary reference and calculate the actual length by adding 2 to the
                        // length that is extracted from the dictionary reference.
                        let length = token & 0b1111
                        let actualLength = length + 2
                        
                        // 6. Read a byte from the current dictionary read offset and write it to the output.
                        for _ in 0..<actualLength {
                            let byte = dictionary[readOffset]
                            result.append(byte)

                            // 7. Increment the read offset, wrapping as appropriate, as specified in section 2.1.3.1.4.
                            readOffset = (readOffset + 1) % circularDictionaryMaxLength

                            // 8. Write the byte to the dictionary at the write offset.
                            dictionary[writeOffset] = byte

                            // 9. Increment the write offset and update the end offset, as appropriate, as specified in section 2.1.3.1.4
                            writeOffset = (writeOffset + 1) % circularDictionaryMaxLength

                            // 10. Continue from step 6 until the number of bytes calculated in step 5 has been read from the dictionary.
                        }
                    }
                }
            }

            // The input ended without the end-of-stream dictionary reference.
            throw RtfDecompressorError.corrupted
        }
    }
}
