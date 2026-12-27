#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct FunctionValueSAMWrapperLeanTests {

    @Test
    func syntheticImplementationRegistersSameInterfaceInBothTypeStores() throws {
        let fixture = makeKIRDirectLoweringFixture()
        let interface = defineSemanticSymbol(
            in: fixture, kind: .interface, fqName: ["fixture", "GenericInterface"]
        )
        let prefix = fixture.interner.intern("fixture")
        let name = fixture.interner.intern("SyntheticImplementation")
        let fqName = [prefix, name]
        let arguments: [TypeArg] = [
            .invariant(fixture.types.intType), .out(fixture.types.stringType),
            .in(fixture.types.anyType), .star,
        ]
        let symbol = fixture.driver.lambdaLowerer.defineSyntheticImplementation(
            named: name, fqName: fqName, interface: interface,
            args: arguments, sema: fixture.sema
        )

        let info = try #require(fixture.symbols.symbol(symbol))
        #expect(info.kind == .class)
        #expect(info.name == name)
        #expect(info.fqName == fqName)
        #expect(info.visibility == .private)
        #expect(info.flags.contains(.synthetic))
        #expect(info.declSite == nil)
        #expect(fixture.symbols.directSupertypes(for: symbol) == [interface])
        #expect(fixture.types.directNominalSupertypes(for: symbol) == [interface])
        #expect(fixture.symbols.supertypeTypeArgs(for: symbol, supertype: interface) == arguments)
        #expect(fixture.types.nominalSupertypeTypeArgs(for: symbol, supertype: interface) == arguments)
    }

    @Test
    func missingSuspendInvokeLeavesNoWrapperInstructions() throws {
        let context = try kirContext(from: """
        fun interface Action {
            suspend fun run(a: Int, b: Int, c: Int, d: Int, e: Int, f: Int, g: Int)
        }

        fun take(action: Action?) {}
        fun forward(action: (suspend (Int, Int, Int, Int, Int, Int, Int) -> Unit)?) {
            take(action)
        }
        """, includeStdlib: false)

        let sema = try #require(context.sema)
        #expect(sema.bindings.samConversionExprs.count == 1)
        let kir = try #require(context.kir)
        let functions = kir.arena.declarations.compactMap { declaration -> KIRFunction? in
            guard case let .function(function) = declaration else { return nil }
            return function
        }
        let forward = try #require(functions.first { context.interner.resolve($0.name) == "forward" })
        #expect(forward.body.contains {
            if case let .call(_, callee, _, _, _, _, _, _) = $0 {
                return context.interner.resolve(callee) == "take"
            }
            return false
        })
        #expect(!forward.body.contains {
            if case .jumpIfNotNull = $0 { return true }
            return false
        })
        #expect(!functions.contains { context.interner.resolve($0.name).hasPrefix("kk_sam_value_thunk_") })
    }
}
#endif
