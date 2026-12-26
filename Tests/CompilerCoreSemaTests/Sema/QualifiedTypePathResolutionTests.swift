@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct TypeQualifierCallPathTests {
    enum PathShape: CaseIterable {
        case named
        case qualified
        case explicitMember
        case ordinaryCall
    }

    @Test(arguments: PathShape.allCases)
    func classifierPathKeepsArgumentsAndBindings(_ shape: PathShape) throws {
        let compilation = try semaContext(from: """
        class Outer<T> { inner class Inner<U, V> }
        """, includeStdlib: false)
        let ast = try #require(compilation.ast)
        let sema = try #require(compilation.sema)
        let interner = compilation.interner
        let resolver = OverloadResolver()
        let dataFlow = DataFlowAnalyzer()
        let driver = TypeCheckDriver(
            ast: ast, sema: sema, solver: ConstraintSolver(), resolver: resolver,
            dataFlow: dataFlow, interner: interner, diagnostics: compilation.diagnostics, semaCacheContext: nil
        )
        let fileID = try #require(ast.files.first?.fileID)
        let ctx = TypeInferenceContext(
            ast: ast, sema: sema, resolver: resolver, dataFlow: dataFlow,
            interner: interner, scope: FileScope(parent: nil, symbols: sema.symbols),
            implicitReceiverType: nil, loopDepth: 0, loopLabelStack: [], lambdaLabelStack: [],
            exportBlockLocalsForExpr: nil, flowState: DataFlowState(), currentFileID: fileID,
            enclosingClassSymbol: nil, visibilityChecker: VisibilityChecker(symbols: sema.symbols, interner: interner),
            outerReceiverTypes: [], semaCacheContext: nil, useNewInference: false,
            useUnrestrictedBuilderInference: false, useProperTypeInferenceConstraintsProcessing: false,
            globalOptInMarkerNames: []
        )
        let position = CompilerCore.SourceLocation(file: fileID, offset: 0)
        let range = SourceRange(start: position, end: position)
        let arena = ast.arena
        let outer = interner.intern("Outer")
        let inner = interner.intern("Inner")
        let int = arena.appendTypeRef(.named(path: [interner.intern("Int")], args: [], nullable: false))
        let string = arena.appendTypeRef(.named(path: [interner.intern("String")], args: [], nullable: false))
        let boolean = arena.appendTypeRef(.named(path: [interner.intern("Boolean")], args: [], nullable: false))
        let root = arena.appendExpr(.nameRef(outer, range))
        let receiver: ExprID
        if shape == .named {
            receiver = root
        } else {
            receiver = arena.appendExpr(.call(callee: root, typeArgs: [int], args: [], range: range))
            if shape != .ordinaryCall { arena.markTypeQualifierCall(receiver) }
        }
        let member = arena.appendExpr(.memberCall(
            receiver: receiver, callee: inner, typeArgs: [string], args: [], range: range
        ))
        if shape == .explicitMember { arena.markExplicitCall(member) }
        let appliedMember = arena.appendExpr(.call(callee: member, typeArgs: [boolean], args: [], range: range))
        arena.markTypeQualifierCall(appliedMember)
        let call = arena.appendExpr(.call(callee: appliedMember, typeArgs: [], args: [], range: range))
        arena.markTypeQualifierCall(call)
        let appendedTypeRef = TypeRefID(rawValue: Int32(arena.snapshot().typeRefs.count))

        if shape == .ordinaryCall || shape == .explicitMember {
            let inferred = driver.callChecker.inferTypeQualifierCallExpr(call, calleeID: appliedMember, range: range, ctx: ctx)
            #expect(inferred == nil)
            #expect(arena.typeRef(appendedTypeRef) == nil)
            #expect(sema.bindings.identifierSymbol(for: call) == nil)
            #expect(sema.bindings.identifierSymbol(for: root) == nil)
            return
        }

        var locals: LocalBindings = [:]
        let inferred = driver.callChecker.inferCallExpr(
            call, calleeID: appliedMember, args: [], range: range, ctx: ctx, locals: &locals, expectedType: nil
        )
        let nestedSymbol = try #require(sema.symbols.lookup(fqName: [outer, inner]))
        guard case let .classType(nestedType) = sema.types.kind(of: inferred) else {
            Issue.record("Expected the nested class type")
            return
        }
        #expect(nestedType.classSymbol == nestedSymbol)
        if shape == .qualified {
            #expect(nestedType.enclosingTypeArgs == [.invariant(sema.types.intType)])
            #expect(nestedType.args == [.invariant(sema.types.stringType), .invariant(sema.types.booleanType)])
        }
        #expect(sema.bindings.identifierSymbol(for: call) == nestedSymbol)
        #expect(sema.bindings.identifierSymbol(for: root) == nestedSymbol)
        #expect(sema.bindings.exprType(for: call) == inferred)
        #expect(sema.bindings.exprType(for: root) == inferred)

        let innerArgs: [TypeArgRef] = [.invariant(string), .invariant(boolean)]
        let expected: TypeRef = if shape == .qualified {
            .qualifiedNamed(segments: [
                NamedTypeSegment(name: outer, args: [.invariant(int)]),
                NamedTypeSegment(name: inner, args: innerArgs),
            ], nullable: false)
        } else {
            .named(path: [outer, inner], args: innerArgs, nullable: false)
        }
        #expect(arena.typeRef(appendedTypeRef) == expected)
    }
}

