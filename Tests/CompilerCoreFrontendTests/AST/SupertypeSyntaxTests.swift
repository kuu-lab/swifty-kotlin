#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct SuperTypeConstructorArgumentObjectLiteralTests {
    @Test func objectSupertypeCommaStaysInsideInnerClassSuperArgument() throws {
        let (ast, ctx) = try buildASTModule(from: """
        interface Callback { fun value(): String }
        open class Base(val callback: Callback)
        open class Outer(val x: String) {
            open inner class Inner
            inner class Nested : Base(object : Outer.Inner(), Callback {
                override fun value() = x
            })
            inner class Simple : Base(object : Callback { override fun value() = x })
            fun makeCallback(): Callback = object : Outer.Inner(), Callback {
                override fun value() = x
            }
        }
        """, includeStdlib: false)

        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
        guard let outer = ast.arena.decls.compactMap({ decl -> ClassDecl? in
            guard case let .classDecl(value) = decl,
                  ctx.interner.resolve(value.name) == "Outer"
            else { return nil }
            return value
        }).first else {
            Issue.record("Expected the Outer class.")
            return
        }
        guard let nested = outer.nestedClasses.compactMap({ declID -> ClassDecl? in
            guard case let .classDecl(value)? = ast.arena.decl(declID),
                  ctx.interner.resolve(value.name) == "Nested"
            else { return nil }
            return value
        }).first else {
            Issue.record("Expected the Nested inner class.")
            return
        }
        let nestedArgument = try #require(nested.superTypeEntries.first?.constructorArgs.first)
        guard case let .objectLiteral(superTypes, objectDeclID?, _) = ast.arena.expr(nestedArgument.expr),
              case let .objectDecl(objectDecl)? = ast.arena.decl(objectDeclID)
        else {
            Issue.record("Expected the complete anonymous object expression as the super constructor argument.")
            return
        }
        #expect(superTypes.count == 2)
        #expect(objectDecl.memberFunctions.count == 1)
        let memberID = try #require(objectDecl.memberFunctions.first)
        guard case let .funDecl(member)? = ast.arena.decl(memberID) else {
            Issue.record("Expected the anonymous object's override as a member function.")
            return
        }
        #expect(ctx.interner.resolve(member.name) == "value")
        #expect(member.modifiers.contains(.override))

        guard let simple = outer.nestedClasses.compactMap({ declID -> ClassDecl? in
            guard case let .classDecl(value)? = ast.arena.decl(declID),
                  ctx.interner.resolve(value.name) == "Simple"
            else { return nil }
            return value
        }).first else {
            Issue.record("Expected the Simple inner class.")
            return
        }
        #expect(simple.superTypeEntries.first?.constructorArgs.count == 1)

        guard let makeCallback = ast.arena.decls.compactMap({ decl -> FunDecl? in
            guard case let .funDecl(value) = decl,
                  ctx.interner.resolve(value.name) == "makeCallback"
            else { return nil }
            return value
        }).first else {
            Issue.record("Expected the makeCallback function.")
            return
        }
        guard case let .expr(bodyID, _) = makeCallback.body,
              case let .objectLiteral(memberSuperTypes, _, _) = ast.arena.expr(bodyID)
        else {
            Issue.record("Expected the ordinary member function's anonymous object expression.")
            return
        }
        #expect(memberSuperTypes.count == 2)
    }

    @Test func overrideRemainsInvalidOnATrueLocalFunction() throws {
        let (ast, ctx) = try buildASTModule(from: """
        fun invalid() {
            override fun local() = "bad"
        }
        """, includeStdlib: false)

        #expect(ast.arena.exprs.contains { expr in
            if case .localFunDecl = expr { return true }
            return false
        })
        #expect(ctx.diagnostics.diagnostics.contains {
            $0.code == "KSWIFTK-SEMA-0400"
                && $0.message == "modifier 'override' is not applicable to 'local function'."
        })
    }
}

@Suite("SuperTypeParsing")
struct SuperTypeParsingTests {

    private func buildAST(_ source: String) throws -> (ASTModule, CompilationContext) {
        try buildASTModule(from: source, includeStdlib: false)
    }

