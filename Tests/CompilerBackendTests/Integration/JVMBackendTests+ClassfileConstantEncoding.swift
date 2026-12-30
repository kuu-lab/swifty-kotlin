#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import CompilerJVMABI
import Foundation
import RuntimeABI
import Testing

extension JVMBackendTests {
    @Test
    func sharedClassMemberCarriersKeepAliasesAndClassfileValues() throws {
        #expect(ObjectIdentifier(CompilerCore.JVMFieldKey.self) == ObjectIdentifier(CompilerJVMABI.JVMFieldKey.self))
        #expect(ObjectIdentifier(CompilerCore.JVMField.self) == ObjectIdentifier(CompilerJVMABI.JVMField.self))
        #expect(ObjectIdentifier(CompilerCore.JVMRecordComponent.self) == ObjectIdentifier(CompilerJVMABI.JVMRecordComponent.self))
        #expect(ObjectIdentifier(CompilerCore.JVMEnclosingMethod.self) == ObjectIdentifier(CompilerJVMABI.JVMEnclosingMethod.self))
        #expect(ObjectIdentifier(CompilerCore.JVMMethodParameter.self) == ObjectIdentifier(CompilerJVMABI.JVMMethodParameter.self))

        let ordinary: CompilerCore.JVMField = CompilerJVMABI.JVMField(
            owner: "SharedMember", name: "ordinary", type: .int, access: 0x0001)
        #expect(ordinary.annotations.isEmpty && !ordinary.isDeprecated && ordinary.constantValue == nil)
        #expect(ordinary.key == CompilerJVMABI.JVMFieldKey(name: "ordinary", descriptor: "I"))

        let constant: CompilerCore.JVMField = CompilerJVMABI.JVMField(
            owner: "SharedMember", name: "answer", type: .int, access: 0x0019,
            annotations: [.init(descriptor: "Ljava/lang/Deprecated;")],
            isDeprecated: true, constantValue: .int(42))
        let record: CompilerCore.JVMRecordComponent = CompilerJVMABI.JVMRecordComponent(
            name: "items", type: .reference("java/util/List", nullable: false),
            genericSignature: "Ljava/util/List<Ljava/lang/String;>;")
        #expect(record.genericSignature == "Ljava/util/List<Ljava/lang/String;>;")
        let enclosing: CompilerCore.JVMEnclosingMethod = CompilerJVMABI.JVMEnclosingMethod(
            owner: "Outer", name: "make", descriptor: "()Ljava/lang/Object;")
        #expect(enclosing.owner == "Outer" && enclosing.name == "make" && enclosing.descriptor == "()Ljava/lang/Object;")
        let ordinaryParameter: CompilerCore.JVMMethodParameter = CompilerJVMABI.JVMMethodParameter("value")
        let hiddenParameter: CompilerCore.JVMMethodParameter = CompilerJVMABI.JVMMethodParameter("this$0", access: 0x8000)
        #expect(ordinaryParameter.access == 0 && hiddenParameter.access == 0x8000)
        let pool = JVMConstantPool()
        let emittedParameters = try #require(try JVMClassFile.methodParameters([ordinaryParameter, hiddenParameter], pool: pool))
        #expect(emittedParameters == Data([2, 0, 1, 0, 0, 0, 2, 0x80, 0]))

        let program = JVMProgram(internalClassName: "SharedMemberKt", sourceFileName: "SharedMember.kt",
                                 functions: [], hasMain: false, moduleName: "test")
        var type = JVMClass(name: "SharedMember", superclass: "java/lang/Object", interfaces: [],
                            access: 0x0031, functions: [], properties: [])
        type.emitMetadata = false
        type.extraFields = [ordinary, constant]
        type.enclosingMethod = enclosing
        let bytes = try JVMClassFile.emit(type, program: program, classIndex: .init(program))
        var reader = JVMClassReader(bytes: Array(bytes))
        let decoded = try reader.read()
        #expect(decoded.hasEnclosingMethod)
        #expect(decoded.fields.map(\.name) == ["ordinary", "answer"])
        let decodedConstant = try #require(decoded.fields.last)
        guard case .int(42)? = decodedConstant.constantValue else {
            Issue.record("Shared field's ConstantValue must survive actual classfile read")
            return
        }
        #expect(decodedConstant.descriptor == "I" && decodedConstant.access == 0x0019)

        var recordType = JVMClass(name: "SharedRecord", superclass: "java/lang/Record", interfaces: [],
                                  access: 0x0031, functions: [], properties: [])
        recordType.emitMetadata = false
        recordType.recordComponents = [record]
        let recordField = CompilerJVMABI.JVMField(owner: recordType.name, name: record.name,
                                                  type: record.type, access: 0x0012)
        recordType.extraFields = [recordField]
        recordType.extraFieldSignatures[recordField.key] = record.genericSignature
        let recordBytes = try JVMClassFile.emit(recordType, program: program, target: .java17, classIndex: .init(program))
        let recordPool = try JVMRawConstantPool.parse(Array(recordBytes), at: 8).pool
        let recordStrings = Set(recordPool.entries.indices.compactMap(recordPool.utf8))
        #expect(recordStrings.contains("Record"))
        #expect(recordStrings.contains("Ljava/util/List<Ljava/lang/String;>;"))
        var recordReader = JVMClassReader(bytes: Array(recordBytes))
        let decodedRecord = try recordReader.read()
        #expect(decodedRecord.fields.first?.genericSignature == record.genericSignature)
    }

