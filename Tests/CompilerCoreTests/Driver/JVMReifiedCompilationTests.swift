@testable import CompilerCore
import JVMFrontend
@testable import CompilerTestSupport
import CompilerJVMABI
import Foundation
import Testing

struct JVMReifiedClonesTests {
    @Test func sharedReifiedCarriersKeepCoreTypeIdentityAndAnalysis() throws {
        let body: CompilerJVMABI.JVMReifiedBody = Self.body([0xb1])
        let coreBody: CompilerCore.JVMReifiedBody = body
        let analyzed: CompilerCore.JVMReifiedBody.Analysis = try coreBody.analyze()
        let code: CompilerJVMABI.JVMRawCode = analyzed.code
        #expect(code.maxStack == 4)
        #expect(code.code == [0xb1])
        #expect(!code.stackMapHasNull)
        #expect(analyzed.sites.isEmpty)

        let clone = CompilerJVMABI.JVMReifiedClone(
            name: "clone", descriptor: "()V", body: body,
            patches: [.init(start: 0, end: 1, operation: .ldcClass("java/lang/String"))]
        )
        let coreClone: CompilerCore.JVMReifiedClone = clone
        #expect(coreClone.body.classBytes == body.classBytes)
        #expect(coreClone.patches.first?.start == 0)
    }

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

struct JVMReifiedTypeTests {
    @Test func eligibilityAndMarkersFollowJVMArrayProjections() throws {
        let context = try semaContext(from: """
        class Box<A>
        inline fun <reified T, U> marker(): Int = 0
        """, includeStdlib: false)
        let program = try JVMProgramBuilder(context: context)
        let types = program.sema.types
        let symbols = program.sema.symbols
        let function = try #require(context.symbol("marker"))
        let signature = try #require(symbols.functionSignature(for: function))
        let reifiedSymbol = try #require(signature.typeParameterSymbols.first)
        let plainSymbol = try #require(signature.typeParameterSymbols.dropFirst().first)
        let reified = types.make(.typeParam(TypeParamType(symbol: reifiedSymbol)))
        let plain = types.make(.typeParam(TypeParamType(symbol: plainSymbol)))
        let array = try #require(context.symbol("kotlin.Array"))
        let box = try #require(context.symbol("Box"))

        func arrayType(_ args: [TypeArg], _ nullability: Nullability = .nonNull) -> TypeID {
            types.make(.classType(ClassType(classSymbol: array, args: args, nullability: nullability)))
        }

        let inner = arrayType([.out(types.makeNullable(reified))])
        let cases: [(type: TypeID, valid: Bool, marker: String?)] = [
            (reified, true, "T"),
            (plain, false, nil),
            (arrayType([]), false, nil),
            (arrayType([.in(plain)]), true, nil),
            (arrayType([.in(reified)]), true, nil),
            (arrayType([.star]), true, nil),
            (arrayType([.invariant(types.intType)]), true, nil),
            (arrayType([.out(plain)]), false, nil),
            (arrayType([.invariant(arrayType([.out(plain)]))]), false, nil),
            (inner, true, "[T"),
            (arrayType([.invariant(inner)], .nullable), true, "[[T?"),
            (types.make(.classType(ClassType(classSymbol: box, args: [.invariant(plain)]))), true, nil),
        ]
        for (type, valid, marker) in cases {
            #expect(program.validReifiedArgument(type) == valid, "TypeID: \(type)")
            #expect(program.reifiedUse(type) == marker, "TypeID: \(type)")
        }

        program.inlineTypeArguments[plainSymbol] = reified
        #expect(program.validReifiedArgument(arrayType([.out(plain)])))
        #expect(program.reifiedUse(arrayType([.out(plain)])) == "[T")
        program.inlineTypeArguments[reifiedSymbol] = types.intType
        #expect(program.validReifiedArgument(arrayType([.out(plain)])))
        #expect(program.reifiedUse(arrayType([.out(plain)])) == nil)
    }
}

@Suite("JVM type-check selection")
struct JVMTypeCheckSelectionTests {

