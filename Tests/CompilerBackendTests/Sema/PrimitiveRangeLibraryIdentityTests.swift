@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct PrimitiveRangeLibraryIdentityTests {
    private func build(_ source: String, at destination: URL) throws {
        let path = "/virtual/producer.kt"
        let ctx = makeCompilationContext(inputs: [path], moduleName: "Provider", emit: .library,
            outputPath: destination.path, includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        try runToLowering(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        try CodegenPhase().run(ctx)
    }

    private func consumer(_ source: String, using library: URL) -> CompilationContext {
        let path = "/virtual/consumer.kt"
        let ctx = makeCompilationContext(inputs: [path], moduleName: "Consumer", emit: .kirDump,
            searchPaths: [library.path], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        return ctx
    }

    @Test
    func importedScalarExtensionsStayOnScalarsAndRangeResultsSurviveTheBoundary() throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("Provider.kklib")
        try build("""
        package scalar

        fun Int.toList(): Int = this
        fun Int.take(n: Int): Int = this + n
        fun Int.drop(n: Int): Int = this + n
        fun Int.sorted(): Int = this
        fun Int.first(): String = "bad"
        val Int.start: String get() = "bad"
        fun ints() = 1..3
        fun unsigned() = 1u..3u
        fun chars() = 'a'..'c'
        fun progress() = 3 downTo 1
        """, at: library)

        let ctx = consumer("""
        import scalar.*
        fun list(): List<Int> = (1..3).toList()
        fun head(): Int = (1..3).first()
        fun start(): Int = (1..3).start
        fun control(): Int = 1.toList()
        fun propertyControl(): String = 1.start
        fun fromLibrary(): List<Int> = ints().toList()
        fun value(): Int = ints().start
        fun firstChar(): Char = chars().first
        fun firstUInt(): UInt = unsigned().first
        fun descending(): Int = progress().first
        fun stepped(): Int = (ints() step 2).first
        fun steppedChar(): Char = (chars() step 2).first
        fun steppedUInt(): UInt = (unsigned() step 2).first
        """, using: library)
        try runToLowering(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        #expect(!ctx.warningDiagnostics.contains { $0.code == "KSWIFTK-LIB-0004" })
        #expect(ctx.symbol("kotlin.ranges.IntRange") == nil)
        let module = try #require(ctx.kir)
        for (function, runtime) in [
            ("list", "__kk_range_toList"),
            ("head", "__kk_range_first_orThrow"),
            ("start", "__kk_range_first"),
            ("fromLibrary", "__kk_range_toList"),
            ("value", "__kk_range_first"),
            ("stepped", "__kk_op_step"),
            ("steppedChar", "__kk_char_range_step"),
            ("steppedUInt", "__kk_uint_step"),
        ] {
            let body = try findKIRFunctionBody(named: function, in: module, interner: ctx.interner)
            #expect(body.contains { instruction in
                guard case let .call(_, name, _, _, _, _, _, _) = instruction else { return false }
                return ctx.interner.resolve(name) == runtime
            })
        }

        let missing = consumer("""
        import scalar.*
        fun take(): List<Int> = (1..3).take(1)
        fun drop(): List<Int> = (1..3).drop(1)
        fun sorted(): List<Int> = (1..3).sorted()
        """, using: library)
        try runSema(missing)
        assertExpectedDiagnostics([.error("KSWIFTK-SEMA-0024", count: 3)], in: missing)
    }

    @Test
    func importedRangeClassRetainsInheritedAndExtensionMembers() throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("Provider.kklib")
        try build("""
        package kotlin.ranges
        open class IntProgression {
            val mark: String get() = "member"
            fun trace(): String = mark
        }
        class IntRange : IntProgression()
        fun IntProgression.show(): String = mark
        """, at: library)
        let ctx = consumer("""
        import kotlin.ranges.*
        fun Int.trace(): Int = this
        val Int.mark: Int get() = this
        fun Int.show(): Int = this
        fun member(): String = (1..3).trace()
        fun property(): String = (1..3).mark
        fun extension(): String = (1..3).show()
        fun safe(r: IntRange?): String? = r?.trace()
        fun ordinary(): Int = 1.trace()
        """, using: library)
        try runToLowering(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        #expect(ctx.symbol("kotlin.ranges.IntRange") != nil)
    }


    @Test(arguments: [false, true])
    func rangeProgressionJoinsRetainTheirCarrierAcrossLibraryBoundary(imported: Bool) throws {
        let producer = """
            package carrierproducer
            fun <T> id(v: T): T = v
            fun intRange() = 1..3
            fun intProgression() = 3 downTo 1
            fun intJoin(flag: Boolean) = if (flag) 1..3 else 3 downTo 1
            fun intGenericJoin(flag: Boolean) = id(if (flag) 1..3 else 3 downTo 1)
            fun longRange() = 1L..3L
            fun longProgression() = 3L downTo 1L
            fun longJoin(flag: Boolean) = if (flag) 1L..3L else 3L downTo 1L
            fun longGenericJoin(flag: Boolean) = id(if (flag) 1L..3L else 3L downTo 1L)
            fun charRange() = 'a'..'c'
            fun charProgression() = 'c' downTo 'a'
            fun charJoin(flag: Boolean) = if (flag) 'a'..'c' else 'c' downTo 'a'
            fun charGenericJoin(flag: Boolean) = id(if (flag) 'a'..'c' else 'c' downTo 'a')
            fun uintRange() = 1u..3u
            fun uintProgression() = 3u downTo 1u
            fun uintJoin(flag: Boolean) = if (flag) 1u..3u else 3u downTo 1u
            fun uintGenericJoin(flag: Boolean) = id(if (flag) 1u..3u else 3u downTo 1u)
            fun ulongRange() = 1uL..3uL
            fun ulongProgression() = 3uL downTo 1uL
            fun ulongJoin(flag: Boolean) = if (flag) 1uL..3uL else 3uL downTo 1uL
            fun ulongGenericJoin(flag: Boolean) = id(if (flag) 1uL..3uL else 3uL downTo 1uL)
            """
        let uses = """
            import carrierproducer.*
            fun intEndpoint(flag: Boolean): Int = intJoin(flag).first
            fun intGenericEndpoint(flag: Boolean): Int = intGenericJoin(flag).first
            fun longEndpoint(flag: Boolean): Long = longJoin(flag).first
            fun longGenericEndpoint(flag: Boolean): Long = longGenericJoin(flag).first
            fun charEndpoint(flag: Boolean): Char = charJoin(flag).first
            fun charGenericEndpoint(flag: Boolean): Char = charGenericJoin(flag).first
            fun uintEndpoint(flag: Boolean): UInt = uintJoin(flag).first
            fun uintGenericEndpoint(flag: Boolean): UInt = uintGenericJoin(flag).first
            fun ulongEndpoint(flag: Boolean): ULong = ulongJoin(flag).first
            fun ulongGenericEndpoint(flag: Boolean): ULong = ulongGenericJoin(flag).first
            """
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("JoinProvider.kklib")
        let producerPath = "/virtual/range-join-provider.kt"
        let consumerPath = "/virtual/range-join-client.kt"
        if imported {
            try build(producer, at: library)
            try #require(FileManager.default.fileExists(atPath: library.appendingPathComponent("metadata.bin").path))
        }
        let ctx = makeCompilationContext(
            inputs: imported ? [consumerPath] : [producerPath, consumerPath],
            searchPaths: imported ? [library.path] : [],
            includeStdlib: false, allowDefaultStdlibLibrary: false
        )
        if !imported {
            _ = ctx.sourceManager.addFile(path: producerPath, contents: Data(producer.utf8))
        }
        _ = ctx.sourceManager.addFile(path: consumerPath, contents: Data(uses.utf8))
        try runToLowering(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let interner = ctx.interner
        let kir = try #require(ctx.kir)
        func returnType(_ name: String) throws -> TypeID {
            let symbol = try #require(sema.symbols.lookup(
                fqName: ["carrierproducer", name].map(interner.intern)
            ))
            let info = try #require(sema.symbols.symbol(symbol))
            #expect(info.flags.contains(.importedLibrary) == imported)
            return try #require(sema.symbols.functionSignature(for: symbol)).returnType
        }
        for (prefix, rangeKind, progressionKind) in [
            ("int", MemberDispatchReceiverKind.intRange, MemberDispatchReceiverKind.intProgression),
            ("long", .longRange, .longProgression),
            ("char", .charRange, .charProgression),
            ("uint", .uintRange, .uintProgression),
            ("ulong", .ulongRange, .ulongProgression),
        ] {
            let range = try returnType(prefix + "Range")
            let progression = try returnType(prefix + "Progression")
            guard case let .classType(rangeClass) = sema.types.kind(of: range),
                  case let .classType(progressionClass) = sema.types.kind(of: progression)
            else {
                Issue.record("Expected distinct private carrier identities for \(prefix)")
                continue
            }
            #expect(sema.symbols.isRangeCarrier(rangeClass.classSymbol))
            #expect(sema.symbols.isRangeCarrier(progressionClass.classSymbol))
            #expect(rangeClass.classSymbol != progressionClass.classSymbol)
            #expect(sema.symbols.directSupertypes(for: rangeClass.classSymbol) == [progressionClass.classSymbol])
            #expect(sema.types.directNominalSupertypes(for: rangeClass.classSymbol) == [progressionClass.classSymbol])
            #expect(sema.types.directNominalSupertypes(for: progressionClass.classSymbol).isEmpty)
            #expect(sema.types.isSubtype(range, progression))
            #expect(!sema.types.isSubtype(progression, range))
            #expect(sema.types.lub([range, progression]) == progression)
            #expect(sema.types.lub([progression, range]) == progression)
            #expect(sema.types.isSubtype(sema.types.makeNullable(range), sema.types.makeNullable(progression)))
            #expect(!sema.types.isSubtype(sema.types.makeNullable(range), progression))
            #expect(MemberRuntimeDispatch.rangeReceiverKind(for: range, sema: sema, interner: interner) == rangeKind)
            #expect(MemberRuntimeDispatch.rangeReceiverKind(for: progression, sema: sema, interner: interner) == progressionKind)
            for carrier in [rangeClass, progressionClass] {
                let symbol = try #require(sema.symbols.symbol(carrier.classSymbol))
                #expect(sema.symbols.lookupNominal(fqName: symbol.fqName) == nil)
            }
            for join in ["Join", "GenericJoin"] {
                #expect(try returnType(prefix + join) == progression)
            }
            for endpoint in ["Endpoint", "GenericEndpoint"] {
                let body = try findKIRFunctionBody(named: prefix + endpoint, in: kir, interner: interner)
                let firstCalls = body.filter { instruction in
                    guard case let .call(symbol, callee, args, result, canThrow, thrownResult, _, _) = instruction else { return false }
                    return symbol == nil && interner.resolve(callee) == "__kk_range_first"
                        && args.count == 1 && result != nil && !canThrow && thrownResult == nil
                }
                #expect(firstCalls.count == 1)
            }
        }
    }

}
