@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CInteropArenaClearOwnershipTests {
    private static let usage = """
        @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
        import kotlinx.cinterop.Arena
        import kotlinx.cinterop.MemScope
        import kotlinx.cinterop.AutofreeScope
        fun clearArena(a: Arena) { a.clear() }
        fun clearMemScope(a: MemScope) { a.clear() }
        fun clearBase(a: AutofreeScope) { a.clear() }
        fun clearNullable(a: Arena?) { a?.clear() }
        fun Arena.clearImplicit() { clear() }
        fun reference(): (Arena) -> Unit = Arena::clear
        open class Parent { open fun clear() {} }
        class Child : Parent() { override fun clear() {} }
        fun ordinaryVirtual(p: Parent) { p.clear() }
        """

    private func addFixture(to ctx: CompilationContext) throws {
        let sources = try BundledStdlib.collectBundledStdlibSources()
        for suffix in ["/internal/Annotations.kt", "/cinterop/ArenaScopes.kt"] {
            let source = try #require(sources.first { $0.path.hasSuffix(suffix) })
            _ = ctx.sourceManager.addFile(path: source.path, contents: source.contents, origin: .bundledStdlib)
        }
    }

    @Test(arguments: [false, true])
    func bareAndSourceClearCallUsesRuntimeABI(bundled: Bool) throws {
        let path = "/virtual/arena-clear.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(Self.usage.utf8))
        if bundled { try addFixture(to: ctx) }
        try runToLowering(ctx)
        try verify(ctx)
    }

    @Test
    func importedArenaClearUsesRuntimeHandleABI() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("ArenaHandles.kklib")
        let producer = makeCompilationContext(inputs: [], moduleName: "ArenaHandles", emit: .library, outputPath: library.path, includeStdlib: false, stdlibOnly: true)
        try addFixture(to: producer)
        try runToLowering(producer)
        try #require(!producer.diagnostics.hasError)
        try CodegenPhase().run(producer)
        let path = "/virtual/arena-clear-imported.kt"
        let consumer = makeCompilationContext(inputs: [path], includeStdlib: false, stdlibLibraryPath: library.path)
        _ = consumer.sourceManager.addFile(path: path, contents: Data(Self.usage.utf8))
        try runToLowering(consumer)
        try verify(consumer)
    }

    #if os(macOS)
    @Test(arguments: [false, true])
    func nativeClearAndFreshScope(imported: Bool) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("ArenaHandles.kklib")
        let executable = directory.appendingPathComponent("arena-clear")
        let path = "/virtual/arena-native.kt"
        let program = """
        @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
        import kotlinx.cinterop.*
        fun main() {
            val arena = Arena()
            val first = arena.alloc<IntVar>()
            first.value = 11
            printRaw(if (first.value == 11) "ok" else "bad")
            arena.clear()
            arena.clear()
            val fresh = Arena()
            val second = fresh.alloc<IntVar>()
            second.value = 22
            printRaw(if (second.value == 22) "ok" else "bad")
            val nullable: Arena? = fresh
            nullable?.clear()
            nullable?.clear()
            val absent: Arena? = null
            absent?.clear()
            val another = Arena()
            val third = another.alloc<IntVar>()
            third.value = 33
            printRaw(if (third.value == 33) "ok" else "bad")
            val close: (Arena) -> Unit = Arena::clear
            close(another)
            val scope = MemScope()
            val local = scope.alloc<IntVar>()
            local.value = 44
            printRaw(if (local.value == 44) "ok" else "bad")
            scope.clear()
            scope.clear()
            val freshScope = MemScope()
            val reused = freshScope.alloc<IntVar>()
            reused.value = 55
            printRaw(if (reused.value == 55) "ok" else "bad")
            freshScope.clear()
            memScoped {
                val value = alloc<IntVar>()
                value.value = 66
                printRaw(if (value.value == 66) "ok" else "bad")
            }
        }
        """
        func addNativeFixture(to ctx: CompilationContext) throws {
            try addFixture(to: ctx)
            _ = ctx.sourceManager.addFile(
                path: "/virtual/arena-print.kt",
                contents: Data("""
                @kotlin.internal.KsSymbolName("__kk_println_raw")
                public external fun printRaw(value: String): Unit
                """.utf8),
                origin: .bundledStdlib
            )
        }
        if imported {
            let producer = makeCompilationContext(inputs: [], moduleName: "ArenaHandles", emit: .library, outputPath: library.path, includeStdlib: false, stdlibOnly: true)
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
    #endif

    private func verify(_ ctx: CompilationContext) throws {
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        let interner = ctx.interner
        for name in ["Arena", "MemScope"] {
            let owner = try #require(ctx.symbol("kotlinx.cinterop.\(name)"))
            #expect(sema.symbols.symbol(owner)?.flags.contains(.opaqueRuntimeHandle) == true)
        }
        for name in ["clearArena", "clearMemScope", "clearBase", "clearNullable", "clearImplicit"] {
            let user = try #require(findAllKIRFunctions(in: module).first { interner.resolve($0.name) == name })
            #expect(user.body.contains { instruction in
                guard case let .call(_, callee, arguments, _, canThrow, _, _, _) = instruction else { return false }
                return interner.resolve(callee) == "kk_arena_clear" && arguments.count == 1 && canThrow
            })
        }
        // The callable reference must not create a virtual thunk for
        // the final opaque handle either.
        let clearSymbol = try #require(sema.symbols.lookupAll(fqName: ["kotlinx", "cinterop", "AutofreeScope", "clear"].map(interner.intern)).first {
            sema.symbols.externalLinkName(for: $0) == "kk_arena_clear"
        })
        #expect(findAllKIRFunctions(in: module).allSatisfy { function in
            !function.body.contains { instruction in
                if case let .virtualCall(symbol, _, _, _, _, _, _, _) = instruction {
                    return symbol == clearSymbol
                }
                return false
            }
        })
        let arenaOwner = try #require(ctx.symbol("kotlinx.cinterop.Arena"))
        let receiverType = sema.types.make(.classType(ClassType(classSymbol: arenaOwner, args: [], nullability: .nonNull)))
        #expect(resolveVirtualDispatchKind(callee: clearSymbol, receiverTypeID: receiverType, sema: sema, interner: interner) == nil)
        // A linked declaration is not necessarily a RuntimeABI member.
        // Unknown external linkage must not opt out of nominal dispatch.
        sema.symbols.setExternalLinkName("externalNonRuntimeProbe", for: clearSymbol)
        defer { sema.symbols.setExternalLinkName("kk_arena_clear", for: clearSymbol) }
        #expect(resolveVirtualDispatchKind(callee: clearSymbol, receiverTypeID: receiverType, sema: sema, interner: interner) != nil)
        let ordinary = try #require(findAllKIRFunctions(in: module).first { interner.resolve($0.name) == "ordinaryVirtual" })
        #expect(ordinary.body.contains { if case .virtualCall = $0 { return true }; return false })
    }
}
