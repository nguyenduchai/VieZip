//
//  Archive+Reading.swift
//  ZIPFoundation
//
//  Copyright © 2017-2026 Thomas Zoechling, https://www.peakstep.com and the ZIP Foundation project authors.
//  Released under the MIT License.
//
//  See https://github.com/weichsel/ZIPFoundation/blob/master/LICENSE for license information.
//

import Foundation
#if canImport(Android)
import Android
#endif

extension Archive {
    /// Read a ZIP `Entry` from the receiver and write it to `url`.
    ///
    /// - Parameters:
    ///   - entry: The ZIP `Entry` to read.
    ///   - url: The destination file URL.
    ///   - bufferSize: The maximum size of the read buffer and the decompression buffer (if needed).
    ///   - skipCRC32: Optional flag to skip calculation of the CRC32 checksum to improve performance.
    ///   - symlinksValidWithin: Any symlink target that resolves outside this URL is rejected for security reasons.
    ///                          Pass `.rootFS` to allow symlinks to point anywhere on the filesystem.
    ///   - progress: A progress object that can be used to track or cancel the extract operation.
    /// - Returns: The checksum of the processed content or 0 if the `skipCRC32` flag was set to `true`.
    /// - Throws: An error if the destination file cannot be written or the entry contains malformed content.
    public func extract(_ entry: Entry, to url: URL, bufferSize: Int = defaultReadChunkSize,
                        skipCRC32: Bool = false,
                        symlinksValidWithin: URL? = nil,
                        progress: Progress? = nil) throws -> CRC32 {
        guard bufferSize > 0 else {
            throw ArchiveError.invalidBufferSize
        }
        let fileManager = FileManager()
        var checksum = CRC32(0)
        switch entry.type {
        case .file:
            guard fileManager.itemExists(at: url) == false else {
                throw CocoaError(.fileWriteFileExists, userInfo: [NSFilePathErrorKey: url.path])
            }
            try fileManager.createParentDirectoryStructure(for: url)
            let destinationRepresentation = fileManager.fileSystemRepresentation(withPath: url.path)
            guard let destinationFile: FILEPointer = fopen(destinationRepresentation, "wb+") else {
                throw POSIXError(errno, path: url.path)
            }
            defer { fclose(destinationFile) }
            let consumer = { _ = try Data.write(chunk: $0, to: destinationFile) }
            checksum = try self.extract(entry, bufferSize: bufferSize, skipCRC32: skipCRC32,
                                        progress: progress, consumer: consumer)
        case .directory:
            let consumer = { (_: Data) in
                try fileManager.createDirectory(at: url, withIntermediateDirectories: true, attributes: nil)
            }
            checksum = try self.extract(entry, bufferSize: bufferSize, skipCRC32: skipCRC32,
                                        progress: progress, consumer: consumer)
        case .symlink:
            guard fileManager.itemExists(at: url) == false else {
                throw CocoaError(.fileWriteFileExists, userInfo: [NSFilePathErrorKey: url.path])
            }
            let consumer = { (data: Data) in
                guard let linkPath = String(data: data, encoding: .utf8) else { throw ArchiveError.invalidEntryPath }

                let parentURL = url.deletingLastPathComponent()
                let isAbsolutePath = (linkPath as NSString).isAbsolutePath
                let linkURL = URL(fileURLWithPath: linkPath, relativeTo: isAbsolutePath ? nil : parentURL)
                let isContained = linkURL.isContained(in: symlinksValidWithin ?? parentURL)
                guard isContained else { throw ArchiveError.uncontainedSymlink }

                try fileManager.createParentDirectoryStructure(for: url)
                try fileManager.createSymbolicLink(atPath: url.path, withDestinationPath: linkPath)
            }
            checksum = try self.extract(entry, bufferSize: bufferSize, skipCRC32: skipCRC32,
                                        progress: progress, consumer: consumer)
        }
        try fileManager.transferAttributes(from: entry, toItemAtURL: url)
        return checksum
    }