    @Test
    func classfileScalarWritesBigEndianBytes() {
        var twoBytes = JVMBytes()
        twoBytes.u2(0x1234)
        #expect(twoBytes.data == Data([0x12, 0x34]))
        var fourBytes = JVMBytes()
        fourBytes.u4(0x12345678)
        #expect(fourBytes.data == Data([0x12, 0x34, 0x56, 0x78]))
    }

    @Test
    func classfileScalarPreservesGoldenClassfileBytes() throws {
        let program = JVMProgram(internalClassName: "EndianFixtureKt", sourceFileName: "EndianFixture.kt",
                                 functions: [], hasMain: false, moduleName: "test")
        var type = JVMClass(name: "EndianFixture", superclass: "java/lang/Object", interfaces: [],
                            access: 0x0031, functions: [], properties: [])
        type.emitMetadata = false
        type.extraFields = [
            JVMField(owner: type.name, name: "pattern", type: .int, access: 0x0019, constantValue: .int(0x12345678)),
        ]

        let actual = try JVMClassFile.emit(type, program: program, classIndex: .init(program))
        let hex = """
        ca fe ba be 00 00 00 34 00 0e
        01 00 0d 45 6e 64 69 61 6e 46 69 78 74 75 72 65
        07 00 01
        01 00 10 6a 61 76 61 2f 6c 61 6e 67 2f 4f 62 6a 65 63 74
        07 00 03
        01 00 07 70 61 74 74 65 72 6e
        01 00 01 49
        01 00 04 43 6f 64 65
        01 00 0d 53 74 61 63 6b 4d 61 70 54 61 62 6c 65
        01 00 0a 53 6f 75 72 63 65 46 69 6c 65
        01 00 10 45 6e 64 69 61 6e 46 69 78 74 75 72 65 2e 6b 74
        01 00 09 53 69 67 6e 61 74 75 72 65
        01 00 0d 43 6f 6e 73 74 61 6e 74 56 61 6c 75 65
        03 12 34 56 78
        00 31 00 02 00 04 00 00 00 01
        00 19 00 05 00 06 00 01 00 0c 00 00 00 02 00 0d
        00 00 00 01 00 09 00 00 00 02 00 0a
        """
        let expected = try hex.split(whereSeparator: \.isWhitespace).map {
            try #require(UInt8($0, radix: 16))
        }
        #expect(actual == Data(expected))
    }
}