    @Test("JVM instruction emission preserves route shapes and evaluates each cast source once")
    func instructionEmissionPreservesRouteShapesAndSingleEvaluation() throws {
        let path = "/virtual/JVMTypeCheckSelection.kt"
        let source = """
        inline fun <reified T> unsafeReified(value: Any?): T = value as T
        inline fun <reified T> safeReified(value: Any?): T? = value as? T
        inline fun <reified T> instanceReified(value: Any?): Boolean = value is T

        fun source(): Any? = null

        fun main() {
            source() as String
            source() as? String
            source() is String
            source() as MutableList<String>
            source() as? MutableList<String>
        }
        """
        let options = CompilerOptions(
            moduleName: "JVMTypeCheckSelection",
            inputs: [path],
            outputPath: "/virtual/JVMTypeCheckSelection.jar",
            emit: .jvmJar,
            target: .hostDefault(),
            includeStdlib: false
        )
        let frontend = CompilerDriver().runFrontend(options: options, inMemorySources: [path: Data(source.utf8)])
        try #require(!frontend.context.diagnostics.hasError, "\(frontend.diagnostics)")
        let program = try #require(frontend.context.jvmProgram)
        let main = try #require(program.functions.first { $0.reference.name == "main" })

        let sourceCalls = main.instructions.filter { instruction in
            guard case let .call(reference, _, _) = instruction else { return false }
            return reference.name == "source"
        }
        #expect(sourceCalls.count == 5)

        let instanceTargets = main.instructions.compactMap { instruction -> String? in
            guard case let .instanceOf(_, target, _) = instruction else { return nil }
            return target
        }
        #expect(instanceTargets.contains("java/lang/String"))
        #expect(main.instructions.contains {
            if case .throwValue = $0 { return true }
            return false
        })
        #expect(main.instructions.contains {
            guard case let .foreignCall(method, _, _, _) = $0 else { return false }
            return method.owner == "java/lang/NullPointerException" && method.name == "<init>"
        })

        let intrinsicNames = main.instructions.compactMap { instruction -> String? in
            guard case let .foreignCall(method, _, _, _) = instruction,
                  method.owner == "kotlin/jvm/internal/TypeIntrinsics" else { return nil }
            return method.name
        }
        #expect(intrinsicNames.contains("asMutableList"))
        #expect(intrinsicNames.contains("isMutableList"))

        let reifiedOpcodes = program.functions.flatMap(\.instructions).compactMap { instruction -> Int? in
            guard case let .reifiedOperation(opcode, _, _, _) = instruction else { return nil }
            return opcode
        }
        #expect(reifiedOpcodes.contains(1))
        #expect(reifiedOpcodes.contains(2))
        #expect(reifiedOpcodes.contains(3))
    }

}

extension JVMReifiedClonesTests {
    @Test func fingerprintUsesFramedVersionedSemanticData() throws {
        let body = JVMReifiedBody(classBytes: [1, 2, 3], codeOffset: 1, codeSize: 2)
        func fingerprint(_ patches: [JVMReifiedClone.Patch], owner: String = "Owner", body override: JVMReifiedBody? = nil, helpers: [JVMFunction] = []) throws -> String {
            try JVMReifiedFingerprint.digest(owner: owner, name: "method", descriptor: "()V", body: override ?? body, patches: patches, helpers: helpers)
        }
        let operations: [JVMReifiedClone.Operation] = [
            .anewarray("T"), .checkcast("T"), .checkcastNotNull("T", message: ""),
            .instanceOf("T"), .ldcClass("T"),
            .helperCall(name: "a", descriptor: "()V", checkcast: nil),
            .helperCall(name: "a", descriptor: "()V", checkcast: ""),
            .helperCall(name: "a", descriptor: "()I", checkcast: nil),
        ]
        let patches = operations.map { JVMReifiedClone.Patch(start: 1, end: 2, operation: $0) }
        let digests = try patches.map { try fingerprint([$0]) }
        #expect(Set(digests).count == operations.count)
        #expect(try fingerprint(patches) == fingerprint(patches))
        #expect(try fingerprint(patches) != fingerprint(Array(patches.reversed())))
        #expect(try fingerprint([]) == "793c1b9e31a4fc1a")
        #expect(try fingerprint([]) != fingerprint(patches))
        #expect(try fingerprint(patches, owner: "Owner\u{1}") != fingerprint(patches))
        let shifted = JVMReifiedBody(classBytes: body.classBytes, codeOffset: 0, codeSize: 2)
        #expect(try fingerprint(patches) != fingerprint(patches, body: shifted))
        let resized = JVMReifiedBody(classBytes: body.classBytes, codeOffset: 1, codeSize: 1)
        #expect(try fingerprint(patches) != fingerprint(patches, body: resized))

        let value = JVMValue(slot: 0, type: .boolean)
        let reference = JVMFunctionReference(name: "helper", parameters: [], result: .boolean)
        func helper(_ instructions: [JVMInstruction]) -> JVMFunction {
            JVMFunction(reference: reference, isPrivate: false, locals: [value], parameterCount: 0,
                        instructions: instructions, parameterNames: [], isInternal: false)
        }
        let first = helper([.constant(.boolean(true), value), .returnValue(value)])
        let second = helper([.constant(.boolean(false), value), .returnValue(value)])
        #expect(try fingerprint(patches, helpers: [first]) != fingerprint(patches, helpers: [second]))
        #expect(throws: ReifiedUnsupported.self) {
            try fingerprint(patches, helpers: [helper([.print(value, newline: true)])])
        }
    }
}
