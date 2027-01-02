@testable import CompilerCore
import JVMFrontend
@testable import CompilerTestSupport
import Testing

@Suite
struct CompanionAfterBodylessFunctionTests {
    @Test(arguments: [
        ("abstract class Host", "abstract fun dropAll()", "companion object"),
        ("abstract class Host", "abstract fun dropAll()", "companion object Named"),
        ("abstract class Host", "abstract fun dropAll()", "companion\nobject"),
        ("abstract class Host", "abstract fun dropAll(): Unit", "companion object"),
        ("interface Host", "fun dropAll()", "companion object"),
        ("interface Host", "fun dropAll(): Unit", "companion object Named"),
    ])
    func bodylessFunctionKeepsFollowingCompanion(owner: String, function: String, header: String) throws {
        let source = """
        \(owner) {
            \(function)
            \(header) { const val ERROR_SEPARATOR = 7 }
        }
        """
        let parsed = parse(source)
        let functionNode = try #require(parsed.arena.nodes.first { $0.kind == .funDecl })
        let objectNode = try #require(parsed.arena.nodes.first { $0.kind == .objectDecl })
        #expect(parsed.diagnostics.diagnostics.isEmpty, "\(parsed.diagnostics.diagnostics)")
        #expect(functionNode.range.end.offset <= objectNode.range.start.offset)

        let context = try semaContext(from: source, includeStdlib: false)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let sema = try #require(context.sema)
        let host = try #require(context.symbol("Host"))
        let companion = try #require(sema.symbols.companionObjectSymbol(for: host))
        let companionName = try #require(sema.symbols.symbol(companion)).fqName
        let property = sema.symbols.lookup(fqName: companionName + [context.interner.intern("ERROR_SEPARATOR")])
        #expect(property != nil)
        let method = try #require(context.symbol("Host.dropAll"))
        #expect(sema.symbols.functionSignature(for: method)?.returnType == sema.types.unitType)
    }

