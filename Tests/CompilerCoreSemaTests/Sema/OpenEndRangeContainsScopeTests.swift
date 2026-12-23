@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct OpenEndRangeContainsScopeTests {
    private static let range = """
    package kotlin.ranges
    public interface OpenEndRange<T> {
        public operator fun contains(value: T): Boolean
    }
    """
    private static let extensionSource = """
    package overloads
    public fun OpenEndRange<Int>.contains(wide: Long): Boolean = wide == 2L
    """

    @Test
    func doesNotSelectCrossWidthExtensionWithoutImport() throws {
        try withTemporaryFiles(contents: [Self.range, Self.extensionSource, """
        package client
        fun check(range: OpenEndRange<Int>, value: Long): Boolean = range.contains(value)
        """]) { inputs in
            let ctx = makeCompilationContext(inputs: inputs, includeStdlib: false)
            do {
                try runSema(ctx)
            } catch where ctx.diagnostics.hasError {
                // Rejection is the intended outcome; query the recorded diagnostics below.
            }
            #expect(ctx.errorDiagnostics.contains {
                $0.code == "KSWIFTK-SEMA-0002" || $0.code == "KSWIFTK-SEMA-0024"
                    || ($0.code == "KSWIFTK-TYPE-0001" && $0.message.contains("Long <: Int"))
            }, "\(ctx.diagnostics.diagnostics)")
            if let sema = ctx.sema {
                let hidden = try #require(sema.symbols.lookup(fqName: ["overloads", "contains"].map(ctx.interner.intern)))
                #expect(!sema.bindings.callBindings.values.contains { $0.chosenCallee == hidden })
            }
        }
    }

    @Test
    func bindsExplicitlyImportedCrossWidthExtensionAndDeclaredSameWidthMember() throws {
        let ctx = try semaContext(from: [Self.range, Self.extensionSource, """
        package client
        import overloads.contains

        fun imported(range: OpenEndRange<Int>, value: Long): Boolean = range.contains(wide = value)
        fun declared(range: OpenEndRange<Int>, value: Int): Boolean = range.contains(value)
        """])
        let sema = try #require(ctx.sema)
        let extensionSymbol = try #require(sema.symbols.lookup(fqName: ["overloads", "contains"].map(ctx.interner.intern)))
        #expect(sema.bindings.callBindings.values.contains {
            $0.chosenCallee == extensionSymbol && $0.parameterMapping == [0: 0]
        })
        #expect(!ctx.diagnostics.hasError)
    }
}
