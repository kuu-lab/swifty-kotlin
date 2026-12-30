@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct StarContravariantExtensionConstraintsTests {
    private static let declarations = """
        interface Read<out E>
        class Sink<T>
        class Bound<T: Any>
        class Contra<in E>
        fun <T> Sink<in T>.write(source: Read<T>) {}
        fun <T: Any> Bound<in T>.write(source: Read<T>) {}
        fun <T> Contra<T>.write(source: Read<T>) {}
        """

    @Test
    func starReceiversBindOrdinaryExtensionsWithBottomArguments() throws {
        let context = try kirContext(from: Self.declarations + "\n" + """
            fun star(s: Sink<*>, b: Read<Nothing>) { s.write(b); s.write<Nothing>(b) }
            fun bound(s: Bound<*>, b: Read<Nothing>) { s.write(b) }
            fun contra(s: Contra<*>, b: Read<Nothing>) { s.write(b) }
            fun Sink<*>.implicit(b: Read<Nothing>) { write(b) }
            fun out(s: Sink<out Int>, b: Read<Nothing>) { s.write(b) }
            fun ordinary(s: Sink<Int>, b: Read<Int>) { s.write(b) }
            fun acceptsIn(s: Sink<in Int>, b: Read<Int>) { s.write(b) }
            """, includeStdlib: false, allowDefaultStdlibLibrary: false)
        let sema = try #require(context.sema)
        let receiverWrites = sema.bindings.callBindings.values.compactMap { binding -> [TypeID]? in
            guard let callee = sema.symbols.symbol(binding.chosenCallee),
                  callee.fqName.map(context.interner.resolve) == ["write"],
                  sema.symbols.functionSignature(for: binding.chosenCallee)?.receiverType != nil
            else { return nil }
            return binding.substitutedTypeArguments
        }
        #expect(receiverWrites.count == 8)
        #expect(receiverWrites.filter { $0 == [sema.types.nothingType] }.count == 6)
        #expect(receiverWrites.filter { $0 == [sema.types.intType] }.count == 2)
        try LoweringPhase().run(context)
        #expect(!context.diagnostics.hasError)
    }

    @Test
    func starReceiversRejectNonBottomAndNullableBottomArguments() throws {
        let source = Self.declarations + "\n" + """
            fun star(s: Sink<*>, b: Read<Int>) { s.write(b); s.write<Int>(b) }
            fun bound(s: Bound<*>, b: Read<Int>) { s.write(b) }
            fun contra(s: Contra<*>, b: Read<Int>) { s.write(b) }
            fun nullable(s: Sink<*>, b: Read<Nothing?>) { s.write(b) }
            fun Sink<*>.implicit(b: Read<Int>) { write(b) }
            """
        let context = try semaContext(from: source, expecting: [.error(count: 6)], includeStdlib: false)
        #expect(context.errorDiagnostics.allSatisfy {
            ["KSWIFTK-TYPE-0001", "KSWIFTK-SEMA-0002", "KSWIFTK-SEMA-0023", "KSWIFTK-SEMA-0024"].contains($0.code)
        })
    }
}