    @Test(arguments: [
        "fun companion(): Int = 4\nfun call(): Int = companion()",
        "fun companion(): Int = 4\nfun call(): Int {\n return companion()\n}",
        "fun companion(): Int = 4\nfun call(): Int =\n companion()",
        "fun companion(): Int = 4\nfun call(): Int = if (true)\n companion()\nelse 0",
    ])
    func companionIdentifierCallsRemainExpressions(source: String) throws {
        let context = try semaContext(from: source, includeStdlib: false)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let ast = try #require(context.ast)
        #expect(!ast.arena.decls.contains { declaration in
            if case .objectDecl = declaration { return true }
            return false
        })
    }

    @Test(arguments: [
        "abstract fun dropAll()", "abstract fun dropAll(): Unit",
        "abstract fun <T> dropAll() where T: Any",
    ])
    func sameLineCompanionTerminatesFunctionHeader(function: String) throws {
        let source = "abstract class Host { \(function) companion object { const val ERROR_SEPARATOR = 7 } }"
        let context = try semaContext(from: source, includeStdlib: false)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        _ = try #require(context.sema)
        #expect(context.symbol("Host.Companion.ERROR_SEPARATOR") != nil)
    }

    @Test(arguments: ["companion", "@Mark companion", "Outer.companion", "@Mark Outer.companion"])
    func companionTypeNameRemainsInFunctionSignature(type: String) throws {
        let parsed = parse("""
        class companion
        class Outer { class companion }
        annotation class Mark
        abstract class Host {
            abstract fun value(): \(type)
            object Token
        }
        """)
        #expect(parsed.diagnostics.diagnostics.isEmpty, "\(parsed.diagnostics.diagnostics)")
        let index = try #require(parsed.arena.nodes.firstIndex { $0.kind == .funDecl })
        let tokens = parsed.arena.children(of: NodeID(rawValue: Int32(index))).compactMap { child -> TokenKind? in
            guard case let .token(id) = child else { return nil }
            return parsed.arena.token(id)?.kind
        }
        #expect(tokens.contains(.keyword(.companion)))
        let objectIndex = try #require(parsed.arena.nodes.firstIndex { $0.kind == .objectDecl })
        let objectTokens = parsed.arena.children(of: NodeID(rawValue: Int32(objectIndex))).compactMap { child -> TokenKind? in
            guard case let .token(id) = child else { return nil }
            return parsed.arena.token(id)?.kind
        }
        #expect(!objectTokens.contains(.keyword(.companion)))
    }

    @Test
    func infixCompanionWithObjectArgumentRemainsExpression() throws {
        let source = """
        infix fun Int.companion(other: Any): Int = this
        fun call(): Int = 1 companion object {}
        """
        let context = try semaContext(from: source, includeStdlib: false)
        try JVMSourceValidationPhase().run(context)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
    }

    @Test(arguments: [
        ("infix fun Int.companion(other: Any): Int = this\nfun call(): Int = 1 companion object {}", true),
        ("fun call(): Int = 1 companion 2", true),
        ("fun call(): Int = 1 companion (2)", true),
        ("fun call(): Int = value().companion(2)", true),
        ("class C { val x = 1\ncompanion object {} }", true),
        ("class C { val x = 1; companion object {} }", true),
        ("fun call(): Int = value()companion object {}", false),
        ("fun call(): Int = 1 companion", false),
        ("fun call(): Int = 1\ncompanion 2", false),
        ("fun call(): Int = 1 get 2", false),
    ])
    func validatesJVMCompanionInfixWithoutAbsorbingDeclarations(source: String, accepted: Bool) throws {
        let context = makeContextFromSource(source, emit: .jvmJar, includeStdlib: false)
        try LexPhase().run(context)
        try JVMSourceValidationPhase().run(context)
        #expect(context.diagnostics.hasError == !accepted, "\(context.diagnostics.diagnostics)")
    }

    @Test
    func expectActualFactoryPreservesCompanionConstant() throws {
        try withTemporaryFiles(contents: [
            """
            expect open class Lockable()
            abstract class Factory : Lockable() {
                abstract fun dropAll()
                companion object { const val ERROR_SEPARATOR = 7 }
            }
            """,
            "actual open class Lockable actual constructor()",
        ]) { paths in
            let context = makeCompilationContext(inputs: paths, includeStdlib: false)
            try runSema(context)
            #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
            _ = try #require(context.sema)
            #expect(context.symbol("Factory.Companion.ERROR_SEPARATOR") != nil)
        }
    }
}

#if canImport(Testing)
@Suite
struct CompanionBlockParsingTests {
    @Test(arguments: [
        ("companion { fun f() = 1 }", 1, 0),
        ("companion\n{ fun f() = 1\nval value = 2 }", 1, 1),
        ("companion { fun f() = 1; fun g() = 2 }", 2, 0),
    ])
    func companionBlockMembersParseWithoutRecovery(
        body: String,
        expectedFunctions: Int,
        expectedProperties: Int
    ) {
        let parsed = parse("class C { \(body) }")

        #expect(parsed.diagnostics.diagnostics.isEmpty, "\(parsed.diagnostics.diagnostics)")
        #expect(parsed.arena.nodes.filter { $0.kind == .funDecl }.count == expectedFunctions)
        #expect(parsed.arena.nodes.filter { $0.kind == .propertyDecl }.count == expectedProperties)
    }
}

@Suite
struct CompanionObjectNameBoundaryTests {
    @Test(arguments: [
        "object Token", "class Token", "interface Token", "fun token() = 2",
        "val token = 2", "var token = 2",
    ])
    func unnamedBodylessCompanionPreservesFollowingDeclaration(declaration: String) throws {
        let parsed = parse("class Host {\n    companion object\n    \(declaration)\n}")
        let companionIndex = try #require(parsed.arena.nodes.firstIndex { $0.kind == .objectDecl })
        let companionID = NodeID(rawValue: Int32(companionIndex))
        let headerTokens = parsed.arena.children(of: companionID).compactMap { child -> TokenKind? in
            guard case let .token(id) = child else { return nil }
            return parsed.arena.token(id)?.kind
        }
        let blockIndex = try #require(parsed.arena.nodes.firstIndex { $0.kind == .block })
        let members = parsed.arena.children(of: NodeID(rawValue: Int32(blockIndex))).compactMap { child -> NodeID? in
            guard case let .node(id) = child else { return nil }
            return id
        }

        #expect(parsed.diagnostics.diagnostics.isEmpty)
        #expect(headerTokens == [.keyword(.companion), .keyword(.object)])
        #expect(members.count == 2)
        #expect(members.first == companionID)
    }

