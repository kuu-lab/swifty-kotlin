#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct SupertypeHeaderLeanMigrationTests {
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
    func infixByLambdaBraceDoesNotStartAnonymousObjectBody() throws {
        let lexed = lex("I by value by {} {}")
        let tokens = lexed.tokens.filter { $0.kind != .eof }
        let byIndices = tokens.indices.filter { tokens[$0].kind == .softKeyword(.by) }
        let infixBy = try #require(byIndices.last)
        let lambdaClose = try #require(tokens.indices.first {
            $0 > infixBy && tokens[$0].kind == .symbol(.rBrace)
        })
        let bodyStart = try #require(tokens.indices.first {
            $0 > lambdaClose && tokens[$0].kind == .symbol(.lBrace)
        })
        let scan = try #require(LeanParser.scanSupertypeHeader(
            in: tokens,
            from: 0,
            mode: .anonymousObject,
            diagnostics: lexed.diagnostics,
            delegateMarker: .at(byIndices[0])
        ))

        #expect(scan.boundaryIndex == bodyStart)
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
