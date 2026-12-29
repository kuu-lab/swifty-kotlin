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