extension JVMBackendTests {
    @Test
    func constantPoolEntryEncodingPreservesNumericBitsAndIndices() throws {
        let pool = JVMConstantPool()
        let fixtures: [(constant: JVMConstant, index: UInt16, bytes: [UInt8])] = [
            (.int(.min), 1, [3, 0x80, 0, 0, 0]),
            (.int(.max), 2, [3, 0x7F, 0xFF, 0xFF, 0xFF]),
            (.long(.min), 3, [5, 0x80, 0, 0, 0, 0, 0, 0, 0]),
            (.long(.max), 5, [5, 0x7F, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF]),
            (.float(Float(bitPattern: 0x7FC1_2345)), 7, [4, 0x7F, 0xC1, 0x23, 0x45]),
            (.float(Float(bitPattern: 0xFF81_0203)), 8, [4, 0xFF, 0x81, 0x02, 0x03]),
            (.float(-0.0), 9, [4, 0x80, 0, 0, 0]),
            (.float(0.0), 10, [4, 0, 0, 0, 0]),
            (.double(Double(bitPattern: 0x7FF8_1234_5678_9ABC)), 11, [6, 0x7F, 0xF8, 0x12, 0x34, 0x56, 0x78, 0x9A, 0xBC]),
            (.double(Double(bitPattern: 0xFFF0_0102_0304_0506)), 13, [6, 0xFF, 0xF0, 0x01, 0x02, 0x03, 0x04, 0x05, 0x06]),
            (.double(-0.0), 15, [6, 0x80, 0, 0, 0, 0, 0, 0, 0]),
            (.double(0.0), 17, [6, 0, 0, 0, 0, 0, 0, 0, 0]),
            (.boolean(false), 19, [3, 0, 0, 0, 0]),
            (.boolean(true), 20, [3, 0, 0, 0, 1]),
        ]

        for fixture in fixtures {
            #expect(try pool.constant(fixture.constant) == fixture.index)
        }
        for fixture in fixtures.reversed() {
            #expect(try pool.constant(fixture.constant) == fixture.index)
        }
        #expect(try pool.constant(.int(0)) == 19)
        #expect(try pool.constant(.int(1)) == 20)

        var bytes = JVMBytes()
        pool.write(to: &bytes)
        #expect(Array(bytes.data) == [0, 21] + fixtures.flatMap(\.bytes))
        let parsed = try JVMRawConstantPool.parse(Array(bytes.data), at: 0).pool
        for slot in [4, 6, 12, 14, 16, 18] {
            #expect(parsed.entries[slot].isEmpty)
        }
    }

    @Test
    func constantPoolEntryEncodingPreservesModifiedUTF8Reference() throws {
        let pool = JVMConstantPool()
        let seedEntry: [UInt8] = [3, 0, 0, 0, 0]
        let padding = Array(repeating: seedEntry, count: 257).flatMap { $0 }
        try pool.seed(JVMRawConstantPool.parse([0x01, 0x02] + padding, at: 0).pool)

        let literal = KotlinStringSurrogateEncoding.fromUTF16CodeUnits([0xD800, 0, 0xD83D, 0xDE00, 0xDFFF])
        #expect(try pool.constant(.string(literal)) == 0x0103)
        #expect(try pool.constant(.string(literal)) == 0x0103)

        let utf8: [UInt8] = [
            1, 0, 14, 0xED, 0xA0, 0x80, 0xC0, 0x80, 0xED, 0xA0, 0xBD, 0xED, 0xB8, 0x80, 0xED, 0xBF, 0xBF,
        ]
        var bytes = JVMBytes()
        pool.write(to: &bytes)
        let expected: [UInt8] = [0x01, 0x04] + padding + utf8 + [8, 0x01, 0x02]
        #expect(Array(bytes.data) == expected)
    }
}

