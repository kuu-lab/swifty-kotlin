@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct LocalNominalHeaderLeanTests {
    @Test
    func functionAndLambdaBuildLocalNominalsAndKeepExpressionFallbacks() throws {
        let (ast, context) = try buildASTModule(from: """
        annotation class Marker(val value: Int)

        fun f() {
            @Marker((1 + 2))
            open class Local
            companion@ while (false) {}
            val value = object {}
            val lambda = {
                class InLambda
                val nested = object {}
                1
            }
        }
        """, includeStdlib: false)

        let localClasses = ast.arena.exprs.compactMap { expression -> ClassDecl? in
            guard case let .localNominalDecl(declID, _) = expression,
                  case let .classDecl(declaration)? = ast.arena.decl(declID)
            else { return nil }
            return declaration
        }
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        #expect(Set(localClasses.map { context.interner.resolve($0.name) }) == ["Local", "InLambda"])
        let local = try #require(localClasses.first { context.interner.resolve($0.name) == "Local" })
        #expect(local.annotations.map(\.name) == ["Marker"])
        #expect(ast.arena.exprs.contains {
            guard case let .whileExpr(_, _, label?, _) = $0 else { return false }
            return context.interner.resolve(label) == "companion"
        })
        #expect(ast.arena.exprs.filter {
            if case .objectLiteral = $0 { return true }
            return false
        }.count == 2)
    }

    @Test(arguments: [
        ("interface Local", "KSWIFTK-SEMA-0429"),
        ("fun interface Local", "KSWIFTK-SEMA-0429"),
        ("companion object Local", "KSWIFTK-SEMA-0401"),
    ])
    func localInterfaceAndCompanionObjectKeepTheirDiagnostics(statement: String, code: String) throws {
        let (_, context) = try buildASTModule(from: "fun f() { \(statement) {} }", includeStdlib: false)
        #expect(context.errorDiagnostics.map(\.code) == [code])
    }
}

#if canImport(Testing)
@Suite
struct LocalDeclarationTailLeanTests {
    @Test
    func sharedTokenReaderUsesBufferRelativeBounds() {
        let tokens = lex("prefix val x: Box<Int> = make()").tokens
        for slice in [tokens.dropFirst(), tokens.prefix(0)] {
            slice.withUnsafeBufferPointer { buffer in
                withUnsafePointer(to: buffer) { state in
                    let raw = UnsafeMutableRawPointer(mutating: state)
                    for offset in buffer.indices {
                        #expect(LeanParser.readBalancedDelimiterToken(raw, offset) == LeanParser.tokenCode(buffer[offset].kind).rawValue)
                    }
                    for offset in [Int.min, -1, buffer.count, Int.max] {
                        #expect(LeanParser.readBalancedDelimiterToken(raw, offset) == LeanParser.tokenCode(.eof).rawValue)
                    }
                }
            }
        }
    }

    @Test(arguments: [false, true])
    func parsesNestedGenericTypeAndInitializer(isDelegated: Bool) throws {
        let separator = isDelegated ? "by" : "="
        let (ast, context) = try buildASTModule(from: """
        fun demo() {
            val value: Box<Box<Int?>> \(separator) make()
            val callback = { val nested: Box<Box<Int?>> \(separator) make(); nested }
        }
        """, includeStdlib: false)
        #expect(context.errorDiagnostics.isEmpty)

        for name in ["value", "nested"] {
            let declaration = try #require(ast.arena.exprs.first { expression in
                guard case let .localDecl(symbol, _, _, _, _, _, _) = expression else { return false }
                return context.interner.resolve(symbol) == name
            })
            guard case let .localDecl(_, false, type?, initializer?, delegated, false, _) = declaration,
                  case let .named(outer, outerArgs, false) = ast.arena.typeRef(type),
                  outerArgs.count == 1, case let .invariant(inner) = outerArgs[0],
                  case let .named(middle, middleArgs, false) = ast.arena.typeRef(inner),
                  middleArgs.count == 1, case let .invariant(leaf) = middleArgs[0],
                  case let .named(innerName, [], true) = ast.arena.typeRef(leaf),
                  case let .call(callee, typeArgs, args, _) = ast.arena.expr(initializer),
                  typeArgs.isEmpty, args.isEmpty,
                  case let .nameRef(initializerName, _) = ast.arena.expr(callee)
            else {
                Issue.record("Expected a typed local declaration with a call initializer for \(name)")
                continue
            }
            #expect(outer.map(context.interner.resolve) == ["Box"])
            #expect(middle.map(context.interner.resolve) == ["Box"])
            #expect(innerName.map(context.interner.resolve) == ["Int"])
            #expect(context.interner.resolve(initializerName) == "make")
            #expect(delegated == isDelegated)
        }
    }

    @Test(arguments: [
        ("val value: = 1", "="),
        ("val value: + = 1", "="),
        ("val value: by make()", "by"),
        ("val value:", ":"),
    ])
    func anchorsFailedTypeAnnotationToBoundary(declaration: String, token: String) throws {
        let source = "fun demo() { \(declaration) }"
        let (_, context) = try buildASTModule(from: source, includeStdlib: false)
        let diagnostics = context.errorDiagnostics.filter { $0.code == "KSWIFTK-PARSE-0020" }
        #expect(diagnostics.count == 1)
        let diagnostic = try #require(diagnostics.first)
        let range = try #require(diagnostic.primaryRange)
        let expected = try #require(source.range(of: token))
        #expect(range.start.offset == source[..<expected.lowerBound].utf8.count)
        #expect(range.end.offset == source[..<expected.upperBound].utf8.count)
    }
}
#endif

