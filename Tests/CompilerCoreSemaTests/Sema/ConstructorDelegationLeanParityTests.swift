@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ConstructorDelegationLeanParityTests {
    @Test
    func leanPlanMatchesLegacyDiagnosticTargetsAndOrder() throws {
        let choices: [ConstructorDelegationKind?] = [nil, .this, .super_]
        var sequences: [[ConstructorDelegationKind?]] = [[]]
        var previousLength = sequences
        for _ in 1 ... 4 {
            previousLength = previousLength.flatMap { prefix in choices.map { prefix + [$0] } }
            sequences.append(contentsOf: previousLength)
        }
        for hasPrimarySyntax in [false, true] {
            for hasSuperclass in [false, true] {
                for kinds in sequences {
                    let plan = try #require(LeanParser.constructorDelegationDiagnostics(
                        hasPrimarySyntax: hasPrimarySyntax, hasSuperclass: hasSuperclass, kinds: kinds
                    ))
                    let reported = plan.indices.filter { plan[$0] != .none }
                    var missingSuperclass: [Int] = []
                    if !hasSuperclass {
                        missingSuperclass = kinds.indices.filter { kinds[$0] == .super_ }
                    }
                    let cycles = !hasPrimarySyntax && !kinds.isEmpty && kinds.allSatisfy { $0 == .this }
                        ? Array(kinds.indices) : []
                    #expect(plan.count == kinds.count)
                    #expect(reported == missingSuperclass + cycles)
                    #expect(plan.indices.filter { plan[$0] == .missingSuperclass } == missingSuperclass)
                    #expect(plan.indices.filter { plan[$0] == .delegationCycle } == cycles)
                }
            }
        }
    }

    @Test
    func semaPreservesConstructorSymbolsTypesAndDiagnosticRanges() throws {
        let ctx = try semaContext(from: """
            package delegationparity

            open class Parent(val n: Int)
            annotation class Marker(val n: Int)
            class Cycle {
                constructor(n: Int) : this(n.toString())
                constructor(s: String) : this(s.length)
            }
            class Mixed : Parent {
                constructor(n: Int) : super(n)
                constructor(s: String) : this(s.length)
                constructor(b: Boolean) : super(if (b) 1 else 0)
            }
            class InvalidSuper : Marker {
                constructor(n: Int) : super(n)
                constructor(s: String) : this(s.length)
                constructor(b: Boolean) : super(if (b) 1 else 0)
            }
            class Explicit(val n: Int) {
                constructor(s: String) : this(s.length)
            }
            class Omitted {
                constructor(n: Int)
                constructor(s: String) : this(s.length)
            }
            """, expecting: [
                .error("KSWIFTK-SEMA-0412", count: 2),
                .error("KSWIFTK-SEMA-0021", count: 2),
                .error("KSWIFTK-SEMA-FINAL", containing: "Marker"),
            ], includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let classes: [ClassDecl] = ast.sortedFiles.flatMap(\.topLevelDecls).compactMap {
            guard case let .classDecl(decl) = ast.arena.decl($0) else { return nil }
            return decl
        }
        let cycle = try #require(classes.first { $0.name == ctx.interner.intern("Cycle") })
        let mixed = try #require(classes.first { $0.name == ctx.interner.intern("Mixed") })
        let invalidSuper = try #require(classes.first { $0.name == ctx.interner.intern("InvalidSuper") })
        let packageName = ctx.interner.intern("delegationparity")
        let mixedSymbol = try #require(sema.symbols.lookup(fqName: [packageName, mixed.name]))
        let parentSymbol = try #require(sema.symbols.lookup(fqName: [packageName, ctx.interner.intern("Parent")]))

        let constructors = mixed.secondaryConstructors
        let parameterTypes = [sema.types.intType, sema.types.stringType, sema.types.booleanType]
        let targetOwners = [parentSymbol, mixedSymbol, parentSymbol]
        try #require(constructors.count == parameterTypes.count)
        for (index, constructor) in constructors.enumerated() {
            let symbol = try #require(sema.symbols.symbols(atDeclSite: constructor.range).first {
                sema.symbols.symbol($0)?.kind == .constructor
            })
            #expect(sema.symbols.parentSymbol(for: symbol) == mixedSymbol)
            #expect(sema.symbols.functionSignature(for: symbol)?.parameterTypes == [parameterTypes[index]])
            let binding = try #require(sema.bindings.constructorDelegationCallBinding(for: symbol))
            #expect(sema.symbols.parentSymbol(for: binding.chosenCallee) == targetOwners[index])
            let argument = try #require(constructor.delegationCall?.args.first)
            #expect(sema.bindings.exprType(for: argument.expr) == sema.types.intType)
        }

        let cycleRanges = cycle.secondaryConstructors.map { $0.delegationCall?.range }
        let superclassRanges = invalidSuper.secondaryConstructors.compactMap { constructor -> SourceRange? in
            guard constructor.delegationCall?.kind == .super_ else { return nil }
            return constructor.delegationCall?.range
        }
        let delegationDiagnostics = ctx.errorDiagnostics.filter {
            $0.code == "KSWIFTK-SEMA-0412" || $0.code == "KSWIFTK-SEMA-0021"
        }
        #expect(delegationDiagnostics.map(\.code) == [
            "KSWIFTK-SEMA-0412", "KSWIFTK-SEMA-0412", "KSWIFTK-SEMA-0021", "KSWIFTK-SEMA-0021",
        ])
        #expect(delegationDiagnostics.map(\.primaryRange) == cycleRanges + superclassRanges.map(Optional.some))
    }
}
