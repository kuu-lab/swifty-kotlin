@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct BoundedExtensionLambdaResolutionTests {
    @Test
    func selectsNarrowerImportedExtensionWithInputOnlyLambda() throws {
        let context = try semaContext(from: ["""
        package extensionapi

        interface Parent
        interface Child : Parent
        class Concrete : Child

        @JvmName("renderParent")
        fun <T : Parent?, R> T.render(block: (T) -> R): String = "parent"

        @JvmName("renderChild")
        fun <T : Child?, R> T.render(block: (T) -> R): String = "child"
        """, """
        package client

        import extensionapi.Concrete
        import extensionapi.Parent
        import extensionapi.render

        fun direct(value: Concrete): String = value.render { it }
        fun nullable(value: Concrete?): String = value.render { it }
        fun explicit(value: Concrete): String = value.render<Concrete, Concrete> { it }
        fun broad(value: Parent): String = value.render { it }
        """], includeStdlib: false)
        let sema = try #require(context.sema)
        let interner = context.interner
        let rendered = sema.bindings.callBindings.values.compactMap { binding -> SymbolID? in
            guard sema.symbols.symbol(binding.chosenCallee)?.name == interner.intern("render") else { return nil }
            return binding.chosenCallee
        }
        #expect(rendered.count == 4)
        var counts: [String: Int] = [:]
        for selected in rendered {
            let signature = try #require(sema.symbols.functionSignature(for: selected))
            let parameter = try #require(signature.typeParameterSymbols.first)
            let bound = try #require(sema.symbols.typeParameterUpperBounds(for: parameter).first)
            guard case let .classType(receiver) = sema.types.kind(of: bound) else {
                Issue.record("Expected a nominal upper bound")
                continue
            }
            let symbol = try #require(sema.symbols.symbol(receiver.classSymbol))
            counts[interner.resolve(symbol.name), default: 0] += 1
        }
        #expect(counts == ["Child": 3, "Parent": 1])
    }

    @Test
    func unrelatedReceiverBoundsRemainAmbiguous() throws {
        _ = try semaContext(from: """
        interface West
        interface East
        class Both : West, East

        @JvmName("renderWest")
        fun <T : West?, R> T.render(block: (T) -> R): String = "west"

        @JvmName("renderEast")
        fun <T : East?, R> T.render(block: (T) -> R): String = "east"

        fun ambiguous(value: Both): String = value.render { it }
        """, expecting: [.error("KSWIFTK-SEMA-0003")], includeStdlib: false)
    }
}
