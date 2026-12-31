@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct QualifiedEntryLookupContractTests {
    @Test
    func packageClassifierAndShadowedValuePathsKeepTheirBindings() throws {
        let ctx = try semaContext(from: [
            """
            package library
            class Holder {
                object Nested { fun run(): Int = 1 }
                class Constructed(val n: Int)
            }
            fun choose(x: Int): Int = x
            """,
            """
            package consumer
            fun ordinary(): Int = library.choose(1)
            fun nested(): Int = library.Holder.Nested.run()
            fun make(): library.Holder.Constructed = library.Holder.Constructed(2)
            """,
            """
            package shadow
            class Item { fun run(): Int = 2 }
            class Container { val Nested = Item() }
            object library { val Holder = Container() }
            fun ordinary(): Int = library.Holder.Nested.run()
            """,
        ], includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let expectedNested = try #require(ctx.symbol("library.Holder.Nested"))
        let expectedConstructorOwner = try #require(sema.symbols.lookupNominal(
            fqName: ["library", "Holder", "Constructed"].map(ctx.interner.intern)
        ))
        let expectedRuns = Set([
            try #require(ctx.symbol("library.Holder.Nested.run")),
            try #require(ctx.symbol("shadow.Item.run")),
        ])
        let expectedChoose = try #require(ctx.symbol("library.choose"))

        var actualRuns: Set<SymbolID> = []
        var qualifiedNested = 0
        var constructors = 0
        var packageCalls = 0
        for (index, expr) in ast.arena.exprs.enumerated() {
            guard case let .memberCall(_, name, _, _, _) = expr else { continue }
            let id = ExprID(rawValue: Int32(index))
            switch ctx.interner.resolve(name) {
            case "Nested":
                if sema.bindings.isFQNQualifiedValueExpr(id) {
                    #expect(sema.bindings.identifierSymbol(for: id) == expectedNested)
                    qualifiedNested += 1
                }
            case "run":
                actualRuns.insert(try #require(sema.bindings.callBinding(for: id)?.chosenCallee))
            case "Constructed":
                let chosen = try #require(sema.bindings.callBinding(for: id)?.chosenCallee)
                #expect(sema.symbols.symbol(chosen)?.kind == .constructor)
                #expect(sema.symbols.parentSymbol(for: chosen) == expectedConstructorOwner)
                constructors += 1
            case "choose":
                #expect(sema.bindings.callBinding(for: id)?.chosenCallee == expectedChoose)
                packageCalls += 1
            default:
                break
            }
        }
        #expect(actualRuns == expectedRuns)
        #expect(qualifiedNested == 1)
        #expect(constructors == 1)
        #expect(packageCalls == 1)
    }

    @Test(arguments: ["choose", "topLevelProp"])
    func valueInScopeHidesEveryMemberOfTheSameNamedPackage(member: String) throws {
        _ = try semaContext(from: [
            """
            package library
            fun choose(x: Int): Int = x
            val topLevelProp: Int = 1
            """,
            """
            package shadow
            object library
            fun use(): Int = library.\(member)\(member == "choose" ? "(1)" : "")
            """,
        ], expecting: [.error("KSWIFTK-SEMA-0024", containing: member)], includeStdlib: false)
    }

    @Test
    func extensionPropertyDoesNotHideTheSameNamedPackage() throws {
        let ctx = try semaContext(from: [
            """
            package library
            fun choose(x: Int): Int = x
            """,
            """
            package consumer
            val Int.library: Int get() = 0
            fun use(): Int = library.choose(1)
            """,
        ], includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }
}
