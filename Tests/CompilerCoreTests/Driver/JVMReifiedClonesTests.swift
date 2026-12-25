@testable import CompilerCore
import Testing

struct JVMReifiedClonesTests {
    private static func body(_ instructions: [UInt8]) -> JVMReifiedBody {
        func utf8(_ text: String) -> [UInt8] {
            [1, 0, UInt8(text.utf8.count)] + Array(text.utf8)
        }

        var pool: [[UInt8]] = [
            utf8(JVMReifiedBody.markerOwner),
            [7, 0, 1],
            utf8(JVMReifiedBody.markerName),
            utf8("(ILjava/lang/String;)V"),
            [12, 0, 3, 0, 4],
            [10, 0, 2, 0, 5],
            utf8("T"),
            [8, 0, 7],
            utf8(JVMReifiedBody.needClassReificationName),
            [12, 0, 9, 0, 4],
            [10, 0, 2, 0, 10],
            utf8("fixture/Other"),
            [7, 0, 12],
            [10, 0, 13, 0, 5],
            [12, 0, 3, 0, 0],
            [10, 0, 2, 0, 15],
            [8, 0, 0],
            [3, 0xff, 0xff, 0xff, 0xfe],
            utf8("R?"),
            [11, 0, 2, 0, 5],
            [9, 0, 2, 0, 5],
        ]
        pool.append(contentsOf: Array(repeating: [3, 0, 0, 0, 0], count: 256 - pool.count))
        pool.append([8, 0, 19])
        pool.append([3, 0x80, 0, 0, 0])

        let length = UInt32(instructions.count)
        let code: [UInt8] = [
            0, 4, 0, 2,
            UInt8(truncatingIfNeeded: length >> 24), UInt8(truncatingIfNeeded: length >> 16),
            UInt8(truncatingIfNeeded: length >> 8), UInt8(truncatingIfNeeded: length),
        ] + instructions + [0, 0, 0, 0]
        let count = UInt16(pool.count + 1)
        let header: [UInt8] = [0xca, 0xfe, 0xba, 0xbe, 0, 0, 0, 52, UInt8(count >> 8), UInt8(truncatingIfNeeded: count)]
        let prefix = header + pool.flatMap { $0 }
        return JVMReifiedBody(classBytes: prefix + code, codeOffset: prefix.count, codeSize: code.count)
    }

    @Test
    func narrowAndWideLoadsPreserveOverlappingAndRepeatedSites() throws {
        let body = Self.body([
            0x06, 0x12, 8, 0xb8, 0, 6,
            0x07, 0x13, 1, 1, 0xb8, 0, 20, 0x12, 8,
            0x06, 0x12, 8, 0xb8, 0, 21, 0xc1, 0, 2,
            0xb1,
        ])
        let analysis = try body.analyze()
        #expect(analysis.requiresReification)
        #expect(analysis.unsupported == nil)
        #expect(analysis.sites.map(\.start) == [0, 6, 15])
        #expect(analysis.sites.map(\.end) == [7, 15, 24])
        #expect(analysis.sites.map(\.identifier) == ["T", "R?", "T"])
        #expect(analysis.sites.map(\.operation) == [3, 4, 3])
        #expect(analysis.sites.map(\.placeholderOpcode) == [0x07, 0x12, 0xc1])
        let knownPool = try body.analyze(pool: analysis.pool)
        #expect(knownPool.sites.map(\.start) == analysis.sites.map(\.start))
    }

    @Test(arguments: [
        ([UInt8(0x02)], -1),
        ([0x10, 0x80], -128),
        ([0x11, 0x80, 0], -32768),
        ([0x12, 18], -2),
        ([0x13, 1, 2], Int(Int32.min)),
    ])
    func signedOperationPushes(_ push: [UInt8], _ operation: Int) throws {
        let analysis = try Self.body(push + [0x12, 8, 0xb8, 0, 6, 0xb1]).analyze()
        let site = try #require(analysis.sites.first)
        #expect(site.operation == operation)
        #expect(site.end == push.count + 6)
    }

