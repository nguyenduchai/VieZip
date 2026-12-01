//
//  Entry+InfoZIP.swift
//  ZIPFoundation
//
//  Copyright © 2017-2026 Thomas Zoechling, https://www.peakstep.com and the ZIP Foundation project authors.
//  Released under the MIT License.
//
//  See https://github.com/weichsel/ZIPFoundation/blob/master/LICENSE for license information.
//

import Foundation

extension Entry {

    struct InfoZIPUnicodePath: ExtensibleDataField {
        var headerID: UInt16 { Archive.ExtraFieldHeaderID.infoZIPUnicodePath.rawValue }
        let dataSize: UInt16
        let version: UInt8
        let nameCRC32: UInt32
        let unicodeName: Data
    }

    /// One path decoder for listing, lookup, extraction and the encryption scan.
    /// Some macOS ZIP writers store UTF-8 (often decomposed) without setting EFS.
    /// Decode those bytes strictly before falling back to legacy CP437. Keep the
    /// original Unicode spelling; never try to repair already-decoded text.
    static func decodedPath(nameData: Data, flags: UInt16,
                            centralExtra: Data = Data(), localExtra: Data = Data()) -> String {
        let crc = nameData.crc32(checksum: 0)
        for extra in [centralExtra, localExtra] {
            if let field = InfoZIPUnicodePath.scanForUnicodePath(in: extra),
               field.version == 1, field.nameCRC32 == crc,
               let name = String(data: field.unicodeName, encoding: .utf8), !name.isEmpty {
                return name
            }
        }
        if flags & (1 << 11) != 0 {
            // An explicit UTF-8 declaration must not silently become another encoding.
            return String(data: nameData, encoding: .utf8) ?? ""
        }
        if let name = String(data: nameData, encoding: .utf8) { return name }
        return String(pathData: nameData, encoding: .codepage437)
    }
}

extension Entry.InfoZIPUnicodePath {

    static func scanForUnicodePath(in data: Data) -> Entry.InfoZIPUnicodePath? {
        guard data.isEmpty == false else { return nil }
        var offset = 0
        var headerID: UInt16
        var dataSize: UInt16
        let extraFieldLength = data.count
        let headerSize = 4

        while offset <= extraFieldLength - headerSize {
            headerID = data.scanValue(start: offset)
            dataSize = data.scanValue(start: offset + 2)
            let nextOffset = offset + headerSize + Int(dataSize)
            guard nextOffset <= extraFieldLength else { return nil }

            if headerID == Archive.ExtraFieldHeaderID.infoZIPUnicodePath.rawValue, dataSize >= 5 {
                let fieldData = data.subdata(in: offset..<nextOffset)
                let version: UInt8 = fieldData.scanValue(start: 4)
                let nameCRC32: UInt32 = fieldData.scanValue(start: 5)
                let unicodeNameData = fieldData.subdata(in: 9..<fieldData.count)

                return Entry.InfoZIPUnicodePath(
                    dataSize: dataSize,
                    version: version,
                    nameCRC32: nameCRC32,
                    unicodeName: unicodeNameData
                )
            }
            offset = nextOffset
        }
        return nil
    }
}