    /// First user-source class with the given name; bundled stdlib
    /// declarations share the arena and must be skipped.
    private func userClassDecl(named name: String, in ast: ASTModule, ctx: CompilationContext) throws -> ClassDecl {
        try #require(ast.arena.declarations().lazy.compactMap { decl -> ClassDecl? in
            guard case let .classDecl(cls) = decl,
                  isUserSourceRange(cls.range, in: ctx)
            else { return nil }
            return cls
        }.first { ctx.interner.resolve($0.name) == name })
    }

    private func userInterfaceDecl(named name: String, in ast: ASTModule, ctx: CompilationContext) throws -> InterfaceDecl {
        try #require(ast.arena.declarations().lazy.compactMap { decl -> InterfaceDecl? in
            guard case let .interfaceDecl(iface) = decl,
                  isUserSourceRange(iface.range, in: ctx)
            else { return nil }
            return iface
        }.first { ctx.interner.resolve($0.name) == name })
    }

    @Test
    func testInterfaceFunctionTypeLiteralSupertype() throws {
        let (ast, ctx) = try buildAST("""
        interface KProperty0<V> : () -> V
        """)

        #expect(!ctx.diagnostics.hasError)

        let iface = try userInterfaceDecl(named: "KProperty0", in: ast, ctx: ctx)
        #expect(iface.superTypes.count == 1)

        let superType = try #require(ast.arena.typeRef(iface.superTypes[0]))
        guard case .functionType(let contextReceivers, let receiver, let params, let returnType, let isSuspend, let nullable) = superType else {
            Issue.record("Expected function type supertype, got \(superType)")
            return
        }

        #expect(contextReceivers.isEmpty)
        #expect(receiver == nil)
        #expect(params.isEmpty)
        #expect(!isSuspend)
        #expect(!nullable)

        let returnRef = try #require(ast.arena.typeRef(returnType))
        guard case .named(let path, let args, let returnNullable) = returnRef else {
            Issue.record("Expected named return type, got \(returnRef)")
            return
        }
        #expect(path.map { ctx.interner.resolve($0) } == ["V"])
        #expect(args.isEmpty)
        #expect(!returnNullable)
    }

    @Test
    func testClassFunctionTypeLiteralSupertype() throws {
        let (ast, ctx) = try buildAST("""
        class KProperty0<V> : () -> V
        """)

        #expect(!ctx.diagnostics.hasError)

        let cls = try userClassDecl(named: "KProperty0", in: ast, ctx: ctx)
        #expect(cls.superTypeEntries.count == 1)

        let superType = try #require(ast.arena.typeRef(cls.superTypeEntries[0].typeRef))
        guard case .functionType(_, _, let params, let returnType, let isSuspend, let nullable) = superType else {
            Issue.record("Expected function type supertype, got \(superType)")
            return
        }
        #expect(params.isEmpty)
        #expect(!isSuspend)
        #expect(!nullable)

        let returnRef = try #require(ast.arena.typeRef(returnType))
        guard case .named(let path, let args, _) = returnRef else {
            Issue.record("Expected named return type, got \(returnRef)")
            return
        }
        #expect(path.map { ctx.interner.resolve($0) } == ["V"])
        #expect(args.isEmpty)
    }

    @Test
    func testNamedSupertypeWithConstructorInvocation() throws {
        let (ast, ctx) = try buildAST("""
        open class Parent(x: Int)
        class Child : Parent(42)
        """)

        #expect(!ctx.diagnostics.hasError)

        let child = try userClassDecl(named: "Child", in: ast, ctx: ctx)
        #expect(child.superTypeEntries.count == 1)

        let superType = try #require(ast.arena.typeRef(child.superTypeEntries[0].typeRef))
        guard case .named(let path, let args, let nullable) = superType else {
            Issue.record("Expected named supertype, got \(superType)")
            return
        }
        #expect(path.map { ctx.interner.resolve($0) } == ["Parent"])
        #expect(args.isEmpty)
        #expect(!nullable)
    }

    @Test
    func testSupertypeConstructorInvocationKeepsNamedAndSpreadArguments() throws {
        let (ast, ctx) = try buildAST("""
        open class Parent(val x: Int = 0, vararg val ys: Int)
        class Named : Parent(ys = intArrayOf(1), x = 2)
        class Spread(zs: IntArray) : Parent(2, *zs)
        """)

        #expect(!ctx.diagnostics.hasError)

        let named = try userClassDecl(named: "Named", in: ast, ctx: ctx)
        let namedArgs = try #require(named.superTypeEntries.first?.constructorArgs)
        #expect(namedArgs.map { $0.label.map(ctx.interner.resolve) } == ["ys", "x"])

        let spread = try userClassDecl(named: "Spread", in: ast, ctx: ctx)
        let spreadArgs = try #require(spread.superTypeEntries.first?.constructorArgs)
        #expect(spreadArgs.map(\.isSpread) == [false, true])
    }

    @Test
    func testReceiverFunctionTypeSupertype() throws {
        let (ast, ctx) = try buildAST("""
        interface Foo : String.() -> Unit
        """)

        #expect(!ctx.diagnostics.hasError)

        let iface = try userInterfaceDecl(named: "Foo", in: ast, ctx: ctx)
        #expect(iface.superTypes.count == 1)

        let superType = try #require(ast.arena.typeRef(iface.superTypes[0]))
        guard case .functionType(_, let receiver, let params, let returnType, _, _) = superType else {
            Issue.record("Expected function type supertype, got \(superType)")
            return
        }
        #expect(params.isEmpty)

        let receiverRef = try #require(receiver)
        let receiverType = try #require(ast.arena.typeRef(receiverRef))
        guard case .named(let path, let args, _) = receiverType else {
            Issue.record("Expected named receiver type, got \(receiverType)")
            return
        }
        #expect(path.map { ctx.interner.resolve($0) } == ["String"])
        #expect(args.isEmpty)

        let returnRef = try #require(ast.arena.typeRef(returnType))
        guard case .named(let returnPath, _, _) = returnRef else {
            Issue.record("Expected named return type, got \(returnRef)")
            return
        }
        #expect(returnPath.map { ctx.interner.resolve($0) } == ["Unit"])
    }
}

