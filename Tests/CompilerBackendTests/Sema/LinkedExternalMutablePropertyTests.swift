@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct LinkedExternalMutablePropertyTests {
    private static let declaration = """
        package probe
        import kotlin.internal.KsSymbolName
        public class LinkedCounter @KsSymbolName("kk_atomic_int_create") constructor(initial: Int) {
            @set:KsSymbolName("__kk_atomic_int_store")
            @get:KsSymbolName("__kk_atomic_int_load")
            public external var value: Int
        }
        """

    private static let usage = """
        import probe.LinkedCounter
        fun read(counter: LinkedCounter): Int = counter.value
        fun write(counter: LinkedCounter) { counter.value = 11 }
        fun update(counter: LinkedCounter) { counter.value += 2 }
        """

    private func addFixture(to ctx: CompilationContext) throws {
        let source = try #require(BundledStdlib.collectBundledStdlibSources().first { $0.path.hasSuffix("/internal/Annotations.kt") })
        _ = ctx.sourceManager.addFile(path: source.path, contents: source.contents, origin: .bundledStdlib)
        _ = ctx.sourceManager.addFile(path: "/virtual/linked-counter.kt", contents: Data(Self.declaration.utf8), origin: .bundledStdlib)
    }

    @Test
    func sourceOwnsBothExternalAccessorLinks() throws {
        let path = "/virtual/linked-counter-consumer.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(Self.usage.utf8))
        try addFixture(to: ctx)
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let property = try #require(ctx.symbol("probe.LinkedCounter.value"))
        #expect(sema.symbols.externalLinkName(for: property) == "__kk_atomic_int_load")
        let getter = try #require(sema.symbols.extensionPropertyGetterAccessor(for: property))
        let setter = try #require(sema.symbols.extensionPropertySetterAccessor(for: property))
        #expect(sema.symbols.externalLinkName(for: getter) == "__kk_atomic_int_load")
        #expect(sema.symbols.externalLinkName(for: setter) == "__kk_atomic_int_store")
        #expect(sema.symbols.backingFieldSymbol(for: property) == nil)
        let owner = try #require(ctx.symbol("probe.LinkedCounter"))
        let ownerType = sema.types.make(.classType(ClassType(classSymbol: owner, args: [], nullability: .nonNull)))
        let getterSignature = try #require(sema.symbols.functionSignature(for: getter))
        let setterSignature = try #require(sema.symbols.functionSignature(for: setter))
        #expect(getterSignature.receiverType == ownerType)
        #expect(getterSignature.parameterTypes.isEmpty)
        #expect(getterSignature.returnType == sema.types.intType)
        #expect(setterSignature.receiverType == ownerType)
        #expect(setterSignature.parameterTypes == [sema.types.intType])
        #expect(setterSignature.returnType == sema.types.unitType)
        #expect(sema.symbols.nominalLayout(for: owner)?.fieldOffsets[property] == nil)
    }

    @Test(arguments: ["missing", "wrong-arity"])
    func rejectsIncompleteOrIncompatibleLinkedAccessors(kind: String) throws {
        let path = "/virtual/invalid-linked-counter-consumer.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data("fun main() {}".utf8))
        let annotations = try #require(BundledStdlib.collectBundledStdlibSources().first { $0.path.hasSuffix("/internal/Annotations.kt") })
        _ = ctx.sourceManager.addFile(path: annotations.path, contents: annotations.contents, origin: .bundledStdlib)
        let declaration = kind == "missing"
            ? Self.declaration.replacingOccurrences(of: "@set:KsSymbolName(\"__kk_atomic_int_store\")", with: "")
            : Self.declaration.replacingOccurrences(of: "__kk_atomic_int_store", with: "__kk_atomic_int_load")
        _ = ctx.sourceManager.addFile(path: "/virtual/invalid-linked-counter.kt", contents: Data(declaration.utf8), origin: .bundledStdlib)
        try runSema(ctx)
        #expect(ctx.diagnostics.diagnostics.contains {
            $0.code == "KSWIFTK-SEMA-EXTERNAL-ACCESSOR" && $0.message.contains("An ordinary linked external var")
        })
    }

    @Test
    func accessorLinkAnnotationsRemainBundledOnly() throws {
        let path = "/virtual/user-linked-counter.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        let annotations = try #require(BundledStdlib.collectBundledStdlibSources().first { $0.path.hasSuffix("/internal/Annotations.kt") })
        _ = ctx.sourceManager.addFile(path: annotations.path, contents: annotations.contents, origin: .bundledStdlib)
        _ = ctx.sourceManager.addFile(path: path, contents: Data("""
            import kotlin.internal.KsSymbolName
            class UserCounter {
                @set:KsSymbolName("__kk_atomic_int_store")
                @get:KsSymbolName("__kk_atomic_int_load")
                external var value: Int
            }
            """.utf8))
        try runSema(ctx)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0007" })
        #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-EXTERNAL-ACCESSOR" })
    }

    @Test
    func legacyBareAtomicValueStillUsesRuntimeCalls() throws {
        let path = "/virtual/legacy-atomic-value.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data("""
            @file:Suppress("DEPRECATION_ERROR")
            import kotlin.concurrent.AtomicInt
            fun legacy(a: AtomicInt) { a.value = 17; a.value += 1 }
            """.utf8))
        try runToLowering(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let function = try #require(findAllKIRFunctions(in: module).first { ctx.interner.resolve($0.name) == "legacy" })
        let calls = function.body.compactMap { instruction -> String? in
            guard case let .call(_, callee, _, _, _, _, _, _) = instruction else { return nil }
            let link = ctx.interner.resolve(callee)
            return ["__kk_atomic_int_load", "__kk_atomic_int_store"].contains(link) ? link : nil
        }
        #expect(calls == ["__kk_atomic_int_store", "__kk_atomic_int_load", "__kk_atomic_int_store"])
    }

    private func addPointerFixture(to ctx: CompilationContext, sourceOwned: Bool) throws {
        let sources = try BundledStdlib.collectBundledStdlibSources()
        let suffixes = ["/internal/Annotations.kt", "/cinterop/ArenaScopes.kt"]
            + (sourceOwned ? ["/cinterop/CPointer.kt", "/cinterop/CPointerVarOf.kt"] : [])
        for suffix in suffixes {
            let source = try #require(sources.first { $0.path.hasSuffix(suffix) })
            _ = ctx.sourceManager.addFile(path: source.path, contents: source.contents, origin: .bundledStdlib)
        }
    }

    @Test(arguments: ["unbounded", "wrong-setter", "wrong-payload-setter"])
    func genericPointerAccessorRequiresMatchingBoundAndSetter(kind: String) throws {
        let path = "/virtual/invalid-generic-pointer-var.kt"
        let consumer = "/virtual/invalid-generic-pointer-consumer.kt"
        let ctx = makeCompilationContext(inputs: [consumer], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: consumer, contents: Data("fun main() {}".utf8))
        try addPointerFixture(to: ctx, sourceOwned: false)
        let bound = kind == "unbounded" ? "" : " : CPointer<*>"
        let setter = switch kind {
        case "wrong-setter": "kk_cvar_cpointer_load"
        case "wrong-payload-setter": "kk_cvar_int_store"
        default: "kk_cvar_cpointer_store"
        }
        _ = ctx.sourceManager.addFile(path: path, contents: Data("""
            @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
            package probe
            import kotlinx.cinterop.*
            import kotlin.internal.KsSymbolName
            public class Bad<T\(bound)> {
                @get:KsSymbolName("kk_cvar_cpointer_load")
                @set:KsSymbolName("\(setter)")
                public external var value: T
            }
            """.utf8), origin: .bundledStdlib)
        try runSema(ctx)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-EXTERNAL-ACCESSOR" })
    }

    #if os(macOS)
    @Test(arguments: [false, true])
    func erasedKClassPointerPropertyRetainsMetadataButCannotInvoke(imported: Bool) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("PointerReflection.kklib")
        let executable = directory.appendingPathComponent("pointer-reflection")
        func fixture(_ ctx: CompilationContext) throws {
            try addPointerFixture(to: ctx, sourceOwned: true)
            // Exercise the real generated class-member metadata and the
            // runtime's reflection ABI, without requiring the unrelated
            // collection/Throwable source implementation closure.
            _ = ctx.sourceManager.addFile(
                path: "/virtual/pointer-reflection-abi.kt",
                contents: Data("""
                    import kotlin.reflect.KClass
                    import kotlin.internal.KsSymbolName
                    @KsSymbolName("__kk_println_raw")
                    public external fun printRaw(value: String): Unit
                    @KsSymbolName("__kk_kclass_members")
                    public external fun membersOf(type: KClass<*>): Any
                    @KsSymbolName("__kk_list_size")
                    public external fun memberCount(list: Any): Int
                    @KsSymbolName("__kk_list_get")
                    public external fun memberAt(list: Any, index: Int): Any
                    @KsSymbolName("__kk_kcallable_get_name")
                    public external fun memberName(member: Any): String
                    @KsSymbolName("__kk_kcallable_get_return_type")
                    public external fun memberType(member: Any): Any
                    @KsSymbolName("kk_array_new")
                    public external fun arguments(size: Int): Any
                    @KsSymbolName("kk_array_set")
                    public external fun setArgument(args: Any, index: Int, value: Any): Unit
                    @KsSymbolName("__kk_kcallable_call")
                    public external fun invokeMember(member: Any, args: Any): Any?
                    @KsSymbolName("__kk_throwable_toString")
                    public external fun exceptionDescription(error: Throwable): String
                    """.utf8), origin: .bundledStdlib
            )
        }
        if imported {
            let producer = makeCompilationContext(
                inputs: [], moduleName: "PointerReflection", emit: .library,
                outputPath: library.path, includeStdlib: false, stdlibOnly: true
            )
            try fixture(producer)
            try runToLowering(producer)
            try #require(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
            try CodegenPhase().run(producer)
        }
        let path = "/virtual/pointer-kclass-reflection.kt"
        let ctx = makeCompilationContext(
            inputs: [path], emit: .executable, outputPath: executable.path, includeStdlib: false,
            stdlibLibraryPath: imported ? library.path : nil
        )
        _ = ctx.sourceManager.addFile(path: path, contents: Data("""
            @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
            import kotlinx.cinterop.*
            fun main() {
                memScoped {
                    val ints = allocArray<IntVar>(1)
                    ints[0] = 7
                    val slots = allocArray<CPointerVarOf<CPointer<IntVar>>>(1)
                    slots[0] = ints
                    var found = false
                    val members = membersOf(CPointerVarOf::class)
                    var i = 0
                    while (i < memberCount(members)) {
                        val member = memberAt(members, i)
                        if (memberName(member) == "value") {
                            found = true
                            printRaw(if (memberType(member).toString() == "T") "ok" else "bad-type")
                            val repeated = membersOf(CPointerVarOf::class)
                            val again = memberAt(repeated, i)
                            printRaw(if (member == again && member.hashCode() == again.hashCode()) "ok" else "bad-identity")
                            try {
                                val args = arguments(1)
                                setArgument(args, 0, slots[0])
                                invokeMember(member, args)
                                printRaw("bad-invocation")
                            } catch (error: Throwable) {
                                printRaw(if (exceptionDescription(error) == "java.lang.UnsupportedOperationException: Callable has no invocation bridge.") "ok" else "bad-message")
                            }
                        }
                        i += 1
                    }
                    printRaw(if (found) "ok" else "missing")
                }
            }
            """.utf8))
        if !imported { try fixture(ctx) }
        try runToLowering(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        try CodegenPhase().run(ctx)
        try LinkPhase().run(ctx)
        let result = try CommandRunner.run(executable: executable.path, arguments: [])
        #expect(result.exitCode == 0)
        #expect(result.stderr.isEmpty)
        #expect(result.stdout == String(repeating: "ok\n", count: 4))
    }

    @Test(arguments: ["bare", "source", "artifact", "legacyArtifact"])
    func pointerValueOwnershipUsesExplicitLinksAndImplicitReceiver(mode: String) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("PointerOwnership.kklib")
        if mode == "artifact" || mode == "legacyArtifact" {
            let producer = makeCompilationContext(
                inputs: [], moduleName: "PointerOwnership", emit: .library,
                outputPath: library.path, includeStdlib: false, stdlibOnly: true
            )
            try addPointerFixture(to: producer, sourceOwned: mode == "artifact")
            try runToLowering(producer)
            try #require(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
            try CodegenPhase().run(producer)
        }
        let path = "/virtual/pointer-value-ownership.kt"
        let ctx = makeCompilationContext(
            inputs: [path], includeStdlib: false, stdlibLibraryPath: (mode == "artifact" || mode == "legacyArtifact") ? library.path : nil
        )
        _ = ctx.sourceManager.addFile(path: path, contents: Data("""
            @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
            import kotlinx.cinterop.*
            fun direct(slot: CPointerVarOf<CPointer<IntVar>>): CPointer<IntVar> = slot.value
            fun aliasRead(slot: CPointerVar<IntVar>): CPointer<IntVar> = slot.value
            fun CPointerVarOf<CPointer<IntVar>>.implicitRead(): CPointer<IntVar> = value
            fun store(slot: CPointerVarOf<CPointer<IntVar>>, next: CPointer<IntVar>) { slot.value = next }
            """.utf8))
        if mode == "source" || mode == "bare" { try addPointerFixture(to: ctx, sourceOwned: mode == "source") }
        try runToLowering(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let property = try #require(ctx.symbol("kotlinx.cinterop.CPointerVarOf.value"))
        let symbol = try #require(sema.symbols.symbol(property))
        #expect(sema.symbols.externalLinkName(for: property) == "kk_cvar_cpointer_load")
        #expect(symbol.flags.contains(.mutable))
        if mode == "bare" || mode == "legacyArtifact" {
            #expect(symbol.flags.contains(.synthetic))
        } else {
            if mode == "source" {
                #expect(symbol.declSite != nil)
                #expect(!symbol.flags.contains(.synthetic))
            } else {
                #expect(sema.symbols.isImportedStdlibSymbol(property))
            }
            let getter = try #require(sema.symbols.extensionPropertyGetterAccessor(for: property))
            let setter = try #require(sema.symbols.extensionPropertySetterAccessor(for: property))
            #expect(sema.symbols.externalLinkName(for: getter) == "kk_cvar_cpointer_load")
            #expect(sema.symbols.externalLinkName(for: setter) == "kk_cvar_cpointer_store")
            #expect(sema.symbols.backingFieldSymbol(for: property) == nil)
        }
        let owner = try #require(ctx.symbol("kotlinx.cinterop.CPointerVarOf"))
        let parameter = try #require(sema.types.nominalTypeParameterSymbols(for: owner).first)
        let bound = mode == "artifact"
            ? try #require(sema.types.nominalTypeParameterUpperBounds(for: owner)?.first)
            : sema.types.declaredUpperBounds(for: parameter)
        let pointer = try #require(ctx.symbol("kotlinx.cinterop.CPointer"))
        #expect(bound.contains {
            guard case let .classType(type) = sema.types.kind(of: $0) else { return false }
            return type.classSymbol == pointer && type.args == [.star]
        })
        let module = try #require(ctx.kir)
        let pointee = try #require(ctx.symbol("kotlinx.cinterop.IntVar"))
        let pointeeType = sema.types.make(.classType(ClassType(classSymbol: pointee, args: [], nullability: .nonNull)))
        let expected = RuntimeTypeCheckToken.encode(type: pointeeType, sema: sema, interner: ctx.interner)
        for name in ["direct", "aliasRead", "implicitRead", "store"] {
            let function = try #require(findAllKIRFunctions(in: module).first { ctx.interner.resolve($0.name) == name })
            var count = 0
            for instruction in function.body {
                guard case let .call(calledSymbol, callee, args, _, throwing, _, _, _) = instruction else { continue }
                let link = calledSymbol.flatMap { sema.symbols.externalLinkName(for: $0) } ?? ctx.interner.resolve(callee)
                guard link == (name == "store" ? "kk_cvar_cpointer_store" : "kk_cvar_cpointer_load") else { continue }
                count += 1
                #expect(args.count == 2)
                #expect(!throwing)
                if name != "store", args.count == 2 {
                    #expect(module.arena.expr(args[1]) == .intLiteral(expected))
                }
            }
            #expect(count == 1, "\(name)")
        }

        // Synthetic/imported bound validation is a separate existing gap
        // (#27176); assert the actual owner-scoped bound above in every mode,
        // and exercise the source's normal bound diagnostic here.
        if mode == "source" {
            let invalidPath = "/virtual/invalid-pointer-value-owner.kt"
            let invalid = makeCompilationContext(
                inputs: [invalidPath], includeStdlib: false,
                stdlibLibraryPath: nil
            )
            _ = invalid.sourceManager.addFile(path: invalidPath, contents: Data("""
                @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
                import kotlinx.cinterop.*
                fun invalid(slot: CPointerVarOf<Int>): Unit {}
                """.utf8))
            try addPointerFixture(to: invalid, sourceOwned: true)
            try runSema(invalid)
            #expect(invalid.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-BOUND" })
        }

    }

    #endif

    #if os(macOS)
    @Test(arguments: [false, true])
    func nativeSourceAndImportedAccessorCalls(imported: Bool) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("LinkedCounter.kklib")
        let executable = directory.appendingPathComponent("linked-counter")
        let path = "/virtual/linked-counter-native.kt"
        let program = Self.usage + """

        fun main() {
            val counter = LinkedCounter(7)
            printRaw(if (read(counter) == 7) "ok" else "bad")
            write(counter)
            printRaw(if (read(counter) == 11) "ok" else "bad")
            update(counter)
            printRaw(if (read(counter) == 13) "ok" else "bad")
        }
        """
        func addNativeFixture(to ctx: CompilationContext) throws {
            try addFixture(to: ctx)
            _ = ctx.sourceManager.addFile(
                path: "/virtual/linked-counter-print.kt",
                contents: Data("""
                @kotlin.internal.KsSymbolName("__kk_println_raw")
                public external fun printRaw(value: String): Unit
                """.utf8),
                origin: .bundledStdlib
            )
        }
        if imported {
            let producer = makeCompilationContext(inputs: [], moduleName: "LinkedCounter", emit: .library, outputPath: library.path, includeStdlib: false, stdlibOnly: true)
            try addNativeFixture(to: producer)
            try runToLowering(producer)
            try #require(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
            try CodegenPhase().run(producer)
        }
        let ctx = makeCompilationContext(inputs: [path], emit: .executable, outputPath: executable.path, includeStdlib: false, stdlibLibraryPath: imported ? library.path : nil)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(program.utf8))
        if !imported { try addNativeFixture(to: ctx) }
        try runToLowering(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let property = try #require(ctx.symbol("probe.LinkedCounter.value"))
        let getter = try #require(sema.symbols.extensionPropertyGetterAccessor(for: property))
        let setter = try #require(sema.symbols.extensionPropertySetterAccessor(for: property))
        #expect(sema.symbols.externalLinkName(for: getter) == "__kk_atomic_int_load")
        #expect(sema.symbols.externalLinkName(for: setter) == "__kk_atomic_int_store")
        let module = try #require(ctx.kir)
        for (name, expectedLinks) in [
            ("read", ["__kk_atomic_int_load"]),
            ("write", ["__kk_atomic_int_store"]),
            ("update", ["__kk_atomic_int_load", "__kk_atomic_int_store"]),
        ] {
            let function = try #require(findAllKIRFunctions(in: module).first { ctx.interner.resolve($0.name) == name })
            let calls = function.body.compactMap { instruction -> String? in
                guard case let .call(symbol, callee, args, _, canThrow, _, _, _) = instruction else { return nil }
                let link = symbol.flatMap { sema.symbols.externalLinkName(for: $0) } ?? ctx.interner.resolve(callee)
                if link == "__kk_atomic_int_load" || link == "__kk_atomic_int_store" {
                    #expect(!canThrow)
                    #expect(args.count == (link == "__kk_atomic_int_load" ? 1 : 2))
                    return link
                }
                return nil
            }
            #expect(calls == expectedLinks)
        }
        try CodegenPhase().run(ctx)
        do {
            try LinkPhase().run(ctx)
            let result = try CommandRunner.run(executable: executable.path, arguments: [])
            #expect(result.exitCode == 0)
            #expect(result.stderr.isEmpty)
            #expect(result.stdout == String(repeating: "ok\n", count: 3))
        } catch CommandRunnerError.nonZeroExit(let result) {
            Issue.record("Native command exit \(result.exitCode), stdout: \(result.stdout), stderr: \(result.stderr)")
        }
    }
    #endif
}