extension JVMBackendTests {
    @Test(arguments: [false, true])
    func constantPoolMatchesSwiftWithAndWithoutSeed(seeded: Bool) throws {
        let integer = Data([3, 0, 0, 0, 1])
        let long = Data([5, 0, 0, 0, 0, 0, 0, 0, 3])
        let double = Data([6, 0x3F, 0xF0, 0, 0, 0, 0, 0, 0])
        let utf8 = Data([1, 0, 1, 0x78])
        let seed: [Data] = seeded ? [
            long, Data(), integer, integer, Data([17, 0, 0, 0, 0]), Data([18, 0, 0, 0, 0]),
            double, Data(), utf8, Data([8, 0, 9]),
        ] : []
        let pool = JVMConstantPool()
        var reference = LegacyJVMConstantPool(seed: seed)
        if seeded {
            try pool.seed(JVMRawConstantPool.parse([UInt8](serializedPool(seed)), at: 0).pool)
        }

        let constants: [(JVMConstant, Data, Bool)] = [
            (.long(3), long, true),
            (.int(1), integer, false),
            (.double(1), double, true),
            (.boolean(true), integer, false),
            (.long(3), long, true),
            (.double(1), double, true),
            (.int(0), Data([3, 0, 0, 0, 0]), false),
            (.double(-0.0), Data([6, 0x80, 0, 0, 0, 0, 0, 0, 0]), true),
            (.double(0.0), Data([6, 0, 0, 0, 0, 0, 0, 0, 0]), true),
        ]
        let indices = try constants.map { constant, key, wide in
            let expected = reference.intern(key, wide: wide)
            let actual = try pool.constant(constant)
            #expect(actual == expected)
            return actual
        }
        try #require(indices == (seeded ? [1, 3, 7, 3, 1, 7, 5, 11, 13] : [1, 3, 4, 3, 1, 4, 6, 7, 9]))

        let referenceUTF8 = reference.intern(utf8, wide: false)
        let utf8Index = try #require(referenceUTF8)
        let referenceString = reference.intern(Data([8, 0, UInt8(utf8Index)]), wide: false)
        let stringIndex = try pool.constant(.string("x"))
        #expect(stringIndex == referenceString)
        let parsed = try checkPoolBytes(pool, against: reference)
        #expect(parsed.string(Int(stringIndex)) == "x")
        #expect(parsed.integer(Int(indices[3])) == 1)
        for (index, constant) in zip(indices, constants) {
            #expect(parsed.entries[Int(index)] == constant.1)
            if constant.2 {
                #expect(parsed.entries[Int(index) + 1].isEmpty)
            }
        }
    }

    @Test(arguments: [65_532, 65_533, 65_534])
    func constantPoolMatchesSwiftAtSlotLimit(occupied: Int) throws {
        let integer = Data([3, 0, 0, 0, 1])
        let seed = Array(repeating: integer, count: occupied)
        let pool = JVMConstantPool()
        var reference = LegacyJVMConstantPool(seed: seed)
        try pool.seed(JVMRawConstantPool.parse([UInt8](serializedPool(seed)), at: 0).pool)

        let long = Data([5, 0, 0, 0, 0, 0, 0, 0, 3])
        let constants: [(JVMConstant, Data, Bool)] = [
            (.long(3), long, true),
            (.int(2), Data([3, 0, 0, 0, 2]), false),
            (.double(1), Data([6, 0x3F, 0xF0, 0, 0, 0, 0, 0, 0]), true),
            (.long(3), long, true),
            (.boolean(true), integer, false),
        ]
        for (constant, key, wide) in constants {
            let expected = reference.intern(key, wide: wide)
            do {
                let actual = try pool.constant(constant)
                #expect(actual == expected)
            } catch JVMEmissionError.limit(let message) {
                #expect(expected == nil)
                #expect(message == "JVM constant pool exceeds 65534 entries.")
            }
        }
        let parsed = try checkPoolBytes(pool, against: reference)
        #expect(parsed.count == Int(UInt16.max))
        #expect(parsed.integer(1) == 1)
    }

    private func checkPoolBytes(_ pool: JVMConstantPool, against reference: LegacyJVMConstantPool) throws -> JVMRawConstantPool {
        var actual = JVMBytes()
        pool.write(to: &actual)
        try #require(actual.data == serializedPool(reference.entries))
        let parsed = try JVMRawConstantPool.parse([UInt8](actual.data), at: 0)
        #expect(parsed.end == actual.data.count)
        return parsed.pool
    }
}

private func serializedPool(_ entries: [Data]) -> Data {
    var bytes = JVMBytes()
    bytes.u2(UInt16(entries.count + 1))
    for entry in entries { bytes.data.append(entry) }
    return bytes.data
}

private struct LegacyJVMConstantPool {
    private(set) var entries: [Data] = []
    private var indices: [Data: UInt16] = [:]

    init(seed: [Data]) {
        let placeholder = Data([3, 0, 0, 0, 0])
        for original in seed {
            let entry = original.first == 17 || original.first == 18 ? placeholder : original
            entries.append(entry)
            if !entry.isEmpty, indices[entry] == nil { indices[entry] = UInt16(entries.count) }
        }
    }

    mutating func intern(_ entry: Data, wide: Bool) -> UInt16? {
        if let index = indices[entry] { return index }
        guard entries.count + (wide ? 2 : 1) <= 65_534 else { return nil }
        let index = UInt16(entries.count + 1)
        entries.append(entry)
        if wide { entries.append(Data()) }
        indices[entry] = index
        return index
    }
}
#endif
