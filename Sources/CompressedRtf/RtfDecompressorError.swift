//
//  RtfDecompressorError.swift
//  
//
//  Created by Hugh Bellamy on 12/10/2020.
//

public enum RtfDecompressorError: Error {
    case invalidSize(size: UInt32)
    case invalidCompType(compType: UInt32)
    case invalidDictionaryReference
    case corrupted
    /// [MS-OXRTFCP] 2.2.3: the CRC in the header doesn't match the compressed data.
    case invalidCrc(expected: UInt32, actual: UInt32)
}