    @Test
    func badReferencesAreIgnoredAndInvalidSitesNeedAReasonToReify() throws {
        let ignored = try Self.body([
            0x06, 0x12, 8, 0xb8, 0, 14, 0x00,
            0x06, 0x12, 8, 0xb8, 0, 16, 0x00,
            0x06, 0x12, 8, 0xb8, 0xff, 0xff, 0x00,
            0x06, 0x12, 17, 0xb8, 0, 6, 0x00,
            0x06, 0x12, 8, 0xb8, 0, 6,
        ]).analyze()
        #expect(ignored.sites.isEmpty)
        #expect(!ignored.requiresReification)
        #expect(ignored.unsupported == nil)

        let badReferences = try Self.body([
            0x06, 0x12, 8, 0xb8, 0, 14, 0x00,
            0x06, 0x12, 8, 0xb8, 0, 16, 0x00,
            0x06, 0x12, 8, 0xb8, 0xff, 0xff, 0x00,
            0xb8, 0, 11, 0xb1,
        ]).analyze()
        #expect(badReferences.sites.isEmpty)
        #expect(badReferences.requiresReification)
        #expect(badReferences.unsupported == "a lambda or object that needs class reification")

        let incomplete = try Self.body([
            0x06, 0x12, 8, 0xb8, 0, 6, 0x00,
            0x06, 0x12, 8, 0xb8, 0, 6,
        ]).analyze()
        #expect(incomplete.sites.count == 1)
        #expect(incomplete.requiresReification)
        #expect(incomplete.unsupported == "an unrecognized reifiedOperationMarker call")
    }

    @Test
    func invokedynamicDiagnosticTakesPriorityOnlyForReifiedBodies() throws {
        let dynamic: [UInt8] = [0xba, 0, 0, 0, 0]
        let invalid: [UInt8] = [0xb8, 0, 6]
        let needsClass: [UInt8] = [0xb8, 0, 11]
        for instructions in [dynamic + invalid + needsClass, needsClass + invalid + dynamic] {
            let analysis = try Self.body(instructions).analyze()
            #expect(analysis.requiresReification)
            #expect(analysis.unsupported == "invokedynamic")
        }
        let invalidAndClass = try Self.body(invalid + needsClass).analyze()
        #expect(invalidAndClass.unsupported == "an unrecognized reifiedOperationMarker call")
        let dynamicOnly = try Self.body(dynamic).analyze()
        #expect(!dynamicOnly.requiresReification)
        #expect(dynamicOnly.unsupported == nil)
    }

    @Test
    func switchAndWideOperandsAreNotScannedAsOpcodes() throws {
        let prefix: [UInt8] = [
            0x00, 0xaa, 0, 0,
            0, 0, 0, 0xba,
            0xff, 0xff, 0xff, 0xff,
            0xff, 0xff, 0xff, 0xff,
            0, 0xb8, 0, 6,
            0xc4, 0x84, 0, 0, 0xba, 0,
        ]
        let code = prefix + [0x06, 0x12, 8, 0xb8, 0, 6, 0xb1]
        let analysis = try Self.body(code).analyze()
        #expect(analysis.sites.map(\.start) == [26])
        #expect(analysis.sites.map(\.end) == [33])
        #expect(analysis.unsupported == nil)
        #expect(JVMBytecode.length(of: code, at: 1) == 19)
        #expect(JVMBytecode.length(of: code, at: 20) == 6)
        #expect(throws: JVMRawCode.Invalid.self) { try Self.body(Array(code.dropLast(2))).analyze() }

        let switchCode: [UInt8] = [0xab, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 40] + Array(repeating: 0, count: 320)
        #expect(JVMBytecode.length(of: switchCode, at: 0) == 332)
        #expect(JVMBytecode.length(of: Array(switchCode.dropLast()), at: 0) == nil)
        #expect(try Self.body(switchCode).analyze().sites.isEmpty)
    }
}

extension JVMReifiedClonesTests {
    @Test(arguments: [(8, 3), (9, 2), (10, 1), (11, 0)])
    func switchLengthsAcrossAlignedHeaderWindows(_ pc: Int, _ padding: Int) {
        let tableHeader: [UInt8] = [0, 0, 0, 0, 0xff, 0xff, 0xff, 0xfe, 0, 0, 0, 1]
        let lookupHeader: [UInt8] = [0, 0, 0, 0, 0, 0, 0, 2]
        let cases: [(UInt8, [UInt8], Int, Int)] = [
            (0xaa, tableHeader, 16, 29),
            (0xab, lookupHeader, 16, 25),
        ]
        for (opcode, header, payload, unpaddedLength) in cases {
            let prefix = Array(repeating: UInt8(0), count: pc) + [opcode]
                + Array(repeating: UInt8(0), count: padding)
            let code = prefix + header + Array(repeating: UInt8(0), count: payload)
            #expect(JVMBytecode.length(of: code, at: pc) == unpaddedLength + padding)
            #expect(JVMBytecode.length(of: Array(code.dropLast()), at: pc) == nil)
            #expect(JVMBytecode.length(of: prefix + header.dropLast(), at: pc) == nil)
        }
    }
}
