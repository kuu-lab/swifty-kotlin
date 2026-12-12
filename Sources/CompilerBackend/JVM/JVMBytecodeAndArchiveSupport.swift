import CompilerCore
import Foundation

struct JVMAssembler {
    var code = JVMBytes()
    var labels: [Int: Int] = [:]
    var frames: Set<Int> = []
    private var fixups: [(offset: Int, target: Int)] = []
    private var shortFixups: [(offset: Int, target: Int)] = []
    private var nextInternalLabel = -1

    mutating func freshLabel() -> Int { defer { nextInternalLabel -= 1 }; return nextInternalLabel }
    mutating func mark(_ label: Int) {
        labels[label] = code.data.count
        frames.insert(code.data.count)
    }
    mutating func jump(_ label: Int) {
        let offset = code.data.count
        code.u1(0xC8); code.u4(0)
        fixups.append((offset, label))
    }
    mutating func branch(_ opcode: UInt8, to label: Int) throws {
        let inverse: UInt8
        switch LeanJVMBranchPlanner.inverseOpcode(opcode) {
        case let .success(value): inverse = value
        case .failure(.invalidBranch): throw JVMEmissionError.limit("Unsupported JVM conditional opcode.")
        case .failure(.unavailable): throw JVMEmissionError.limit("Lean JVM branch planner is unavailable.")
        }
        code.u1(inverse); code.u2(8); jump(label)
        let skip = freshLabel(); mark(skip)
    }
    mutating func shortBranch(_ opcode: UInt8, to label: Int) {
        let offset = code.data.count
        code.u1(opcode); code.u2(0); shortFixups.append((offset, label))
    }
    mutating func finish() throws -> Data {
        guard code.data.count <= 65_535 else { throw JVMEmissionError.limit("JVM method bytecode exceeds 65535 bytes.") }
        for fixup in fixups {
            var operand = JVMBytes()
            operand.u4(try plannedOperand(at: fixup.offset, label: fixup.target, wide: true))
            writeOperand(operand, after: fixup.offset)
        }
        for fixup in shortFixups {
            var operand = JVMBytes()
            operand.u2(UInt16(try plannedOperand(at: fixup.offset, label: fixup.target, wide: false)))
            writeOperand(operand, after: fixup.offset)
        }
        return code.data
    }

    private func plannedOperand(at offset: Int, label: Int, wide: Bool) throws -> UInt32 {
        switch LeanJVMBranchPlanner.operand(codeSize: code.data.count, opcodePC: offset, targetPC: labels[label], wide: wide) {
        case let .success(operand):
            return operand
        case .failure(.invalidBranch):
            throw JVMEmissionError.limit(wide ? "JVM branch target is missing or outside method code."
                : "JVM inline default expression exceeds the branch limit.")
        case .failure(.unavailable):
            throw JVMEmissionError.limit("Lean JVM branch patch planner is unavailable.")
        }
    }

    private mutating func writeOperand(_ operand: JVMBytes, after offset: Int) {
        let start = offset + 1
        code.data.replaceSubrange(start..<(start + operand.data.count), with: operand.data)
    }
}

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
        guard entries.count <= 65_535 else { throw JVMEmissionError.limit("JVM JAR entry limit exceeded.") }
        var archive = Data()
        var directory = Data()
        var seen: Set<String> = []
        for (name, contents) in entries {
            guard seen.insert(name).inserted else { throw JVMEmissionError.duplicateJarEntry(name) }
            let filename = Data(name.utf8)
            guard filename.count <= 65_535, contents.count <= Int(UInt32.max),
                  archive.count <= Int(UInt32.max) else {
                throw JVMEmissionError.limit("JVM JAR exceeds the supported ZIP size limits.")
            }
            guard let crc = LeanCRC32.checksum(of: contents) else {
                throw JVMEmissionError.jarChecksumUnavailable
            }
            let entryOffset = UInt32(archive.count)
            archive.le4(0x04034B50)
            archive.le2(20); archive.le2(0x0800); archive.le2(0) // version, UTF-8, stored
            archive.le2(0); archive.le2(0x0021) // 1980-01-01, deterministic timestamp
            archive.le4(crc); archive.le4(UInt32(contents.count)); archive.le4(UInt32(contents.count))
            archive.le2(UInt16(filename.count)); archive.le2(0)
            archive.append(filename); archive.append(contents)

            directory.le4(0x02014B50)
            directory.le2(20); directory.le2(20); directory.le2(0x0800); directory.le2(0)
            directory.le2(0); directory.le2(0x0021)
            directory.le4(crc); directory.le4(UInt32(contents.count)); directory.le4(UInt32(contents.count))
            directory.le2(UInt16(filename.count)); directory.le2(0); directory.le2(0)
            directory.le2(0); directory.le2(0); directory.le4(0); directory.le4(entryOffset)
            directory.append(filename)
        }
        let directoryOffset = UInt32(archive.count)
        archive.append(directory)
        archive.le4(0x06054B50)
        archive.le2(0); archive.le2(0); archive.le2(UInt16(entries.count)); archive.le2(UInt16(entries.count))
        archive.le4(UInt32(directory.count)); archive.le4(directoryOffset); archive.le2(0)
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

