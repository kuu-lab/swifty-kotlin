#if os(macOS)
@testable import CompilerCore
@testable import CompilerTestSupport
import RuntimeABI
@testable import CompilerBackend
import Foundation
import TestStdlibCache
import Testing

@Suite(.serialized)
struct CInteropPointerElementOpsExecutionTests {
    @Test
    func pointerElementOpsCompileAndRun() throws {
        TestStdlibCache.shared.prepare()
        let artifact = try #require(CompilerOptions.defaultStdlibLibraryPath)
        let files = FileManager.default
        let directory = files.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try files.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: directory) }
        let source = directory.appendingPathComponent("main.kt")
        try """
        @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
        import kotlinx.cinterop.*

        fun main() {
            memScoped {
                val arr = allocArray<IntVar>(3)
                arr[0] = 10
                arr[1] = 20
                arr[2] = 30
                println(arr[0].value)
                println(arr[2].value)
                val p = arr.getPointer(this)
                println(p[1].value)
                val q = arr + 1
                println(q!![0].value)
                println(q!![1].value)
                arr[0] = 99
                println(arr[0L].value)
                val r = arr + 2L
                println(r!![0].value)
                println(arr.reinterpret<LongVar>()[0].value)

                val bytes = allocArray<ByteVar>(2)
                bytes[0] = 65
                bytes[1] = -1
                println(bytes[0])
                println(bytes[1])
                val byteNext = bytes + 1
                println(byteNext!![0])

                val shorts = allocArray<ShortVar>(2)
                shorts[0] = -30000
                shorts[1] = 123
                println(shorts[0].value)
                println(shorts[1].value)

                val longs = allocArray<LongVar>(2)
                longs[0] = 1234567890123L
                longs[1] = -5L
                println(longs[0].value)
                println(longs[1].value)
                val lp = longs + 1
                println(lp!![0].value)
                val words = longs.reinterpret<IntVar>()
                val restored: CPointer<LongVar> = words.reinterpret()
                println(words.toLong() == longs.toLong())
                println((words + 2)!!.toLong() == lp!!.toLong())
                restored[1] = 9876543210123L
                println(longs[1].value)
                longs[0] = 17L
                println(restored[0].value)

                val dbls = allocArray<DoubleVar>(2)
                dbls[0] = 3.14
                dbls[1] = -2.5
                println(dbls[0].value)
                println(dbls[1].value)

                println(arr.rawValue.toLong() != 0L)

                val ints = allocArray<IntVar>(2)
                ints[0] = 11
                ints[1] = 22
                val ptrs = allocArray<CPointerVarOf<CPointer<IntVar>>>(2)
                ptrs[0] = ints + 0
                ptrs[1] = ints + 1
                println(ptrs[0].value.toLong() == ints.toLong())
                println(ptrs[1].value.toLong() == (ints + 1)!!.toLong())
                println(ptrs[0].value.pointed.value)
                println(ptrs[0].value[1].value)
                println((ptrs[0].value + 1)!![0].value)
                val pp = ptrs + 1
                println(pp!![0].value.toLong() == (ints + 1)!!.toLong())
                ptrs[0] = null
                println(ptrs[1].value.toLong() == (ints + 1)!!.toLong())

                arr.pointed.value = 7
                println(arr[0].value)
            }
        }
        """.write(to: source, atomically: true, encoding: .utf8)
        let executable = directory.appendingPathComponent("main")
        let ctx = try runCodegenPipeline(
            inputPath: source.path, moduleName: "CInteropPointerElementOps", outputPath: executable.path,
            optLevel: .O0,
            allowDefaultStdlibLibrary: false, stdlibLibraryPath: artifact
        )
        try LinkPhase().run(ctx)
        let result = try CommandRunner.run(executable: executable.path, arguments: [])
        #expect(result.exitCode == 0)
        #expect(result.stderr.isEmpty)
        #expect(result.stdout == """
        10
        30
        20
        20
        30
        99
        30
        85899346019
        65
        -1
        -1
        -30000
        123
        1234567890123
        -5
        -5
        true
        true
        9876543210123
        17
        3.14
        -2.5
        true
        true
        true
        11
        22
        22
        true
        true
        7

        """)
    }
}
@Suite
struct CInteropPointerPropertyTokenTests {
    private static let pointerCalls = """
        @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
        import kotlinx.cinterop.*
        fun readInt(slot: CPointerVar<IntVar>): CPointer<IntVar> = slot.value
        fun readSafeInt(slot: CPointerVarOf<CPointer<IntVar>>?): CPointer<IntVar>? = slot?.value
        fun readByte(slot: CPointerVarOf<CPointer<ByteVar>>): CPointer<ByteVar> = slot.value
        fun readSafeByte(slot: CPointerVarOf<CPointer<ByteVar>>?): CPointer<ByteVar>? = slot?.value
        fun readLong(slot: CPointerVarOf<CPointer<LongVar>>): CPointer<LongVar> = slot.value
        fun readSafeLong(slot: CPointerVarOf<CPointer<LongVar>>?): CPointer<LongVar>? = slot?.value
        fun storeInt(slot: CPointerVarOf<CPointer<IntVar>>, value: CPointer<IntVar>) { slot.value = value }
        """

    private func addFixture(to ctx: CompilationContext, sourceOwned: Bool = true) throws {
        let sources = try BundledStdlib.collectBundledStdlibSources()
        for suffix in ["/internal/Annotations.kt", "/cinterop/ArenaScopes.kt"] + (sourceOwned ? ["/cinterop/CPointer.kt", "/cinterop/CPointerVarOf.kt"] : []) {
            let source = try #require(sources.first { $0.path.hasSuffix(suffix) })
            _ = ctx.sourceManager.addFile(path: source.path, contents: source.contents, origin: .bundledStdlib)
        }
        _ = ctx.sourceManager.addFile(
            path: "/virtual/pointer-token-print.kt",
            contents: Data("""
                @kotlin.internal.KsSymbolName("__kk_println_raw")
                public external fun printRaw(value: String): Unit
                """.utf8),
            origin: .bundledStdlib
        )
    }

    private func produceArtifact(at library: URL, sourceOwned: Bool = true) throws {
        let producer = makeCompilationContext(inputs: [], moduleName: "PointerToken", emit: .library, outputPath: library.path, includeStdlib: false, stdlibOnly: true)
        try addFixture(to: producer, sourceOwned: sourceOwned)
        try runToLowering(producer)
        try #require(!producer.diagnostics.hasError)
        try CodegenPhase().run(producer)
    }

    @Test
    func descriptorRequiresExactExplicitABIResultTokenRole() throws {
        let spec = try #require(RuntimeABISpec.byName["kk_cvar_cpointer_load"])
        let descriptor = try #require(spec.propertyGetterResultTypeToken)
        #expect(descriptor.nominalFQName == ["kotlinx", "cinterop", "CPointer"])
        #expect(descriptor.typeArgumentCount == 1)
        #expect(descriptor.argumentIndex == 0)
        #expect(RuntimeABISpec.allFunctions.filter { $0.propertyGetterResultTypeToken != nil }.map(\.name) == ["kk_cvar_cpointer_load"])
        // The role is the contract, independent of a hypothetical function
        // rename; an unrelated ABI, wrong type or nonterminal role is not it.
        func candidate(_ parameters: [RuntimeABIParameter], throwing: Bool = false) -> RuntimeABIFunctionSpec {
            RuntimeABIFunctionSpec(name: "arbitrary", parameters: parameters, returnType: .intptr, section: "test", isThrowing: throwing)
        }
        #expect(candidate(spec.parameters).propertyGetterResultTypeToken == descriptor)
        #expect(candidate(Array(spec.parameters.reversed())).propertyGetterResultTypeToken == nil)
        #expect(candidate([spec.parameters[0], RuntimeABIParameter(name: "pointeeTypeToken", type: .int32)]).propertyGetterResultTypeToken == nil)
        #expect(candidate(spec.parameters, throwing: true).propertyGetterResultTypeToken == nil)
        #expect(RuntimeABISpec.byName["__kk_atomic_int_load"]?.propertyGetterResultTypeToken == nil)
        #expect(RuntimeABISpec.byName["unknown_link"]?.propertyGetterResultTypeToken == nil)
    }

    @Test(arguments: [false, true])
    func typedPropertyResultsKeepTheirPointeeTokens(imported: Bool) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("PointerToken.kklib")
        if imported { try produceArtifact(at: library) }
        let path = "/virtual/pointer-token-calls.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false, stdlibLibraryPath: imported ? library.path : nil)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(Self.pointerCalls.utf8))
        if !imported { try addFixture(to: ctx) }
        try runToLowering(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        let descriptor = try #require(RuntimeABISpec.byName["kk_cvar_cpointer_load"]?.propertyGetterResultTypeToken)
        #expect(descriptor.projectedType(from: sema.types.intType, sema: sema, interner: ctx.interner) == nil)
        let pointer = try #require(ctx.symbol("kotlinx.cinterop.CPointer"))
        let unknownPointer = sema.types.make(.classType(ClassType(classSymbol: pointer, args: [.star], nullability: .nonNull)))
        #expect(descriptor.projectedType(from: unknownPointer, sema: sema, interner: ctx.interner) == nil)
        var tokens: [String: Int64] = [:]
        for name in ["readInt", "readSafeInt", "readByte", "readSafeByte", "readLong", "readSafeLong"] {
            let symbol = try #require(ctx.symbol(name))
            let signature = try #require(sema.symbols.functionSignature(for: symbol))
            guard case let .classType(result) = sema.types.kind(of: signature.returnType) else {
                Issue.record("Expected pointer result type for \(name)")
                continue
            }
            let pointee = try #require(result.args.first?.projectionComponents.type)
            let expected = RuntimeTypeCheckToken.encode(type: pointee, sema: sema, interner: ctx.interner)
            #expect(expected != 0)
            tokens[name] = expected
            let function = try #require(findAllKIRFunctions(in: module).first { ctx.interner.resolve($0.name) == name })
            let loads = function.body.compactMap { instruction -> [KIRExprID]? in
                guard case let .call(_, callee, arguments, _, _, _, _, _) = instruction,
                      ctx.interner.resolve(callee) == "kk_cvar_cpointer_load"
                else { return nil }
                return arguments
            }
            #expect(loads.count == 1, "\(name)")
            let args = try #require(loads.first)
            #expect(args.count == 2, "\(name)")
            if args.count == 2 {
                #expect(module.arena.expr(args[1]) == .intLiteral(expected), "\(name)")
            }
        }
        for kind in ["Int", "Byte", "Long"] {
            #expect(tokens["read" + kind] == tokens["readSafe" + kind])
        }
        #expect(Set([tokens["readInt"], tokens["readByte"], tokens["readLong"]]).count == 3)
        let store = try #require(findAllKIRFunctions(in: module).first { ctx.interner.resolve($0.name) == "storeInt" })
        #expect(store.body.contains { instruction in
            guard case let .call(symbol, callee, arguments, _, canThrow, _, _, _) = instruction else { return false }
            return (symbol.flatMap { sema.symbols.externalLinkName(for: $0) } ?? ctx.interner.resolve(callee)) == "kk_cvar_cpointer_store" && arguments.count == 2 && !canThrow
        })
    }

    private static let referenceCalls = """
        @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
        import kotlinx.cinterop.*
        fun boundInt(slot: CPointerVarOf<CPointer<IntVar>>): CPointer<IntVar> = (slot::value).get()
        fun boundByte(slot: CPointerVarOf<CPointer<ByteVar>>): CPointer<ByteVar> = (slot::value).get()
        fun boundLong(slot: CPointerVarOf<CPointer<LongVar>>): CPointer<LongVar> = (slot::value).get()
        fun functionInt(slot: CPointerVarOf<CPointer<IntVar>>): CPointer<IntVar> {
            val getter: () -> CPointer<IntVar> = slot::value
            return getter()
        }
        fun functionByte(slot: CPointerVarOf<CPointer<ByteVar>>): CPointer<ByteVar> {
            val getter: () -> CPointer<ByteVar> = slot::value
            return getter()
        }
        fun functionLong(slot: CPointerVarOf<CPointer<LongVar>>): CPointer<LongVar> {
            val getter: () -> CPointer<LongVar> = slot::value
            return getter()
        }
        fun interface PointerGetter { fun get(): CPointer<IntVar> }
        fun samInt(slot: CPointerVarOf<CPointer<IntVar>>): CPointer<IntVar> {
            val getter = PointerGetter(slot::value)
            return getter.get()
        }
        """

    @Test(arguments: [false, true])
    func boundPointerPropertyReferenceUsesInstantiatedToken(imported: Bool) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("PointerToken.kklib")
        if imported { try produceArtifact(at: library) }
        let path = "/virtual/pointer-reference-calls.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false, stdlibLibraryPath: imported ? library.path : nil)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(Self.referenceCalls.utf8))
        if !imported { try addFixture(to: ctx) }
        try runToLowering(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        let expected = try Set(["Int", "Byte", "Long"].map { name in
            let symbol = try #require(ctx.symbol("bound" + name))
            let signature = try #require(sema.symbols.functionSignature(for: symbol))
            guard case let .classType(result) = sema.types.kind(of: signature.returnType) else {
                throw CompilerPipelineError.invalidInput("Expected pointer reference return type")
            }
            let pointee = try #require(result.args.first?.projectionComponents.type)
            return RuntimeTypeCheckToken.encode(type: pointee, sema: sema, interner: ctx.interner)
        })
        var actual: Set<Int64> = []
        var loadCount = 0
        for function in findAllKIRFunctions(in: module) {
            for instruction in function.body {
                guard case let .call(_, callee, arguments, _, canThrow, _, _, _) = instruction,
                      ctx.interner.resolve(callee) == "kk_cvar_cpointer_load"
                else { continue }
                loadCount += 1
                #expect(arguments.count == 2, "\(ctx.interner.resolve(function.name))")
                #expect(!canThrow)
                if arguments.count == 2, case let .intLiteral(token) = module.arena.expr(arguments[1]) {
                    actual.insert(token)
                }
            }
        }
        #expect(loadCount == 7)
        #expect(actual == expected)
    }

    @Test
    func erasedPointerPropertyReferenceCannotFabricateToken() throws {
        let path = "/virtual/erased-pointer-reference.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        try addFixture(to: ctx)
        _ = ctx.sourceManager.addFile(path: path, contents: Data("""
            @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
            import kotlinx.cinterop.*
            fun <T : CPointed> reference(slot: CPointerVarOf<CPointer<T>>): () -> CPointer<T> = slot::value
            """.utf8))
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        try BuildKIRPhase().run(ctx)
        #expect(ctx.diagnostics.diagnostics.contains {
            $0.code == "KSWIFTK-KIR-PROPERTY-TOKEN" && $0.severity == .error
        })
    }

    @Test(arguments: ["source", "artifact", "legacyArtifact"])
    func nativeBoundPointerPropertyReferencesKeepTypeAndIdentity(mode: String) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("PointerReference.kklib")
        let executable = directory.appendingPathComponent("pointer-reference")
        if mode != "source" { try produceArtifact(at: library, sourceOwned: mode == "artifact") }
        let path = "/virtual/pointer-reference-native.kt"
        let program = Self.referenceCalls + """

        fun main() {
            memScoped {
                val ints = allocArray<IntVar>(2)
                ints[0] = 11
                ints[1] = 22
                val intSlots = allocArray<CPointerVarOf<CPointer<IntVar>>>(2)
                intSlots[0] = ints
                intSlots[1] = ints
                val slot = intSlots[0]
                val neighbor = intSlots[1]
                printRaw(if (boundInt(slot)[1].value == 22 && functionInt(slot)[1].value == 22 && samInt(slot)[1].value == 22) "ok" else "bad")
                val first = slot::value
                val second = slot::value
                val different = neighbor::value
                val f: () -> CPointer<IntVar> = slot::value
                val g: () -> CPointer<IntVar> = slot::value
                val h: () -> CPointer<IntVar> = neighbor::value
                printRaw(if (first == second && first.hashCode() == second.hashCode() && first != different && first.name == "value" && f == g && f != h && f.hashCode() == g.hashCode()) "ok" else "bad")
                first.set((ints + 1)!!)
                printRaw(if (second.get().pointed.value == 22 && different.get().pointed.value == 11) "ok" else "bad")
                val bytes = allocArray<ByteVar>(2)
                bytes[0] = 7
                bytes[1] = 19
                val byteSlots = allocArray<CPointerVarOf<CPointer<ByteVar>>>(1)
                byteSlots[0] = bytes + 0
                printRaw(if (boundByte(byteSlots[0])[1].value == 19.toByte() && functionByte(byteSlots[0])[1].value == 19.toByte()) "ok" else "bad")

                val longs = allocArray<LongVar>(2)
                longs[0] = 1234567890123L
                longs[1] = 9876543210123L
                val longSlots = allocArray<CPointerVarOf<CPointer<LongVar>>>(1)
                longSlots[0] = longs + 0
                printRaw(if (boundLong(longSlots[0])[1].value == 9876543210123L && functionLong(longSlots[0])[1].value == 9876543210123L) "ok" else "bad")
            }
        }
        """
        let ctx = makeCompilationContext(inputs: [path], emit: .executable, outputPath: executable.path, includeStdlib: false, stdlibLibraryPath: mode != "source" ? library.path : nil)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(program.utf8))
        if mode == "source" { try addFixture(to: ctx) }
        try runToLowering(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        try CodegenPhase().run(ctx)
        do {
            try LinkPhase().run(ctx)
            let result = try CommandRunner.run(executable: executable.path, arguments: [])
            #expect(result.exitCode == 0)
            #expect(result.stderr.isEmpty)
            #expect(result.stdout == String(repeating: "ok\n", count: 5))
        } catch CommandRunnerError.nonZeroExit(let result) {
            Issue.record("Native command exit \(result.exitCode), stdout: \(result.stdout), stderr: \(result.stderr)")
        }
    }

    @Test(arguments: [false, true])
    func authoredGetterRejectsMissingConcretePointeeToken(erased: Bool) throws {
        let path = "/virtual/invalid-pointer-token.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        try addFixture(to: ctx)
        let propertyType = erased ? "CPointer<T>" : "Int"
        let typeParameters = erased ? "<T : CPointed>" : ""
        let ownerType = erased ? "Bad<T>" : "Bad"
        let functionTypeParameters = erased ? "<T : CPointed> " : ""
        _ = ctx.sourceManager.addFile(
            path: "/virtual/bad-pointer-token-stdlib.kt",
            contents: Data("""
                @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
                package probe
                import kotlinx.cinterop.*
                public class Bad\(typeParameters) {
                    @kotlin.internal.KsSymbolName("kk_cvar_cpointer_load")
                    public external val value: \(propertyType)
                }
                """.utf8),
            origin: .bundledStdlib
        )
        _ = ctx.sourceManager.addFile(path: path, contents: Data("""
            @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
            import kotlinx.cinterop.*
            import probe.Bad
            fun \(functionTypeParameters)readBad(slot: \(ownerType)): \(propertyType) = slot.value
            """.utf8))
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        try BuildKIRPhase().run(ctx)
        #expect(ctx.diagnostics.diagnostics.contains {
            $0.code == "KSWIFTK-KIR-PROPERTY-TOKEN" && $0.severity == .error
        })
    }

    @Test(arguments: ["source", "artifact", "legacyArtifact"])
    func nativeTypedPointerPropertyStrideAndNull(mode: String) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("PointerToken.kklib")
        let executable = directory.appendingPathComponent("pointer-token")
        if mode != "source" { try produceArtifact(at: library, sourceOwned: mode == "artifact") }
        let path = "/virtual/pointer-token-native.kt"
        let program = Self.pointerCalls + """

        fun main() {
            memScoped {
                val ints = allocArray<IntVar>(2)
                ints[0] = 11
                ints[1] = 22
                val intSlots = allocArray<CPointerVarOf<CPointer<IntVar>>>(2)
                storeInt(intSlots[0], ints)
                intSlots[1] = ints + 1
                val direct = readInt(intSlots[0])
                printRaw(if (direct.pointed.value == 11 && direct[1].value == 22) "ok" else "bad")
                val safe = readSafeInt(intSlots[0])!!
                printRaw(if (safe.pointed.value == 11 && safe[1].value == 22) "ok" else "bad")
                printRaw(if (readSafeInt(null) == null) "ok" else "bad")
                intSlots[0] = null
                printRaw(if (readSafeInt(intSlots[0]) == null && intSlots[1].value.pointed.value == 22) "ok" else "bad")

                val bytes = allocArray<ByteVar>(2)
                bytes[0] = 7
                bytes[1] = 19
                val byteSlots = allocArray<CPointerVarOf<CPointer<ByteVar>>>(1)
                byteSlots[0] = bytes + 0
                val byte = readByte(byteSlots[0])
                val safeByte = readSafeByte(byteSlots[0])!!
                printRaw(if (byte.pointed.value == 7.toByte() && byte[1].value == 19.toByte() && safeByte[1].value == 19.toByte()) "ok" else "bad")

                val longs = allocArray<LongVar>(2)
                longs[0] = 1234567890123L
                longs[1] = 9876543210123L
                val longSlots = allocArray<CPointerVarOf<CPointer<LongVar>>>(1)
                longSlots[0] = longs + 0
                val long = readLong(longSlots[0])
                val safeLong = readSafeLong(longSlots[0])!!
                printRaw(if (long.pointed.value == 1234567890123L && long[1].value == 9876543210123L && safeLong[1].value == 9876543210123L) "ok" else "bad")
            }
        }
        """
        let ctx = makeCompilationContext(inputs: [path], emit: .executable, outputPath: executable.path, includeStdlib: false, stdlibLibraryPath: mode != "source" ? library.path : nil)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(program.utf8))
        if mode == "source" { try addFixture(to: ctx) }
        try runToLowering(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        try CodegenPhase().run(ctx)
        do {
            try LinkPhase().run(ctx)
            let result = try CommandRunner.run(executable: executable.path, arguments: [])
            #expect(result.exitCode == 0)
            #expect(result.stderr.isEmpty)
            #expect(result.stdout == String(repeating: "ok\n", count: 6))
        } catch CommandRunnerError.nonZeroExit(let result) {
            Issue.record("Native command exit \(result.exitCode), stdout: \(result.stdout), stderr: \(result.stderr)")
        }
    }
}

#endif