@Suite
struct LocalFunctionParameterLeanTests {
    @Test(arguments: [false, true])
    func keepsNestedCommasInTypesAndDefaultCalls(inLambda: Bool) throws {
        let localFunction = """
        fun local(count: Int = choose(1, 2), values: Map<String, Pair<Int, String>>,): Int = count
        """
        let body = inLambda ? "val block = {\n\(localFunction)\n}" : localFunction
        let (ast, context) = try buildASTModule(
            from: "fun choose(first: Int, second: Int) = first\nfun host() {\n\(body)\n}",
            includeStdlib: false
        )
        #expect(context.errorDiagnostics.isEmpty)

        let parameters = try #require(ast.arena.exprs.compactMap { expression -> [ValueParamDecl]? in
            guard case let .localFunDecl(name, _, parameters, _, _, _, _, _, _) = expression,
                  context.interner.resolve(name) == "local"
            else {
                return nil
            }
            return parameters
        }.first)
        try #require(parameters.count == 2)
        #expect(parameters.map { context.interner.resolve($0.name) } == ["count", "values"])

        let defaultValue = try #require(parameters[0].defaultValue)
        guard case let .call(callee, _, arguments, _) = ast.arena.expr(defaultValue),
              case let .nameRef(calleeName, _) = ast.arena.expr(callee)
        else {
            Issue.record("Expected a call as the first parameter's default value")
            return
        }
        #expect(context.interner.resolve(calleeName) == "choose")
        #expect(arguments.count == 2)
        #expect(!parameters[1].hasDefaultValue)

        let parameterType = try #require(parameters[1].type)
        guard case let .named(path, typeArguments, _) = ast.arena.typeRef(parameterType),
              case let .invariant(nestedType)? = typeArguments.last,
              case let .named(nestedPath, nestedArguments, _) = ast.arena.typeRef(nestedType)
        else {
            Issue.record("Expected a nested generic type for the second parameter")
            return
        }
        #expect(path.map { context.interner.resolve($0) } == ["Map"])
        #expect(typeArguments.count == 2)
        #expect(nestedPath.map { context.interner.resolve($0) } == ["Pair"])
        #expect(nestedArguments.count == 2)
    }

    @Test
    func rejectsMissingClosingParenthesis() throws {
        let (ast, context) = try buildASTModule(
            from: "fun host() {\n    fun broken(first: Int = choose(1, 2), second: Int\n}",
            includeStdlib: false
        )

        #expect(context.diagnosticsWithCode("KSWIFTK-PARSE-0004").contains {
            $0.message == "Unterminated '(' group."
        })
        #expect(!ast.arena.exprs.contains {
            if case .localFunDecl = $0 { return true }
            return false
        })
    }
}

@Suite
struct LocalFunctionSeparatorTests {
    @Test(arguments: [
        "fun value(): Int = 7; value()",
        "fun value(): Int = 7; val result = value()",
        "fun value(): Int = 7; fun after() = 8",
        "fun value(): Int = 7; class After",
        "fun value(): Int = 7;; value()",
        "fun value(): Int = 7;;",
        "fun value(): Int = 7;;\nvalue()",
        "fun value(): Int = 7; /*\n*/ value()",
        "fun value(): Int = if (true) { 7 } else { 8 }; value()",
        "fun value(): Int = ((7)); value()",
        "@Suppress(\"unused\") fun value(): Int = 7; value()",
    ], ["function", "localFunction", "lambda"])
    func rejectsSameLineFollower(body: String, context: String) throws {
        let diagnostics = try build(body, in: context)
        #expect(diagnostics.filter { $0.severity == .error }.map(\.code) == ["KSWIFTK-PARSE-0006"], "\(diagnostics)")
    }

