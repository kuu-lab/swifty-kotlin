#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ArrayConstructorTargetLeanMigrationTests {
    @Test(arguments: [
        "class IntArray(val label: String)",
        "class LocalArray(val label: String)\ntypealias IntArray = LocalArray",
    ])
    func declarationsInCurrentScopeShadowBuiltinArrayName(declaration: String) throws {
        let ctx = try semaContext(from: """
        \(declaration)
        fun make(): IntArray = IntArray("local")
        """, includeStdlib: true)
        let sema = try #require(ctx.sema)
        let call = try call(named: "IntArray", in: ctx)
        let callType = try #require(sema.bindings.exprType(for: call))
        guard case let .classType(classType) = sema.types.kind(of: callType),
              let classSymbol = sema.symbols.symbol(classType.classSymbol)
        else {
            Issue.record("Expected the scoped IntArray declaration to determine the expression type")
            return
        }
        #expect(classSymbol.fqName.first != ctx.interner.intern("kotlin"))
        #expect(sema.bindings.stdlibSpecialCallKind(for: call) == nil)
    }

    @Test
    func visibleFunctionBlocksTypeAliasArrayInterception() throws {
        let ctx = try semaContext(
            from: """
            typealias Values<T> = Array<T>
            fun Values(): Int = 1
            fun make(): Array<Int> = Values(1) { 0 }
            """,
            expecting: [.error()],
            includeStdlib: true
        )
        let call = try call(named: "Values", in: ctx)
        #expect(ctx.sema?.bindings.stdlibSpecialCallKind(for: call) == nil)
    }

    @Test
    func aliasExpansionSelectsGenericAndPrimitiveArrayTargets() throws {
        let ctx = try semaContext(from: """
        typealias GenericArray<T> = Array<T>
        typealias NestedArray<T> = GenericArray<T>
        typealias IntValues = IntArray
        fun generic() = NestedArray<Int>(1) { it }
        fun primitive() = IntValues(1) { it }
        """, includeStdlib: true)
        let sema = try #require(ctx.sema)
        let genericArray = try #require(sema.symbols.lookup(fqName: [
            ctx.interner.intern("kotlin"), ctx.interner.intern("Array"),
        ]))
        let intArray = try #require(sema.symbols.lookup(fqName: [
            ctx.interner.intern("kotlin"), ctx.interner.intern("IntArray"),
        ]))
        let genericCall = try call(named: "NestedArray", in: ctx)
        let primitiveCall = try call(named: "IntValues", in: ctx)

        guard let genericType = sema.bindings.exprType(for: genericCall),
              case let .classType(genericClass) = sema.types.kind(of: genericType),
              let primitiveType = sema.bindings.exprType(for: primitiveCall),
              case let .classType(primitiveClass) = sema.types.kind(of: primitiveType)
        else {
            Issue.record("Expected both type alias array expressions to have class types")
            return
        }
        #expect(genericClass.classSymbol == genericArray)
        #expect(genericClass.args == [.invariant(sema.types.intType)])
        #expect(primitiveClass.classSymbol == intArray)
        #expect(sema.bindings.stdlibSpecialCallKind(for: genericCall) == .arrayConstructor)
        #expect(sema.bindings.stdlibSpecialCallKind(for: primitiveCall) == .arrayConstructor)
    }

    private func call(named name: String, in ctx: CompilationContext) throws -> ExprID {
        let ast = try #require(ctx.ast)
        let expectedName = ctx.interner.intern(name)
        for index in ast.arena.exprs.indices {
            let exprID = ExprID(rawValue: Int32(index))
            guard case let .call(callee, _, _, _) = ast.arena.expr(exprID),
                  case let .nameRef(calleeName, _) = ast.arena.expr(callee),
                  calleeName == expectedName,
                  let range = ast.arena.exprRange(exprID),
                  ctx.sourceManager.origin(of: range.start.file) == .user
            else {
                continue
            }
            return exprID
        }
        Issue.record("Expected a user call to \(name)")
        throw TestFailure.missingCall
    }
}

private enum TestFailure: Error {
    case missingCall
}
#endif