    /// Read a ZIP `Entry` from the receiver and forward its contents to a `Consumer` closure.
    ///
    /// - Parameters:
    ///   - entry: The ZIP `Entry` to read.
    ///   - bufferSize: The maximum size of the read buffer and the decompression buffer (if needed).
    ///   - skipCRC32: Optional flag to skip calculation of the CRC32 checksum to improve performance.
    ///   - progress: A progress object that can be used to track or cancel the extract operation.
    ///   - consumer: A closure that consumes contents of `Entry` as `Data` chunks.
    /// - Returns: The checksum of the processed content or 0 if the `skipCRC32` flag was set to `true`..
    /// - Throws: An error if the destination file cannot be written or the entry contains malformed content.
    public func extract(_ entry: Entry, bufferSize: Int = defaultReadChunkSize, skipCRC32: Bool = false,
                        progress: Progress? = nil, consumer: Consumer) throws -> CRC32 {
        guard bufferSize > 0 else {
            throw ArchiveError.invalidBufferSize
        }
        var checksum = CRC32(0)
        let localFileHeader = entry.localFileHeader
        guard entry.dataOffset <= .max else { throw ArchiveError.invalidLocalHeaderDataOffset }
        fseeko(self.archiveFile, zip_off_t(entry.dataOffset), SEEK_SET)
        progress?.totalUnitCount = self.totalUnitCountForReading(entry)
        switch entry.type {
        case .file:
            guard let compressionMethod = CompressionMethod(rawValue: localFileHeader.compressionMethod) else {
                throw ArchiveError.invalidCompressionMethod
            }
            switch compressionMethod {
            case .none: checksum = try self.readUncompressed(entry: entry, bufferSize: bufferSize,
                                                             skipCRC32: skipCRC32, progress: progress, with: consumer)
            case .deflate: checksum = try self.readCompressed(entry: entry, bufferSize: bufferSize,
                                                              skipCRC32: skipCRC32, progress: progress, with: consumer)
            }
        case .directory:
            try consumer(Data())
            progress?.completedUnitCount = self.totalUnitCountForReading(entry)
        case .symlink:
            checksum = try self.readSymbolicLink(entry: entry, bufferSize: bufferSize,
                                                 skipCRC32: skipCRC32, progress: progress, with: consumer)

        }
        return checksum
    }
}

// MARK: - VieZip: danh mục một lượt và tra mục theo vị trí

extension Archive {
    /// Một mục cùng vị trí bản ghi của nó trong central directory (dùng để tra lại trực tiếp).
    public struct CatalogItem {
        public let entry: Entry
        public let centralDirectoryOffset: UInt64
    }

    /// Đọc cả central directory vào RAM một lần, local header/data descriptor bằng `pread`.
    /// Cho ra đúng các `Entry` như iterator (cùng cấu trúc, cùng quy tắc dừng), nhưng không
    /// `fseek`/`fread` từng cấu trúc qua `FILE*` — phần tốn thời gian nhất khi mở ZIP lớn.
    /// Trả `nil` khi không áp dụng được (ví dụ archive trong bộ nhớ); khi đó dùng iterator.
    public func catalog() -> [CatalogItem]? {
        let descriptor = fileno(self.archiveFile)
        guard descriptor >= 0 else { return nil }
        let count = self.totalNumberOfEntriesInCentralDirectory
        let start = self.offsetToStartOfCentralDirectory
        let size = self.sizeOfCentralDirectory
        guard size <= UInt64(Int.max), count <= UInt64(Int.max) else { return nil }
        let directory = Self.pread(descriptor, count: Int(size), at: start)
        var items: [CatalogItem] = []
        items.reserveCapacity(Int(Swift.min(count, size / UInt64(CentralDirectoryStructure.size))))
        var cursor = 0
        var index: UInt64 = 0
        while index < count {
            let fixed = CentralDirectoryStructure.size
            guard cursor + fixed <= directory.count else { break }
            let recordStart = cursor
            guard let central = CentralDirectoryStructure(
                data: directory.subdata(in: recordStart..<recordStart + fixed),
                additionalDataProvider: { length in
                    guard recordStart + fixed + length <= directory.count else { throw Data.DataError.unreadableFile }
                    return directory.subdata(in: recordStart + fixed..<recordStart + fixed + length)
                }) else { break }
            guard let entry = Self.assembleEntry(central, read: { offset, size, extra in
                Self.pread(descriptor, count: size + extra, at: offset)
            }) else { break }
            items.append(CatalogItem(entry: entry, centralDirectoryOffset: start + UInt64(recordStart)))
            cursor += fixed + Int(central.fileNameLength) + Int(central.extraFieldLength) + Int(central.fileCommentLength)
            index += 1
        }
        return items
    }

    /// Đọc lại một mục từ vị trí bản ghi central directory đã biết (không dò tuyến tính).
    public func entry(atCentralDirectoryOffset offset: UInt64) -> Entry? {
        guard let central: CentralDirectoryStructure = Data.readStruct(from: self.archiveFile, at: offset) else {
            return nil
        }
        return Self.assembleEntry(central, read: { offset, size, _ in
            fseeko(self.archiveFile, zip_off_t(offset), SEEK_SET)
            return (try? Data.readChunk(of: size, from: self.archiveFile)) ?? Data()
        })
    }