    @Test(arguments: [
        "fun value(): Int = 7\nvalue()",
        "fun value(): Int = 7;\nvalue()",
        "fun value(): Int = 7\n; value()",
        "fun value(): Int = 7;\n; value()",
        "fun value(): Int = 7;",
        "fun value(): Int = ((7))",
        "fun value(): Int = 7 + (8)",
        "fun value(): Int = (7);\nvalue()",
        "@Suppress(\"unused\") fun value(): Int = 7;\nvalue()",
        "fun value(): Int { return 7 }; value()",
        "class Value; Value()",
        "val value = 7; value",
        "val value = object { fun first() = 7; fun second() = 8 }",
    ], ["function", "localFunction", "lambda"])
    func preservesValidSeparators(body: String, context: String) throws {
        let diagnostics = try build(body, in: context)
        #expect(!diagnostics.contains { $0.severity == .error }, "\(diagnostics)")
    }

    @Test(arguments: [
        "fun first() = 7; fun second() = 8",
        "class Value { fun first() = 7; fun second() = 8 }",
        "val value = object { fun first() = 7; fun second() = 8 }",
        "enum class Value { ENTRY { fun first() = 7; fun second() = 8 } }",
    ])
    func preservesNonlocalDeclarations(source: String) throws {
        let (_, context) = try buildASTModule(from: source, includeStdlib: false)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
    }

    @Test(arguments: [
        "fun f() {}",
        "fun f() {};",
        "fun f() {;};",
        "fun f() { } ;",
        "fun f() {",
    ])
    func emptyLocalFunctionBodyRangeStopsAtLastConsumedToken(source: String) throws {
        let lexed = lex(source)
        let tokens = Array(lexed.tokens.dropLast())
        let arena = ASTArena()
        let phase = BuildASTPhase(diagnostics: lexed.diagnostics)
        let declaration = try #require(phase.parseLocalFunDeclExpr(
            from: tokens, interner: lexed.interner, astArena: arena
        ))
        guard case let .localFunDecl(_, _, _, _, .block(expressions, bodyRange), _, range, _, _) = arena.expr(declaration) else {
            Issue.record("Expected an empty local function body")
            return
        }
        #expect(expressions.isEmpty)
        let open = try #require(tokens.first(where: { $0.kind == .symbol(.lBrace) }))
        let end = try #require(tokens.last(where: { $0.kind == .symbol(.rBrace) }) ?? tokens.last)
        #expect(bodyRange.start == open.range.start)
        #expect(bodyRange.end == end.range.end)
        #expect(range.end == end.range.end)
    }

    private func build(_ body: String, in context: String) throws -> [Diagnostic] {
        let source: String
        switch context {
        case "localFunction": source = "fun host() { fun nested() { \(body) } }"
        case "lambda": source = "fun host() { val block = { \(body) } }"
        default: source = "fun host() { \(body) }"
        }
        let (_, context) = try buildASTModule(from: source, includeStdlib: false)
        return context.diagnostics.diagnostics
    }
}

@Suite
struct LocalOperatorFunctionParsingTests {
    @Test
    func operatorAttributeSurvivesParsingAndSnapshot() throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false, allowDefaultStdlibLibrary: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data("""
        fun probe() {
            operator fun Int.unaryPlus(): Int = this
            fun Int.unaryMinus(): Int = this
            infix fun Int.plus(other: Int): Int = this + other
        }
        """.utf8))
        try runFrontend(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let arena = try #require(ctx.ast?.arena)
        let functions = arena.exprs.indices.filter {
            if case .localFunDecl = arena.exprs[$0] { return true }
            return false
        }.map { ExprID(rawValue: Int32($0)) }
        #expect(functions.count == 3)
        let operatorID = try #require(functions.first)
        #expect(arena.isOperatorFunction(operatorID))
        #expect(functions.dropFirst().allSatisfy { !arena.isOperatorFunction($0) })
        #expect(arena.isInfixFunction(try #require(functions.last)))

        let encoded = try JSONEncoder().encode(arena.snapshot())
        let restored = ASTArena(snapshot: try JSONDecoder().decode(ASTArenaSnapshot.self, from: encoded))
        #expect(restored.isOperatorFunction(operatorID))
        #expect(functions.dropFirst().allSatisfy { !restored.isOperatorFunction($0) })
        var legacy = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        legacy.removeValue(forKey: "operatorFunctionExpressions")
        let legacySnapshot = try JSONDecoder().decode(
            ASTArenaSnapshot.self, from: JSONSerialization.data(withJSONObject: legacy)
        )
        #expect(legacySnapshot.operatorFunctionExpressions.isEmpty)
    }

    @Test(arguments: [
        ("private fun helper() {}", "KSWIFTK-SEMA-0400"),
        ("operator fun Int.notAnOperator(): Int = this", "KSWIFTK-SEMA-0416"),
        ("operator fun mod(a: Int): Int = a", "KSWIFTK-SEMA-0416"),
        ("operator fun plus(a: Int, b: Int): Int = a", "KSWIFTK-SEMA-0439"),
        ("operator fun unaryPlus(): Int = 1", "KSWIFTK-SEMA-0439"),
        ("operator fun Int.unaryPlus(a: Int): Int = a", "KSWIFTK-SEMA-0439"),
        ("operator fun Int.plus(a: Int, b: Int): Int = a", "KSWIFTK-SEMA-0439"),
        ("operator fun Int.component1(a: Int): Int = a", "KSWIFTK-SEMA-0439"),
        ("operator fun Int.plus(vararg a: Int): Int = a.size", "KSWIFTK-SEMA-0439"),
        ("operator fun Int.plus(a: Int = 0): Int = a", "KSWIFTK-SEMA-0439"),
        ("operator fun of(vararg s: String): Int = s.size", "KSWIFTK-SEMA-0439"),
        ("operator fun Int.of(vararg s: String): Int = s.size", "KSWIFTK-SEMA-0439"),
    ])
    func invalidLocalModifiersRemainRejected(declaration: String, diagnostic: String) throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false, allowDefaultStdlibLibrary: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data("fun probe() { \(declaration) }".utf8))
        try runFrontend(ctx)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == diagnostic })
    }

    /// The local-`inline` diagnostic is deferred to sema so a covering
    /// `@Suppress("NOT_YET_SUPPORTED_LOCAL_INLINE_FUNCTION")` can silence it;
    /// a BuildAST-time error would abort the pipeline before suppressions are
    /// registered.
    @Test
    func unsuppressedLocalInlineFunctionRemainsRejected() throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false, allowDefaultStdlibLibrary: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data("fun probe() { inline fun helper() {} }".utf8))
        try runSema(ctx)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0400" })
    }
}

