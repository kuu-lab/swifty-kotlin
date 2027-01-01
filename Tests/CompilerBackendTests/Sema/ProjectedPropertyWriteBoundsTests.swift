@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct ProjectedPropertyWriteBoundsTests {
    private let declarations = """
    package provider
    interface Read<out T>
    class Receiver<T>(val element: T)
    class Holder<T : Number?>(val values: Receiver<T>)
    class NullableHolder<T : Number?>(val values: Receiver<T?>)
    fun <T> Receiver<in T>.write(value: Read<T>): Boolean = true
    class Cell<T>(val value: T) { fun transform(op: (T) -> T): T = op(value) }
    """

    @Test(arguments: [false, true])
    func projectedPropertyPreservesWriteBounds(imported: Bool) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("Provider.kklib")
        let provider = "/virtual/Provider.kt"
        let client = "/virtual/Client.kt"
        if imported {
            let producer = makeCompilationContext(
                inputs: [provider], moduleName: "Provider", emit: .library, outputPath: library.path,
                includeStdlib: false, allowDefaultStdlibLibrary: false
            )
            _ = producer.sourceManager.addFile(path: provider, contents: Data(declarations.utf8))
            try runToLowering(producer)
            try #require(producer.errorDiagnostics.isEmpty)
            try CodegenPhase().run(producer)
            try #require(producer.errorDiagnostics.isEmpty)
        }

        func check(_ source: String) throws -> CompilationContext {
            let ctx = makeCompilationContext(
                inputs: imported ? [client] : [provider, client],
                searchPaths: imported ? [library.path] : [],
                includeStdlib: false, allowDefaultStdlibLibrary: false
            )
            if !imported {
                _ = ctx.sourceManager.addFile(path: provider, contents: Data(declarations.utf8))
            }
            _ = ctx.sourceManager.addFile(path: client, contents: Data(source.utf8))
            try runSema(ctx)
            return ctx
        }

        let good = try check("""
        package client
        import provider.*
        fun lifted(h: NullableHolder<*>, v: Read<Nothing?>) = h.values.write(value = v)
        fun bottom(h: Holder<*>, v: Read<Nothing>) = h.values.write(v)
        fun input(h: Holder<in Int?>, v: Read<Nothing?>) = h.values.write(v)
        fun inputLocal(h: Holder<in Int?>, v: Read<Int?>) { val x = h.values; x.write(v) }
        fun invariant(h: Holder<Int?>, v: Read<Nothing?>) = h.values.write(v)
        fun read(h: Holder<*>): Number? = h.values.element
        """)
        try #require(good.errorDiagnostics.isEmpty, "\(good.errorDiagnostics)")
        let sema = try #require(good.sema)
        let write = try #require(good.symbol("provider.write"))
        #expect(sema.symbols.symbol(write)?.flags.contains(.importedLibrary) == imported)
        let calls = sema.bindings.callBindings.values.filter { $0.chosenCallee == write }
        #expect(calls.count == 5)
        #expect(calls.allSatisfy { $0.parameterMapping == [0: 0] })

        let bad = try check("""
        package client
        import provider.*
        fun direct(h: Holder<*>, v: Read<Nothing?>) = h.values.write(v)
        fun local(h: NullableHolder<*>, v: Read<Nothing?>) { val x = h.values; x.write(v) }
        fun rawLocal(h: Holder<*>, v: Read<Nothing?>) { val x = h.values; x.write(v) }
        fun projected(h: Holder<out Int?>, v: Read<Nothing?>) = h.values.write(v)
        fun input(h: Holder<in Int>, v: Read<Nothing?>) = h.values.write(v)
        fun nonBottom(h: NullableHolder<*>, v: Read<Int>) = h.values.write(v)
        """)
        let errors = bad.errorDiagnostics
        #expect(errors.allSatisfy { $0.code == "KSWIFTK-TYPE-0001" }, "\(errors)")
        #expect(errors.compactMap { diagnostic in
            diagnostic.primaryRange.map { bad.sourceManager.lineColumn(of: $0.start).line }
        }.sorted() == [3, 4, 5, 6, 7, 8])

        // The explicit T? on a property is distinct from a callback whose
        // unknown T merely has a nullable upper bound.
        let cross = try check("""
        package client
        import provider.*
        fun starMarked(h: NullableHolder<*>, v: Read<Nothing?>) = h.values.write(v)
        fun outMarked(h: NullableHolder<out Int>, v: Read<Nothing?>) = h.values.write(v)
        fun outMarkedNullable(h: NullableHolder<out Int?>, v: Read<Nothing?>) = h.values.write(v)
        fun outMarkedRead(h: NullableHolder<out Int>): Int? = h.values.element
        fun callbackStarIdentity(c: Cell<*>): Any? = c.transform { it }
        fun callbackNullableIdentity(c: Cell<out String?>): String? = c.transform { it }
        fun callbackNullableAssert(c: Cell<out String?>): String? = c.transform { it!! }
        """)
        try #require(cross.errorDiagnostics.isEmpty, "\(cross.errorDiagnostics)")
        let crossSema = try #require(cross.sema)
        let crossWrite = try #require(cross.symbol("provider.write"))
        let cell = try #require(crossSema.symbols.lookupNominal(fqName: ["provider", "Cell"].map(cross.interner.intern)))
        let crossWrites = crossSema.bindings.callBindings.values.filter { $0.chosenCallee == crossWrite }
        #expect(crossWrites.count == 3)
        #expect(crossWrites.allSatisfy { $0.parameterMapping == [0: 0] })
        let callbacks = crossSema.bindings.callBindings.values.filter {
            crossSema.symbols.parentSymbol(for: $0.chosenCallee) == cell
                && crossSema.symbols.symbol($0.chosenCallee)?.fqName == ["provider", "Cell", "transform"].map(cross.interner.intern)
        }
        #expect(callbacks.count == 3)
        #expect(callbacks.allSatisfy { $0.parameterMapping == [0: 0] })

        let crossedBad = try check("""
        package client
        import provider.*
        fun outUnmarkedNullable(h: Holder<out Int?>, v: Read<Nothing?>) = h.values.write(v)
        fun outMarkedLocal(h: NullableHolder<out Int>, v: Read<Nothing?>) { val x = h.values; x.write(v) }
        fun starMarkedLocal(h: NullableHolder<*>, v: Read<Nothing?>) { val x = h.values; x.write(v) }
        fun outMarkedInvalid(h: NullableHolder<out Int>, v: Read<Int?>) = h.values.write(v)
        fun callbackNullableNull(c: Cell<out String?>): String? = c.transform { null }
        fun callbackStarNull(c: Cell<*>): Any? = c.transform { null }
        fun callbackNullableLocal(c: Cell<out String?>): String? = c.transform { val local = it; local }
        """)
        let crossedErrors = crossedBad.errorDiagnostics
        let byLine = crossedErrors.compactMap { diagnostic -> (Int, String)? in
            guard let range = diagnostic.primaryRange else { return nil }
            return (crossedBad.sourceManager.lineColumn(of: range.start).line, diagnostic.code)
        }
        #expect(byLine.map(\.0).sorted() == [3, 4, 5, 6, 7, 8, 9], "\(crossedErrors)")
        #expect(byLine.filter { $0.0 <= 6 }.allSatisfy { $0.1 == "KSWIFTK-TYPE-0001" }, "\(crossedErrors)")
        #expect(byLine.filter { $0.0 >= 7 }.allSatisfy { $0.1 == "KSWIFTK-SEMA-VAR-OUT" }, "\(crossedErrors)")
    }
}
