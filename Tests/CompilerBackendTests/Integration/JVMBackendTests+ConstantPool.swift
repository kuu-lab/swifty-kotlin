#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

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