private extension Data {
    mutating func le2(_ value: UInt16) {
        append(UInt8(truncatingIfNeeded: value))
        append(UInt8(truncatingIfNeeded: value >> 8))
    }

    mutating func le4(_ value: UInt32) {
        le2(UInt16(truncatingIfNeeded: value))
        le2(UInt16(truncatingIfNeeded: value >> 16))
    }
}

/// Writes a classpath body cloned for concrete type arguments. The code keeps
/// the source class's constant pool indices; each `reifiedOperationMarker`
/// sequence is overwritten in place, padded with `nop` so no offset, branch
/// target or stack map frame moves.
enum JVMReifiedCloneEmitter {
    /// Operand room the patches may need beyond the original maximum stack.
    private static let extraStack: UInt16 = 3

    static func emit(_ clone: JVMReifiedClone, owner: String, pool: JVMConstantPool) throws -> JVMMethodCode {
        let analysis: JVMReifiedBody.Analysis
        do { analysis = try clone.body.analyze() } catch {
            throw JVMEmissionError.limit("Cannot read the reified classpath body for \(clone.name).")
        }
        var code = analysis.code.code
        for patch in clone.patches {
            var bytes = JVMBytes()
            try write(patch.operation, owner: owner, pool: pool, into: &bytes)
            let available = patch.end - patch.start
            guard bytes.data.count <= available, patch.start >= 0, patch.end <= code.count else {
                throw JVMEmissionError.limit("A reified patch for \(clone.name) does not fit its marker sequence.")
            }
            let replacement = Array(bytes.data) + Array(repeating: JVMBytecode.nop, count: available - bytes.data.count)
            code.replaceSubrange(patch.start..<patch.end, with: replacement)
        }
        guard code.count <= 65_535 else { throw JVMEmissionError.limit("Reified clone \(clone.name) exceeds the method size limit.") }
        var method = JVMMethodCode(
            name: try pool.utf8(clone.name), descriptor: try pool.utf8(clone.descriptor), access: 0x0009,
            code: Data(code), stack: analysis.code.maxStack &+ extraStack, locals: analysis.code.maxLocals,
            frames: analysis.code.stackMapTable
        )
        method.exceptions = analysis.code.exceptions.map { ($0.start, $0.end, $0.handler, $0.type) }
        return method
    }

    private static func write(_ operation: JVMReifiedClone.Operation, owner: String, pool: JVMConstantPool, into bytes: inout JVMBytes) throws {
        switch operation {
        case let .anewarray(name): bytes.u1(0xBD); bytes.u2(try pool.classInfo(name))
        case let .checkcast(name): bytes.u1(0xC0); bytes.u2(try pool.classInfo(name))
        case let .instanceOf(name): bytes.u1(0xC1); bytes.u2(try pool.classInfo(name))
        case let .ldcClass(name): bytes.u1(0x13); bytes.u2(try pool.classInfo(name))
        case let .checkcastNotNull(name, message):
            bytes.u1(0x13); bytes.u2(try pool.constant(.string(message)))
            bytes.u1(JVMBytecode.invokestatic)
            bytes.u2(try pool.member(10, owner: "java/util/Objects", name: "requireNonNull", descriptor: "(Ljava/lang/Object;Ljava/lang/String;)Ljava/lang/Object;"))
            bytes.u1(0xC0); bytes.u2(try pool.classInfo(name))
        case let .helperCall(name, descriptor, cast):
            bytes.u1(JVMBytecode.invokestatic); bytes.u2(try pool.member(10, owner: owner, name: name, descriptor: descriptor))
            if let cast { bytes.u1(0xC0); bytes.u2(try pool.classInfo(cast)) }
        }
    }
}
