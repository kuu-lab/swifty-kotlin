@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite struct ConstructorDelegationLookupContractTests {
    @Test func primaryAndSecondaryNamedDelegationsRetainOwnerAndMapping() throws {
        let ctx = try semaContext(from: """
        open class Base(val text: String, val number: Int)
        class Primary(val flag: Boolean) : Base(number = 1, text = "primary")
        class Secondary : Base {
            constructor(value: String) : super(number = 2, text = value)
            constructor() : this(value = "secondary")
        }
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let classes: [ClassDecl] = ast.sortedFiles.flatMap(\.topLevelDecls).compactMap {
            guard case let .classDecl(decl) = ast.arena.decl($0) else { return nil }
            return decl
        }
        let base = try #require(ctx.symbol("Base"))
        let secondaryOwner = try #require(ctx.symbol("Secondary"))
        let primaryDecl = try #require(classes.first { ctx.interner.resolve($0.name) == "Primary" })
        let primary = try #require(sema.symbols.symbols(atDeclSite: primaryDecl.range).first {
            sema.symbols.symbol($0)?.kind == .constructor
        })
        let primaryBinding = try #require(sema.bindings.constructorDelegationCallBinding(for: primary))
        #expect(sema.symbols.parentSymbol(for: primaryBinding.chosenCallee) == base)
        #expect(primaryBinding.parameterMapping == [0: 1, 1: 0])

        let secondaryDecl = try #require(classes.first { ctx.interner.resolve($0.name) == "Secondary" })
        #expect(secondaryDecl.secondaryConstructors.count == 2)
        for constructor in secondaryDecl.secondaryConstructors {
            let symbol = try #require(sema.symbols.symbols(atDeclSite: constructor.range).first {
                sema.symbols.symbol($0)?.kind == .constructor
            })
            let delegation = try #require(constructor.delegationCall)
            let binding = try #require(sema.bindings.constructorDelegationCallBinding(for: symbol))
            let isThis = delegation.kind == .this
            #expect(sema.symbols.parentSymbol(for: binding.chosenCallee) == (isThis ? secondaryOwner : base))
            #expect(binding.parameterMapping == (isThis ? [0: 0] : [0: 1, 1: 0]))
            #expect(binding.chosenCallee != symbol)
        }
    }
}
