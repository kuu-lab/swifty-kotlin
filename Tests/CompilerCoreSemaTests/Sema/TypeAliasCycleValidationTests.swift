@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct TypeAliasCycleValidationTests {
    @Test
    func diagnosticsPointToRecursiveAliasDeclarations() throws {
        let code = "KSWIFTK-SEMA-ALIAS-CYCLE"
        let ctx = try semaContext(from: """
        class Box<T>
        typealias SelfAlias = SelfAlias
        typealias First = Second
        typealias Second = First
        typealias OutAlias = Box<out OutAlias>
        typealias InAlias = Box<in InAlias>
        typealias InvariantAlias = Box<InvariantAlias>
        typealias StarAlias = Box<*>
        """, expecting: [.error(code, containing: "Cyclic typealias definition detected.", count: 6)],
            includeStdlib: false)
        let diagnostics = ctx.diagnosticsWithCode(code, severity: .error)
        #expect(diagnostics.compactMap {
            $0.primaryRange.map { ctx.sourceManager.lineColumn(of: $0.start).line }
        } == [2, 3, 4, 5, 6, 7])
    }

    @Test
    func detectsCyclesInReflectionAndEnclosingTypeArguments() throws {
        let code = "KSWIFTK-SEMA-ALIAS-CYCLE"
        let ctx = try semaContext(from: """
        import kotlin.reflect.KClass
        class Outer<T> { inner class Inner }
        typealias Reflected = KClass<Reflected>
        typealias Enclosing = Outer<Enclosing>.Inner
        """, expecting: [.error(code, count: 2)], includeStdlib: false)
        #expect(ctx.diagnosticsWithCode(code).compactMap {
            $0.primaryRange.map { ctx.sourceManager.lineColumn(of: $0.start).line }
        } == [3, 4])
    }

    @Test
    func detectsCyclesInFunctionReceivers() throws {
        let code = "KSWIFTK-SEMA-ALIAS-CYCLE"
        let ctx = try semaContext(from: """
        typealias RecursiveReceiver = RecursiveReceiver.() -> Unit
        typealias RegularReceiver = String.() -> Unit
        """, expecting: [.error(code, count: 1)], includeStdlib: false)
        #expect(ctx.diagnosticsWithCode(code).compactMap {
            $0.primaryRange.map { ctx.sourceManager.lineColumn(of: $0.start).line }
        } == [1])
    }

    @Test
    func sharedAcyclicAliasesKeepTheirSymbolsAndExpandedTypes() throws {
        let ctx = try semaContext(from: """
        class Leaf
        class PairBox<A, B>
        typealias Shared = PairBox<Left, Right>
        typealias Left = Root
        typealias Right = Root
        typealias Root = Leaf
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let leaf = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern("Leaf")]))
        let pairBox = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern("PairBox")]))
        func aliasType(_ name: String) throws -> TypeID {
            let id = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern(name)]))
            #expect(sema.symbols.symbol(id)?.kind == .typeAlias)
            return try #require(sema.symbols.typeAliasUnderlyingType(for: id))
        }
        let leafType = sema.types.make(.classType(ClassType(classSymbol: leaf, args: [], nullability: .nonNull)))
        for name in ["Left", "Right", "Root"] {
            #expect(try aliasType(name) == leafType)
        }
        let pairType = sema.types.make(.classType(ClassType(
            classSymbol: pairBox,
            args: [.invariant(leafType), .invariant(leafType)],
            nullability: .nonNull
        )))
        #expect(try aliasType("Shared") == pairType)
    }

    @Test
    func detectsCyclesThroughSharedIntersectionsAndKeepsStarEnclosingArgumentsAcyclic() {
        let types = TypeSystem()
        let first = SymbolID(rawValue: 3)
        let second = SymbolID(rawValue: 17)
        let dependent = SymbolID(rawValue: 42)
        let acyclic = SymbolID(rawValue: 70)
        let nominal = SymbolID(rawValue: 99)
        func reference(_ symbol: SymbolID) -> TypeID {
            types.make(.classType(ClassType(classSymbol: symbol, nullability: .nonNull)))
        }
        let toFirst = reference(first)
        let toSecond = reference(second)
        let sharedIntersection = types.make(.intersection([types.anyType, toSecond]))
        let enclosing = types.make(.classType(ClassType(
            classSymbol: nominal, args: [.star], enclosingTypeArgs: [.invariant(sharedIntersection)],
            nullability: .nonNull
        )))
        let onlyStars = types.make(.classType(ClassType(
            classSymbol: nominal, args: [.star], enclosingTypeArgs: [.star], nullability: .nonNull
        )))
        let aliases = [(first, enclosing), (second, toFirst), (dependent, sharedIntersection), (acyclic, onlyStars)]
        #expect(LeanParser.typeAliasCycles(aliases: aliases, types: types) == [0, 1, 2])
    }

    @Test
    func bridgeHandlesLongChainsAndManyRootsThatShareOneType() {
        let types = TypeSystem()
        let ids = (0 ..< 8_192).map { SymbolID(rawValue: Int32($0)) }
        let references = ids.map { types.make(.classType(ClassType(classSymbol: $0, nullability: .nonNull))) }
        var aliases = Array(zip(ids.dropLast(), references.dropFirst()))
        aliases.append((ids[ids.count - 1], types.anyType))
        let shared = types.make(.intersection([types.anyType, references[0]]))
        let dependents = (8_192 ..< 8_256).map { (SymbolID(rawValue: Int32($0)), shared) }
        aliases.append(contentsOf: dependents)
        #expect(LeanParser.typeAliasCycles(aliases: aliases, types: types) == [])

        aliases[ids.count - 1].1 = references[0]
        #expect(LeanParser.typeAliasCycles(aliases: aliases, types: types) == Array(aliases.indices))
    }

    @Test
    func generatedScanRejectsInvalidTypeTables() {
        let invalidTables: [[UInt64]] = [
            [],
            [1, 1, 17, 0, 17, 0],
            [1, 1, 17, 1, 17, 1],
            [1, 1, 17, 1, 17, 1, 2],
            [2, 1, 17, 1, 17, 1, 0, 0],
            [1, 1, 17, 1, 0, 0, 0],
        ]
        for words in invalidTables {
            let result = LeanParser.runScan(TypeAliasCyclesInput(words: words))
            #expect(result?.valid == 0)
            #expect(result?.cyclic == [])
        }
    }
}
