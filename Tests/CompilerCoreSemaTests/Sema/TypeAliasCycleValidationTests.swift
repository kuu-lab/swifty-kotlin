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
    func bridgeFindsLongCyclesAndTheirDependentsWithoutFlaggingSharedBranches() {
        let cyclicCount = 64
        var graph = (0 ..< cyclicCount).map { [($0 + 1) % cyclicCount] }
        graph += [[0, 66], [66, 67], [68], [68], []]
        #expect(LeanParser.typeAliasCycles(in: graph) == Array(0 ... cyclicCount))
        #expect(LeanParser.typeAliasCycles(in: [[1, 2], [3], [3], []]) == [])
        #expect(LeanParser.typeAliasCycles(in: [[1]]) == nil)
    }

    @Test
    func bridgeDiscardsALongAcyclicChain() {
        let last = 8_191
        let graph = (0 ..< last).map { [$0 + 1] } + [[]]
        #expect(LeanParser.typeAliasCycles(in: graph) == [])
    }
    @Test("Generated scan resolves variable-length output through the typed dispatch")
    func directGeneratedScan() {
        // nodes 0 and 1 reference each other -> both cyclic
        let cyclic = LeanParser.runScan(TypeAliasCyclesInput(words: [2, 1, 1, 1, 0]))
        #expect(cyclic != nil)
        #expect(cyclic?.valid == 1)
        #expect(cyclic?.cyclic.isEmpty == false)
        // acyclic single node -> empty
        let acyclic = LeanParser.runScan(TypeAliasCyclesInput(words: [1, 0]))
        #expect(acyclic?.cyclic.isEmpty == true)
    }

}
