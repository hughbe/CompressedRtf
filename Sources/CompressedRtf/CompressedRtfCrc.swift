//
//  CompressedRtfCrc.swift
//
//
//  Created by Hugh Bellamy on 10/12/2026.
//

/// [MS-OXRTFCP] 2.1.3.2 CRC Calculation
/// The CRC is a CRC-32 using the polynomial 0xEDB88320 (reflected), starting from 0 with no final XOR,
/// computed one byte at a time with a 256-entry table.
internal enum CompressedRtfCrc {
    private static let table: [UInt32] = (0..<256).map { index in
        var value = UInt32(index)
        for _ in 0..<8 {
            value = value & 1 != 0 ? 0xEDB88320 ^ (value >> 1) : value >> 1
        }

        return value
    }

    static func compute(_ bytes: UnsafeRawBufferPointer) -> UInt32 {
        table.withUnsafeBufferPointer { table in
            var crc: UInt32 = 0
            for byte in bytes {
                crc = table[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8)
            }

            return crc
        }
    }

    static func compute(_ bytes: [UInt8]) -> UInt32 {
        bytes.withUnsafeBytes { compute($0) }
    }
}