@Suite
struct SupertypeHeaderTests {
    @Test(arguments: [
        ("object : Base(1), I by impl {}", 2, 0),
        ("object : A(1), B(2), C() {}", 3, 1),
    ])
    func anonymousObjectKeepsEntryTypesAndLastNonemptyConstructorArgs(
        _ source: String, _ entryCount: Int, _ expectedConstructorEntry: Int
    ) throws {
        // Parser-only: retain the original representation even for multiple
        // constructor entries that may be rejected by later semantic analysis.
        let lexed = lex(source)
        let arena = ASTArena()
        let parser = BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens.dropLast(), interner: lexed.interner,
            astArena: arena, diagnostics: lexed.diagnostics
        )
        let expression = try #require(parser.parse())
        guard case let .objectLiteral(types, declID?, _)? = arena.expr(expression),
              case let .objectDecl(declaration)? = arena.decl(declID)
        else {
            Issue.record("Expected anonymous object declaration")
            return
        }
        let entries = declaration.superTypeEntries
        try #require(entries.count == entryCount)
        #expect(types == entries.map(\.typeRef))
        #expect(declaration.superTypes == types)
        #expect(declaration.superTypeConstructorArgs == entries[expectedConstructorEntry].constructorArgs)
        #expect(!declaration.superTypeConstructorArgs.isEmpty)
    }

    @Test
    func nestedDelegateObjectCommasAndBracesStayInsideItsEntry() throws {
        let (ast, ctx) = try buildASTModule(from: """
        interface I { fun f(): String }
        interface J { fun j(): String }
        interface D { fun d(): String }
        val outer = object : I by object : I, J {
            override fun f() = "inner"
        }, D {
            override fun d() = "outer"
        }
        """, includeStdlib: false)

        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
        let objectLiterals = ast.arena.exprs.compactMap { expr -> ([TypeRefID], ObjectDecl)? in
            guard case let .objectLiteral(superTypes, declID, _) = expr,
                  let declID,
                  case let .objectDecl(decl)? = ast.arena.decl(declID)
            else {
                return nil
            }
            return (superTypes, decl)
        }
        let outer = try #require(objectLiterals.first { object in
            object.1.memberFunctions.contains { functionID in
                guard case let .funDecl(function)? = ast.arena.decl(functionID) else { return false }
                return ctx.interner.resolve(function.name) == "d"
            }
        })
        #expect(outer.0.count == 2)
        #expect(outer.1.superTypeEntries.count == 2)
        let delegateID = try #require(outer.1.superTypeEntries.first?.delegateExpression)
        guard case let .objectLiteral(nestedSuperTypes, nestedDeclID, _) = ast.arena.expr(delegateID),
              let nestedDeclID,
              case let .objectDecl(nestedDecl)? = ast.arena.decl(nestedDeclID)
        else {
            Issue.record("Expected the delegate expression to remain a nested object literal.")
            return
        }
        #expect(nestedSuperTypes.count == 2)
        #expect(nestedDecl.memberFunctions.count == 1)
    }

    @Test
    func functionBodyObjectLiteralUsesSliceRelativeHeaderOffset() throws {
        let (ast, ctx) = try buildASTModule(from: """
        interface Marker
        fun withSupertype() = object : Marker {}
        """, includeStdlib: false)

        #expect(ctx.errorDiagnostics.isEmpty, "Got: \(ctx.errorDiagnostics)")
        let superTypes = ast.arena.exprs.compactMap { expr -> [TypeRefID]? in
            guard case let .objectLiteral(superTypes, _, _) = expr else { return nil }
            return superTypes
        }
        #expect(superTypes.count == 1)
        #expect(superTypes.first?.count == 1)
    }

    @Test
    func softKeywordByRemainsAnAnonymousObjectSupertypeName() throws {
        let (ast, ctx) = try buildASTModule(from: """
        interface by {}
        fun accept(value: by): by = value
        fun make(): by = accept(object : by {})
        """, includeStdlib: false)

        #expect(ctx.errorDiagnostics.isEmpty, "Got: \(ctx.errorDiagnostics)")
        let objectSuperTypes = ast.arena.exprs.compactMap { expr -> [TypeRefID]? in
            guard case let .objectLiteral(superTypes, _, _) = expr else { return nil }
            return superTypes
        }
        #expect(objectSuperTypes.count == 1)
        #expect(objectSuperTypes.first?.count == 1)
    }

    @Test
    func infixByCallWithLambdaRemainsInsideAnonymousObjectDelegate() throws {
        let (ast, ctx) = try buildASTModule(from: """
        interface I {}
        class B : I
        infix fun I.by(block: () -> Unit): I = B()
        fun variableDelegate(value: I): I = object : I by value {}
        fun infixDelegate(value: I): I = object : I by value by {}
        """, includeStdlib: false)

        #expect(ctx.errorDiagnostics.isEmpty, "Got: \(ctx.errorDiagnostics)")
        let delegates = ast.arena.exprs.compactMap { expr -> ExprID? in
            guard case let .objectLiteral(_, declID?, _) = expr,
                  case let .objectDecl(decl)? = ast.arena.decl(declID)
            else {
                return nil
            }
            return decl.superTypeEntries.first?.delegateExpression
        }
        #expect(delegates.count == 2)
        #expect(delegates.contains { id in
            if case let .nameRef(name, _) = ast.arena.expr(id) {
                return ctx.interner.resolve(name) == "value"
            }
            return false
        })
        #expect(delegates.contains { id in
            guard case let .memberCall(_, callee, _, args, _) = ast.arena.expr(id) else {
                return false
            }
            return ctx.interner.resolve(callee) == "by" && args.count == 1
        })
    }

    @Test
    func explicitDelegateMarkersStopAtFirstCommaInNonzeroSlice() throws {
        let lexed = lex("prefix A, B by impl, C {}")
        let tokens = lexed.tokens.dropFirst().dropLast()
        let first = try #require(LeanParser.scanSupertypeHeader(
            in: tokens, from: 0, mode: .anonymousObject, diagnostics: lexed.diagnostics,
            delegateMarker: .none
        ))
        #expect(first.entries.map(\.range) == [0 ..< 1])
        #expect(first.boundaryIndex == 1)
        let delegated = try #require(LeanParser.scanSupertypeHeader(
            in: tokens, from: 2, mode: .anonymousObject, diagnostics: lexed.diagnostics,
            delegateMarker: .at(3)
        ))
        #expect(delegated.entries.map(\.range) == [2 ..< 5])
        #expect(delegated.entries.first?.delegateIndex == 3)
        #expect(delegated.boundaryIndex == 5)
        let automatic = try #require(LeanParser.scanSupertypeHeader(
            in: tokens, from: 0, mode: .classDeclaration, diagnostics: lexed.diagnostics
        ))
        #expect(automatic.entries.map(\.range) == [0 ..< 1, 2 ..< 5, 6 ..< 7])
        #expect(automatic.boundaryIndex == 7)
    }

    @Test
    func simpleAnonymousObjectSupertypeDoesNotInheritExpressionDepth() throws {
        var expression = "object : I {}"
        for _ in 0..<10 {
            expression = "id(\(expression))"
        }
        let (_, ctx) = try buildASTModule(from: """
        interface I {}
        fun id(value: I): I = value
        fun make(): I = \(expression)
        """, includeStdlib: false)

        #expect(ctx.errorDiagnostics.isEmpty, "Got: \(ctx.errorDiagnostics)")
        #expect(ctx.diagnosticsWithCode("KSWIFTK-PARSE-TYPE-DEPTH", severity: .error).isEmpty)
    }

    @Test
    func malformedAnonymousObjectDelegateReportsExpectedExpression() throws {
        let (_, ctx) = try buildASTModule(from: """
        interface Marker {}
        fun accept(value: Marker): Marker = value
        fun make(): Marker = accept(object : Marker by * {})
        """, includeStdlib: false)

        #expect(ctx.diagnosticsWithCode("KSWIFTK-PARSE-0001", severity: .error).count == 1)
    }
}
#endif