    @Test(arguments: [
        ("", ""), (" {}", ""), (" Named", "Named"), ("\nNamed", "Named"),
        ("\n`object`", "object"), ("\n`when`", "when"), ("\nget", "get"),
        ("\ncontext", "context"), ("\ndata", "data"), ("\ncompanion", "companion"),
        ("\nimport", "import"), ("\nconstructor", "constructor"),
    ])
    func companionAndNestedObjectRetainTheirASTNames(header: String, name: String) throws {
        let ctx = makeContextFromSource("class Host {\n    companion object\(header)\n    object Token\n}", includeStdlib: false)
        try runFrontend(ctx)
        let ast = try #require(ctx.ast)
        let host = try #require(firstClassDecl(named: "Host", in: ast, interner: ctx.interner))
        let companionID = try #require(host.companionObject)
        guard case let .objectDecl(companion)? = ast.arena.decl(companionID) else {
            Issue.record("Expected a companion object declaration")
            return
        }
        let tokenID = try #require(host.nestedObjects.first)
        guard case let .objectDecl(token)? = ast.arena.decl(tokenID) else {
            Issue.record("Expected a nested object declaration")
            return
        }

        #expect(ctx.diagnostics.diagnostics.isEmpty)
        #expect(ctx.interner.resolve(companion.name) == name)
        #expect(companion.modifiers.contains(.companion))
        #expect(host.nestedObjects.count == 1)
        #expect(ctx.interner.resolve(token.name) == "Token")
    }

    @Test(arguments: [
        ("companion object\nobject Token", "Companion"),
        ("companion object {}\nobject Token", "Companion"),
        ("companion object Named\nobject Token", "Named"),
        ("object Token\ncompanion object", "Companion"),
    ])
    func companionAndNestedObjectTypesResolve(members: String, name: String) throws {
        let ctx = try semaContext(from: """
        class Host { \(members) }
        fun Host.\(name).first(): Int = 1
        fun Host.Token.second(): Int = 2
        fun firstTyped(value: Host.\(name)): Int = 1
        fun secondTyped(value: Host.Token): Int = 2
        """, includeStdlib: false)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, "\(errors)")
        let sema = try #require(ctx.sema)
        #expect(sema.symbols.lookup(fqName: ["Host", name].map(ctx.interner.intern)) != nil)
        #expect(ctx.symbol("Host.Token") != nil)
    }

    @Test
    func unknownQualifiedObjectTypeIsStillRejected() throws {
        let ctx = try semaContext(from: """
        class Host { object Token }
        fun Host.Missing.identify(): Int = 1
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0025", atLeast: true)], includeStdlib: false)
        #expect(ctx.diagnostics.diagnostics.contains {
            $0.severity == .error && $0.code == "KSWIFTK-SEMA-0025" && $0.message.contains("Missing")
        })
    }

    @Test
    func originalNestedReceiverConformanceProgramResolves() throws {
        // Unmodified JetBrains/kotlin v2.3.10 fixture (Apache-2.0), commit
        // 679366a83f99851b42f64795f10ed803ff011c73, compiler/testData/codegen/box/
        // extensionFunctions/extensionFunctionWithNestedReceiver.kt.
        let ctx = try semaContext(from: """
        class A {
            class B
            companion object
            object C
            inner class D
        }

        fun A.B.foo(): Boolean {
            return true
        }

        fun A.Companion.foo(): Boolean {
            return true
        }

        fun A.C.foo(): Boolean {
            return true
        }

        fun A.D.foo(): Boolean {
            return true
        }

        fun box(): String {
            return if (A.B().foo() && A.foo() && A.C.foo() && A().D().foo()) "OK" else "fail"
        }
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }
}
#endif