#if canImport(Testing)
extension BuildASTBodyParsingRegressionTests {
    @Test
    func testCallReceiverInfixDoesNotSwallowNextStatement() throws {
        let sources = [
            """
            package buildast.infixcall0
            class B {
                private fun rootSize() = 4
                fun g(): Int {
                    val leafCount = rootSize() shr LOG
                    val x = 1
                    return x
                }
                companion object { const val LOG: Int = 4 }
            }
            """,
            """
            package buildast.infixcall1
            fun g(): Int {
                val r = a or (b)
                val x = 1
                return x
            }
            """,
            """
            package buildast.infixcall2
            fun g(): Int {
                val m = n!! or 2
                val x = 1
                return x
            }
            """,
            """
            package buildast.infixcall3
            fun g(): Int {
                val r = a or
                    b
                val x = 1
                return x
            }
            """,
            """
            package buildast.infixcall4
            val LOG = 5
            fun h(): Int = 32
            fun g(): Int {
                val a = h() shr LOG
                val x = 1
                return x
            }
            """,
            """
            package buildast.infixcall5
            const val LOGC = 4
            fun h(): Int = 32
            fun g(): Int {
                val a = h() shr LOGC
                val x = 1
                return x
            }
            """,
        ]

        try withTemporaryFiles(contents: sources) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: false)
            try runFrontend(ctx)

            for path in paths {
                let errors = diagnosticsForPath(path, in: ctx).filter { $0.severity == .error }
                #expect(errors.isEmpty, "Call-receiver infix boundary should have no errors for \(path): \(errors.map(\.message))")
            }

            let ast = try #require(ctx.ast)
            let interner = ctx.interner
            let gName = interner.intern("g")
            let xName = interner.intern("x")
            for path in paths {
                let fileID = try #require(ctx.sourceManager.fileID(forPath: path))
                _ = try #require(ast.files.first { $0.fileID == fileID })
                let funDecl = try #require(ast.arena.declarations().compactMap { decl -> FunDecl? in
                    guard case let .funDecl(funDecl) = decl,
                          funDecl.name == gName
                    else {
                        return nil
                    }
                    return funDecl
                }.first, "Expected `fun g` in \(path)")

                guard case let .block(bodyExprs, _) = funDecl.body else {
                    Issue.record("g should have a block body in \(path)")
                    return
                }
                #expect(bodyExprs.count == 3,
                        "Expected 3 statements (two vals + return) in \(path), got \(bodyExprs.count)")
                let localNames = bodyExprs.compactMap { exprID -> InternedString? in
                    guard let expr = ast.arena.expr(exprID),
                          case let .localDecl(name, _, _, _, _, _, _) = expr
                    else {
                        return nil
                    }
                    return name
                }
                #expect(localNames.contains(xName),
                        "`val x` must survive after the infix statement in \(path), got locals \(localNames.map(interner.resolve))")
            }
        }
    }
}
#endif