extension QualifiedClassLiteralTests {
    @Test
    func importedRootBeatsPackagePathThroughCallableScope() throws {
        let ctx = try semaContext(from: [
            "package chosen\nclass Outer { class Nested { class Deep } }",
            "package Outer.Nested\nclass Deep",
            """
            package consumer
            import chosen.Outer
            fun use(): Any {
                fun Outer() = 0
                return Outer.Nested.Deep::class
            }
            """,
        ], includeStdlib: false)
        let (ref, sema) = try classLiteral(in: ctx)
        let target = try #require(sema.symbols.lookup(fqName:
            ["chosen", "Outer", "Nested", "Deep"].map { ctx.interner.intern($0) }
        ))
        #expect(sema.bindings.classRefTargetType(for: ref) == sema.types.make(.classType(ClassType(classSymbol: target))))
        #expect(!sema.bindings.boundClassRefExprs.contains(ref))
    }

    @Test
    func missingClassifierSegmentDoesNotResumePackageLookup() throws {
        let ctx = try semaContext(from: """
        class Outer { class Nested }
        fun use() = Outer.Nested.Missing::class
        """, expecting: [.error(containing: "Missing")], includeStdlib: false)
        let (ref, sema) = try classLiteral(in: ctx)
        #expect(sema.bindings.classRefTargetType(for: ref) == nil)
        #expect(sema.bindings.exprType(for: ref) == sema.types.errorType)
    }

    @Test
    func extensionPropertyWithoutReceiverDoesNotHidePackageRoot() throws {
        let ctx = try semaContext(from: [
            "package space.nested\nclass Item",
            """
            package consumer
            val String.space: Int get() = 0
            fun use() = space.nested.Item::class
            """,
        ], includeStdlib: false)
        let (ref, sema) = try classLiteral(in: ctx)
        let target = try #require(sema.symbols.lookup(fqName:
            ["space", "nested", "Item"].map { ctx.interner.intern($0) }
        ))
        #expect(sema.bindings.classRefTargetType(for: ref) == sema.types.make(.classType(ClassType(classSymbol: target))))
        #expect(!sema.bindings.boundClassRefExprs.contains(ref))
    }

    private func classLiteral(in ctx: CompilationContext) throws -> (ExprID, SemaModule) {
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let ref = try #require(firstExprID(in: ast) { _, expr in
            if case .callableRef = expr { return true }
            return false
        })
        return (ref, sema)
    }
}