    /// Ghép `Entry` từ bản ghi central directory theo đúng thứ tự đọc của iterator.
    /// `read(offset, size, readAhead)` trả tối đa `size + readAhead` byte từ `offset`.
    private static func assembleEntry(_ central: CentralDirectoryStructure,
                                      read: (UInt64, Int, Int) -> Data) -> Entry? {
        let offset = UInt64(central.effectiveRelativeOffsetOfLocalHeader)
        func structure<T: DataSerializable>(at position: UInt64, readAhead: Int) -> T? {
            let head = read(position, T.size, readAhead)
            guard head.count >= T.size else { return nil }
            return T(data: head.prefix(T.size), additionalDataProvider: { length in
                if T.size + length <= head.count { return head.subdata(in: T.size..<T.size + length) }
                return read(position + UInt64(T.size), length, 0)
            })
        }
        let readAhead = Int(central.fileNameLength) + Int(central.extraFieldLength) + 64
        guard let local: LocalFileHeader = structure(at: offset, readAhead: readAhead) else { return nil }
        var dataDescriptor: Entry.DefaultDataDescriptor?
        var zip64DataDescriptor: Entry.ZIP64DataDescriptor?
        if central.usesDataDescriptor {
            let additionalSize = UInt64(local.fileNameLength) + UInt64(local.extraFieldLength)
            let isCompressed = central.compressionMethod != CompressionMethod.none.rawValue
            let dataSize = isCompressed ? central.effectiveCompressedSize : central.effectiveUncompressedSize
            let position = offset + UInt64(LocalFileHeader.size) + additionalSize + dataSize
            if central.isZIP64 {
                zip64DataDescriptor = structure(at: position, readAhead: 0)
            } else {
                dataDescriptor = structure(at: position, readAhead: 0)
            }
        }
        return Entry(centralDirectoryStructure: central, localFileHeader: local,
                     dataDescriptor: dataDescriptor, zip64DataDescriptor: zip64DataDescriptor)
    }

    private static func pread(_ descriptor: Int32, count: Int, at offset: UInt64) -> Data {
        guard count > 0, offset <= UInt64(Int64.max) else { return Data() }
        var data = Data(count: count)
        var total = 0
        data.withUnsafeMutableBytes { buffer in
            guard let base = buffer.baseAddress else { return }
            while total < count {
                let read = Darwin.pread(descriptor, base + total, count - total, off_t(offset) + off_t(total))
                if read > 0 { total += read } else if read < 0 && errno == EINTR { continue } else { break }
            }
        }
        if total < count { data.removeSubrange(total..<count) }
        return data
    }
}

extension Entry {
    /// Loại mục khi đường dẫn đã được giải mã sẵn (tránh giải mã tên thêm một lần).
    public func type(decodedPath: String) -> EntryType {
        let osType = OSType(rawValue: UInt(centralDirectoryStructure.versionMadeBy >> 8)) ?? .unused
        var isDirectory = decodedPath.hasSuffix("/")
        switch osType {
        case .unix, .osx:
            let mode = mode_t(UInt16(truncatingIfNeeded: centralDirectoryStructure.externalFileAttributes >> 16)) & S_IFMT
            switch mode {
            case S_IFREG: return isDirectory ? .directory : .file
            case S_IFDIR: return .directory
            case S_IFLNK: return .symlink
            default: return isDirectory ? .directory : .file
            }
        case .msdos:
            isDirectory = isDirectory || ((centralDirectoryStructure.externalFileAttributes >> 4) == 0x01)
            return isDirectory ? .directory : .file
        default:
            return isDirectory ? .directory : .file
        }
    }

    /// Giờ DOS trong central directory — cùng giá trị `fileAttributes[.modificationDate]`, không dựng cả từ điển.
    public var centralDOSDate: Date {
        Date(dateTime: (centralDirectoryStructure.lastModFileDate, centralDirectoryStructure.lastModFileTime))
    }

    /// Ngày (16 bit cao) và giờ (16 bit thấp) DOS của central directory.
    public var centralDOSCode: UInt32 {
        UInt32(centralDirectoryStructure.lastModFileDate) << 16 | UInt32(centralDirectoryStructure.lastModFileTime)
    }

    public var centralExtraFieldData: Data { centralDirectoryStructure.extraFieldData }
    public var localExtraFieldData: Data { localFileHeader.extraFieldData }
}
