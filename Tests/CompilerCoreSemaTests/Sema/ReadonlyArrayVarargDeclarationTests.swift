@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ReadonlyArrayVarargDeclarationTests {
    @Test
    func referenceVarargsUseCovariantDeclarationsWithoutWideningUnrelatedContains() throws {
        let ctx = makeContextFromSource("""
        class Item(val name: String)
        fun contains(vararg values: String): Boolean = values.contains("present")
        fun map(vararg values: Item): List<String> = values.map { it.name }
        fun filter(vararg values: Item): List<Item> = values.filter { it.name == "present" }
        fun widening(values: Array<out CharSequence>): Boolean = values.contains("present")
        fun nullable(values: Array<out String?>): Boolean = values.contains(null)
        fun star(values: Array<*>): Boolean = values.contains("present")
        fun unrelated(values: Array<out String>): Boolean = values.contains(42)
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        try runSema(ctx)
        #expect(ctx.errorDiagnostics.map(\.code) == ["KSWIFTK-SEMA-0002"])

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        for (name, count) in [("contains", 4), ("map", 1), ("filter", 1)] {
            let calls = memberCallExprIDs(
                named: name, in: ast, path: ctx.inputPath(), ctx: ctx, interner: ctx.interner
            )
            let signatures = calls.compactMap { call in
                sema.bindings.callBinding(for: call).flatMap { sema.symbols.functionSignature(for: $0.chosenCallee) }
            }
            #expect(signatures.count == count, "\(name)")
            for signature in signatures {
                let receiver = try #require(signature.receiverType)
                guard case let .classType(classType) = sema.types.kind(of: receiver),
                      case .out = classType.args.first
                else {
                    Issue.record("Expected the source-backed Array<out T> receiver for \(name)")
                    continue
                }
                if name == "contains" {
                    let parameter = try #require(signature.typeParameterSymbols.first)
                    #expect(sema.symbols.annotations(for: parameter).contains {
                        $0.annotationFQName == KnownCompilerAnnotation.onlyInputTypes.qualifiedName
                    })
                }
            }
        }
    }
}
