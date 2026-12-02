@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct InferenceTypeInputTests {
    private func analyze(prefix: String = "", suffix: String = "") throws -> CompilationContext {
        let path = "/virtual/inference-input/input.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        let source = """
        \(prefix)
        interface Node<T : Node<T>>
        class Leaf : Node<Leaf>
        fun <T : Node<T>> echo(x: T): T = x
        \(suffix)
        """
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        return ctx
    }

    @Test
    func recursiveBoundsAndPhysicalSlotsRoundTripAcrossWorkers() throws {
        let ctx = try analyze()
        let sema = try #require(ctx.sema)
        let node = try #require(sema.symbols.lookupNominal(fqName: [ctx.interner.intern("Node")]))
        let leaf = try #require(sema.symbols.lookupNominal(fqName: [ctx.interner.intern("Leaf")]))
        let parameter = try #require(sema.types.nominalTypeParameterSymbols(for: node).first)
        let bound = try #require(sema.types.declaredUpperBounds(for: parameter).first)
        let nullableLeaf = sema.types.make(.classType(ClassType(classSymbol: leaf, nullability: .nullable)))
        let function = FunctionType(
            contextReceivers: [bound], receiver: nullableLeaf, params: [bound, nullableLeaf],
            returnType: bound, isSuspend: true, isCallableReference: true, nullability: .platformType,
            throws: [nullableLeaf]
        )
        let roots = [sema.types.make(.functionType(function)), bound, nullableLeaf, bound]
        let graph = try InferenceTypeInput.extract(roots: roots, types: sema.types, symbols: sema.symbols, interner: ctx.interner)
        let input = try JSONDecoder().decode(InferenceTypeInput.self, from: JSONEncoder().encode(graph.input))
        #expect(input == graph.input)
        #expect(input.roots.map { graph.sourceTypes[Int($0.rawValue)] } == roots)
        guard case let .functionType(mapped) = input.types[Int(input.roots[0].rawValue)],
              case let .classType(boundKind) = input.types[Int(input.roots[1].rawValue)],
              case let .invariant(recursive)? = boundKind.args.first,
              case let .typeParam(parameterKind) = input.types[Int(recursive.rawValue)],
              case let .classType(leafKind) = input.types[Int(input.roots[2].rawValue)] else {
            Issue.record("Expected function, F-bound and nullable class")
            return
        }
        #expect(mapped == FunctionType(
            contextReceivers: [input.roots[1]], receiver: input.roots[2], params: [input.roots[1], input.roots[2]],
            returnType: input.roots[1], isSuspend: true, isCallableReference: true, nullability: .platformType,
            throws: [input.roots[2]]
        ))
        let typeParameter = input.symbols[Int(parameterKind.symbol.rawValue)]
        #expect(typeParameter.bounds.contains(input.roots[1]))
        #expect(typeParameter.owner == boundKind.classSymbol)
        #expect(graph.sourceSymbols[Int(parameterKind.symbol.rawValue)] == parameter)
        #expect(leafKind.nullability == .nullable)
        let edge = try #require(input.symbols[Int(leafKind.classSymbol.rawValue)].supertypes.first { $0.symbol == boundKind.classSymbol })
        guard case let .invariant(argument)? = edge.arguments.first,
              case let .classType(edgeLeaf) = input.types[Int(argument.rawValue)] else {
            Issue.record("Expected Node<Leaf> supertype")
            return
        }
        #expect(edgeLeaf.classSymbol == leafKind.classSymbol)
        #expect(edgeLeaf.nullability == .nonNull)
        let worker = sema.types.makeSemaWorkerTypes()
        #expect(try InferenceTypeInput.extract(roots: roots, types: worker, symbols: sema.symbols, interner: ctx.interner).input == input)
    }

    @Test
    func functionParameterKeepsItsOwnScope() throws {
        let ctx = try analyze()
        let sema = try #require(ctx.sema)
        let echo = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern("echo")]))
        let signature = try #require(sema.symbols.functionSignature(for: echo))
        let graph = try InferenceTypeInput.extract(
            roots: [signature.returnType], types: sema.types, symbols: sema.symbols, interner: ctx.interner
        )
        guard case let .typeParam(parameter) = graph.input.types[0] else {
            Issue.record("Expected method type parameter")
            return
        }
        let owner = try #require(graph.input.symbols[Int(parameter.symbol.rawValue)].owner)
        #expect(graph.sourceSymbols[Int(owner.rawValue)] == echo)
    }

    @Test
    func localIndicesAreIndependentOfDeclarationAndInterningOrder() throws {
        func extract(_ ctx: CompilationContext) throws -> (SymbolID, InferenceTypeInput) {
            let sema = try #require(ctx.sema)
            let leaf = try #require(sema.symbols.lookupNominal(fqName: [ctx.interner.intern("Leaf")]))
            let root = sema.types.make(.classType(ClassType(classSymbol: leaf)))
            return (leaf, try InferenceTypeInput.extract(roots: [root], types: sema.types, symbols: sema.symbols, interner: ctx.interner).input)
        }
        let original = try extract(analyze())
        let shifted = try extract(analyze(prefix: "class Padding<P>(val p: P)"))
        #expect(original.0 != shifted.0)
        #expect(original.1 == shifted.1)
    }

    @Test
    func reorderingAnOverloadWithTheSameBinderNamePreservesTheInput() throws {
        let unrelated = "fun <T> echo(x: T, y: T): T = x"
        func capture(_ ctx: CompilationContext) throws -> InferenceTypeInput {
            let sema = try #require(ctx.sema)
            let overloads = sema.symbols.lookupAll(fqName: [ctx.interner.intern("echo")])
            let signatures = overloads.compactMap { sema.symbols.functionSignature(for: $0) }
            let function = try #require(signatures.first { $0.parameterTypes.count == 1 })
            return try InferenceTypeInput.extract(
                roots: [function.returnType], types: sema.types, symbols: sema.symbols, interner: ctx.interner
            ).input
        }
        let before = try capture(analyze(prefix: unrelated))
        let after = try capture(analyze(suffix: unrelated))
        #expect(before == after)
    }

    @Test
    func unknownReferencesAreDistinctFromRegisteredErrorType() throws {
        let ctx = try analyze()
        let sema = try #require(ctx.sema)
        func extract(_ id: TypeID) throws -> InferenceTypeInput {
            try InferenceTypeInput.extract(roots: [id], types: sema.types, symbols: sema.symbols, interner: ctx.interner).input
        }
        #expect(try extract(sema.types.errorType).types == [.error])
        #expect(throws: InferenceTypeInput.ExtractionError.unknownType(.invalid)) {
            try extract(.invalid)
        }
        let dangling = sema.types.make(.classType(ClassType(classSymbol: .invalid)))
        #expect(throws: InferenceTypeInput.ExtractionError.unknownSymbol(.invalid)) {
            try extract(dangling)
        }
    }
}
