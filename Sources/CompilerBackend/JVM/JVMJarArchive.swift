import Foundation
import CompilerCore

enum JVMJarArchive {
    static func emit(className: String, classFile: Data, hasMain: Bool = true, module: (String, Data)? = nil, classes: [(String, Data)] = []) throws -> Data {
        let mainClass = className.replacingOccurrences(of: "/", with: ".")
        let mainLine = Array("Main-Class: \(mainClass)".utf8)
        let manifest: Data
        if mainLine.count <= 4096,
           let leanBytes = leanManifestBytes(mainLine: mainLine, hasMain: hasMain)
        {
            manifest = Data(leanBytes.map(UInt8.init))
        } else {
            var fallback = Data("Manifest-Version: 1.0\r\n".utf8)
            // Manifest lines may not exceed 72 bytes including CRLF.
            var offset = 0
            while hasMain && offset < mainLine.count {
                if offset > 0 { fallback.append(0x20) }
                let end = min(offset + (offset == 0 ? 70 : 69), mainLine.count)
                fallback.append(contentsOf: mainLine[offset..<end])
                fallback.append(contentsOf: [13, 10])
                offset = end
            }
            fallback.append(contentsOf: [13, 10])
            manifest = fallback
        }
        var entries: [(String, Data)] = [
            ("META-INF/MANIFEST.MF", manifest),
            (className + ".class", classFile),
        ]
        entries += classes
        if let module { entries.append(module) }
        return try emit(entries: entries)
    }

    static func emit(entries: [(String, Data)]) throws -> Data {
        guard entries.count <= Int(UInt16.max) else { throw JVMEmissionError.limit("JVM JAR entry limit exceeded.") }
        let sizeLimit = JVMEmissionError.limit("JVM JAR exceeds the supported ZIP size limits.")
        var seen: Set<String> = []
        var filenames: [Data] = []
        var metadata: [LeanJVMJarRecords.Entry] = []
        filenames.reserveCapacity(entries.count)
        metadata.reserveCapacity(entries.count)
        for (name, contents) in entries {
            guard seen.insert(name).inserted else { throw JVMEmissionError.duplicateJarEntry(name) }
            let filename = Data(name.utf8)
            guard let nameLength = UInt16(exactly: filename.count),
                  let size = UInt32(exactly: contents.count)
            else { throw sizeLimit }
            guard let crc = LeanCRC32.checksum(of: contents) else {
                throw JVMEmissionError.jarChecksumUnavailable
            }
            filenames.append(filename)
            metadata.append(.init(crc: crc, size: size, nameLength: nameLength))
        }
        guard let records = LeanJVMJarRecords.encode(metadata) else { throw sizeLimit }
        var archive = Data()
        var directory = Data()
        for index in entries.indices {
            let start = index * LeanJVMJarRecords.entryStride
            let centralStart = start + LeanJVMJarRecords.localHeaderSize
            let centralEnd = centralStart + LeanJVMJarRecords.centralHeaderSize
            archive.append(records[start ..< centralStart])
            archive.append(filenames[index])
            archive.append(entries[index].1)
            directory.append(records[centralStart ..< centralEnd])
            directory.append(filenames[index])
        }
        let endStart = entries.count * LeanJVMJarRecords.entryStride
        archive.append(directory)
        archive.append(records[endStart ..< endStart + LeanJVMJarRecords.endRecordSize])
        return archive
    }

    /// Lean-generated manifest bytes: version header, wrapped Main-Class
    /// lines (72-byte physical limit), final empty line.
    private static func leanManifestBytes(mainLine: [UInt8], hasMain: Bool) -> [UInt64]? {
        var input: [UInt64] = [UInt64(mainLine.count)]
        input.reserveCapacity(2 + mainLine.count)
        for byte in mainLine {
            input.append(UInt64(byte))
        }
        input.append(hasMain ? 1 : 0)
        return LeanManifestWrap.wrap(input)
    }
}
