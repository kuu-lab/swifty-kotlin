#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct SupertypeHeaderLeanMigrationTests {
    private struct LegacyScan {
        let ranges: [Range<Int>]
        let boundaryIndex: Int
    }

    @Test
    func classSupertypeSegmentsMatchPreviousSwiftScan() throws {
        let fixtures = [
            "Base by combine(1, 2), Next where T : Any { body() }",
            "Base by when (flag) { true -> object : I, J { f(1, 2); }; else -> IImpl() }, Next { body() }",
            "Base by object : I, J { f(1, 2); }, Next { body() }",
            "Base by if (flag) { IImpl() } else { IImpl() }, Next { body() }",
        ]

        for source in fixtures {
            let lexed = lex(source)
            let tokens = lexed.tokens.filter { $0.kind != .eof }
            let expected = legacyClassScan(tokens)
            let actual = try #require(LeanParser.scanSupertypeHeader(
                in: tokens,
                from: 0,
                mode: .classDeclaration,
                diagnostics: lexed.diagnostics
            ))

            #expect(actual.entries.map(\.range) == expected.ranges)
            #expect(actual.boundaryIndex == expected.boundaryIndex)
            #expect(lexed.diagnostics.diagnostics.isEmpty)
        }
    }

    @Test
    func anonymousObjectDelegateBoundariesMatchPreviousSwiftScan() throws {
        let fixtures = [
            "Base by combine(1, 2), Next { body() }",
            "Base by object : I, J { f(1, 2); }, Next { body() }",
            "Base by when (flag) { true -> object : I, J { f() }; else -> IImpl() }, Next { body() }",
            "Base by if (flag) { IImpl() } else { IImpl() }, Next { body() }",
            "Base by when (flag) { true -> IImpl(); else -> IImpl() } { body() }",
            "Base by run { IImpl() }, Next { body() }",
            "Base by combine(value < limit, value > 0), Next { body() }",
        ]

        for source in fixtures {
            let lexed = lex(source)
            let tokens = lexed.tokens.filter { $0.kind != .eof }
            let byIndex = try #require(tokens.firstIndex { $0.kind == .softKeyword(.by) })
            let expectedBoundary = legacyObjectDelegateBoundary(tokens, byIndex: byIndex)
            let actual = try #require(LeanParser.scanSupertypeHeader(
                in: tokens,
                from: 0,
                mode: .anonymousObject,
                diagnostics: lexed.diagnostics
            ))
            let first = try #require(actual.entries.first)

            #expect(first.delegateIndex == byIndex)
            #expect(first.range.upperBound == expectedBoundary)
            #expect(actual.boundaryIndex == expectedBoundary || first.stop == .comma)
            #expect(lexed.diagnostics.diagnostics.isEmpty)
        }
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

    private func legacyClassScan(_ tokens: [Token]) -> LegacyScan {
        var ranges: [Range<Int>] = []
        var rangeStart = 0
        var index = 0
        var depth = BuildASTPhase.BracketDepth()
        var delegate = DelegateExpressionBraceTracker()

        while index < tokens.count {
            let token = tokens[index]
            if depth.isAtTopLevel {
                if token.kind == .symbol(.lBrace) {
                    if delegate.braceContinuesDelegateExpression() {
                        delegate.note(token.kind, atTopLevel: true)
                        depth.track(token.kind)
                        index += 1
                        continue
                    }
                    break
                }
                if token.kind == .symbol(.semicolon) || token.kind == .softKeyword(.where) {
                    break
                }
                if token.kind == .symbol(.comma), delegate.commaEndsSupertypeEntry {
                    ranges.append(rangeStart ..< index)
                    rangeStart = index + 1
                    delegate.reset()
                    index += 1
                    continue
                }
            }
            delegate.note(token.kind, atTopLevel: depth.isAtTopLevel)
            depth.track(token.kind)
            index += 1
        }
        ranges.append(rangeStart ..< index)
        return LegacyScan(ranges: ranges, boundaryIndex: index)
    }

    private func legacyObjectDelegateBoundary(_ tokens: [Token], byIndex: Int) -> Int {
        var index = byIndex + 1
        var depth = BuildASTPhase.BracketDepth()
        var delegate = DelegateExpressionBraceTracker()
        delegate.note(.softKeyword(.by), atTopLevel: true)

        while index < tokens.count {
            let token = tokens[index]
            if depth.isAtTopLevel {
                if token.kind == .symbol(.lBrace), delegate.braceContinuesDelegateExpression() {
                    delegate.note(token.kind, atTopLevel: true)
                    depth.track(token.kind)
                    index += 1
                    continue
                }
                if [.symbol(.lBrace), .symbol(.semicolon), .symbol(.rParen), .symbol(.rBrace)].contains(token.kind)
                    || (token.kind == .symbol(.comma) && delegate.commaEndsSupertypeEntry)
                {
                    break
                }
            }
            delegate.note(token.kind, atTopLevel: depth.isAtTopLevel)
            if depth.isBracketBraceParenTopLevel
                || (token.kind != .symbol(.lessThan) && token.kind != .symbol(.greaterThan))
            {
                depth.track(token.kind)
            }
            index += 1
        }
        return index
    }
}
#endif
