import Foundation
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct BareAccessorParsingTests {
    @Test(arguments: [
        ("class C { var x = 1\n    get\n}", "member getter"),
        ("class C { var x = 1\n    set\n}", "member setter"),
        ("var top = 1\n    get", "top-level getter"),
        ("var top = 1\n    set", "top-level setter"),
        ("class C { val x = 1\n    set\n}", "val member setter"),
        ("interface I { val x: Int\n    get }", "interface getter"),
        ("class C { var x = 1; get }", "same-line semicolon getter"),
        ("class C { var x = 1; set }", "same-line semicolon setter"),
        ("class C { var x = 1\n    private get\n}", "prefixed getter"),
        ("class C { var x = 1\n    get() = x\n}", "bodied getter"),
    ])
    func bareAccessorAttachesToProperty(source: String, caseLabel: String) {
        let parsed = parse(source)
        #expect(
            parsed.arena.nodes.contains { $0.kind == .propertyAccessor },
            "\(caseLabel): expected a .propertyAccessor node"
        )
    }

    @Test(arguments: [
        ("fun f() { var x = 1\n    get\n}", "local getter"),
        ("fun f() { var x = 1\n    set\n}", "local setter"),
        ("fun f() { val x = 1\n    get\n}", "local getter on val"),
        ("class C { var x = 1;\n    get\n}", "semicolon then newline getter"),
        ("class C { var x = 1;\n    private get\n}", "semicolon then newline prefixed getter"),
        ("class C { var x = 1;\n    get() = x\n}", "semicolon then newline bodied getter"),
        ("class C { var x = get();\n    set\n}", "initializer call then setter"),
        ("class C { var x = get() {};\n    set\n}", "trailing lambda initializer then setter"),
        ("class C { var x = this.get();\n    set\n}", "member call initializer then setter"),
    ])
    func nextLineExpressionIsNotAbsorbed(source: String, caseLabel: String) {
        let parsed = parse(source)
        #expect(
            parsed.arena.nodes.allSatisfy { $0.kind != .propertyAccessor },
            "\(caseLabel): expected no .propertyAccessor node"
        )
    }

    @Test(arguments: [
        ("class C { var x = 1\n    get;\n    set\n}", 1, "bare getter semicolon then setter"),
        ("class C { var x = 1\n    get; set\n}", 1, "bare getter semicolon setter same line"),
        ("class C { var x = 1\n    get() = 1;\n    set\n}", 2, "bodied getter semicolon then bare setter"),
        ("class C { var x = 1\n    private get;\n    set\n}", 2, "prefixed getter semicolon then setter"),
        ("class C { var x: Int get() = x;\n    set(v) {}\n}", 1, "inline tail header keeps absorbing"),
        ("class C { var x = 1\n    get\n    set\n}", 2, "bare getter then bare setter"),
    ])
    func semicolonBoundaryAfterAccessor(source: String, expected: Int, caseLabel: String) {
        let parsed = parse(source)
        #expect(
            parsed.arena.nodes.count { $0.kind == .propertyAccessor } == expected,
            "\(caseLabel): expected \(expected) .propertyAccessor node(s)"
        )
    }

    @Test(arguments: [
        ("var x = 1\nget; |set", ["get;"], []),
        ("var x = 1\nset;\n|get", ["set;"], []),
        ("var x = 1\nget\nset\n|val next = 2", ["get", "set"], []),
        ("var x = 1\nprivate get;\nset\n|val next = 2", ["private get;", "set"], []),
        ("var x = 1\n@A get;\nset\n|val next = 2", ["@A get;", "set"], []),
        ("var x: Int\nget() = 1;\nset\n|val next = 2", ["get() = 1;", "set"], []),
        ("var x: Int\nset(v) {}\nget\n|val next = 2", ["set(v) {}", "get"], []),
        ("var x? = 1\nget; |set", ["get;"], ["KSWIFTK-PARSE-0019"]),
    ] as [(String, [String], [String])])
    func propertyAccessorStoppingPosition(
        markedSource: String, expectedAccessors: [String], expectedDiagnosticCodes: [String]
    ) throws {
        let marker = try #require(markedSource.firstIndex(of: "|"))
        let stop = markedSource[..<marker].utf8.count
        var source = markedSource
        source.remove(at: marker)
        let lexed = lex(source)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        let property = parser.parsePropertyDeclaration()
        #expect(parser.arena.node(property).kind == .propertyDecl)
        let accessors = parser.arena.children(of: property).compactMap { child -> String? in
            guard case let .node(id) = child else { return nil }
            let node = parser.arena.node(id)
            guard node.kind == .propertyAccessor else { return nil }
            let bytes = source.utf8
            let start = bytes.index(bytes.startIndex, offsetBy: node.range.start.offset)
            let end = bytes.index(bytes.startIndex, offsetBy: node.range.end.offset)
            return String(decoding: bytes[start..<end], as: UTF8.self)
        }
        #expect(accessors == expectedAccessors)
        #expect(parser.stream.peek().range.start.offset == stop)
        #expect(lexed.diagnostics.diagnostics.map(\.code) == expectedDiagnosticCodes)
    }

    @Test(arguments: [
        ("var x: set", nil),
        ("var x: set;", nil),
        ("var x: inline set", nil),
        ("var x: Int set", 4),
        ("var x: Int set;", 4),
        ("var x: () -> Int set", 7),
        ("var x: set set", 4),
        ("var x: Int = 1 set", nil),
        ("var x set", nil),
    ] as [(String, Int?)])
    func inlineBareSetterRequiresAnInterveningTypeToken(source: String, expectedIndex: Int?) {
        let lexed = lex(source)
        let phase = BuildASTPhase(diagnostics: lexed.diagnostics)
        #expect(phase.inlineAccessorStartIndex(in: Array(lexed.tokens.dropLast())) == expectedIndex)
    }

    @Test
    func bareGetterDeclAnchorsAtAccessorKeyword() throws {
        let source = """
        open class B { open var w: Int = 0 }
        class C : B() {
            protected override var w: Int = 1
                get
        }
        """
        let (ast, context) = try buildASTModule(from: source, includeStdlib: false)
        let property = try #require(memberProperty(named: "w", ofClass: "C", in: ast, interner: context.interner))
        let getter = try #require(property.getter)
        #expect(getter.body == .unit)
        let keyword = try #require(source.range(of: "get"))
        let start = source.utf8.distance(from: source.utf8.startIndex, to: keyword.lowerBound)
        #expect(getter.range.start.offset == start)
        #expect(getter.range.end.offset == start + 3)
    }

    @Test
    func bareSetterDeclAnchorsAtAccessorKeyword() throws {
        let source = """
        class C {
            var x = 1
                set
        }
        """
        let (ast, context) = try buildASTModule(from: source, includeStdlib: false)
        let property = try #require(memberProperty(named: "x", ofClass: "C", in: ast, interner: context.interner))
        let setter = try #require(property.setter)
        #expect(setter.body == .unit)
        let keyword = try #require(source.range(of: "set"))
        let start = source.utf8.distance(from: source.utf8.startIndex, to: keyword.lowerBound)
        #expect(setter.range.start.offset == start)
        #expect(setter.range.end.offset == start + 3)
    }
}

@Suite
struct BodylessAnnotatedAccessorTests {
    @Test(arguments: [
        "fun make() = object { var size = 1\n private set }",
        "enum class Probe { ENTRY { var size = 1\n private set } }",
    ])
    func visibilitySetterRemainsInAnonymousMemberBody(source: String) {
        let parsed = parse(source)
        #expect(!parsed.diagnostics.hasError, "\(parsed.diagnostics.diagnostics)")
        #expect(parsed.arena.nodes.count { $0.kind == .propertyAccessor } == 1)
    }

    @Test(arguments: [("get", ""), ("get", "() = 1"), ("set", ""), ("set", "(value) {}")])
    func accessorKeywordAnnotationNameIsNotAnAccessor(name: String, body: String) throws {
        let (ast, context) = try buildASTModule(from: """
        annotation class `\(name)`
        class Probe {
            var size = 1
                @`\(name)` \(name)\(body)
        }
        """, includeStdlib: false)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let property = try #require(memberProperty(named: "size", ofClass: "Probe", in: ast, interner: context.interner))
        let accessor = try #require(name == "get" ? property.getter : property.setter)
        #expect(accessor.annotations.map(\.name) == [name])
        #expect((accessor.body == .unit) == body.isEmpty)
    }

    @Test(arguments: ["get", "set"])
    func annotatedDefaultAccessorStaysOnExpectProperty(accessor: String) throws {
        let (ast, context) = try buildASTModule(from: """
        expect open class Probe {
            var size: Int
                @JvmName("accessSize")
                \(accessor)
            fun after()
        }
        """, includeStdlib: false)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let property = try #require(memberProperty(named: "size", ofClass: "Probe", in: ast, interner: context.interner))
        let parsedAccessor = try #require(accessor == "get" ? property.getter : property.setter)
        #expect(parsedAccessor.body == .unit)
        #expect(parsedAccessor.annotations.map(\.name) == ["JvmName"])
        #expect(firstFunDecl(named: "after", in: ast, interner: context.interner) != nil)
    }

    @Test
    func annotatedGetterAndSetterKeepTheirOwnAnnotations() throws {
        let (ast, context) = try buildASTModule(from: """
        expect class Probe {
            var size: Int
                @JvmName("readSize") get
                @JvmName("writeSize") set
        }
        """, includeStdlib: false)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let property = try #require(memberProperty(named: "size", ofClass: "Probe", in: ast, interner: context.interner))
        #expect(property.getter?.body == .unit)
        #expect(property.setter?.body == .unit)
        #expect(property.getter?.annotations.first?.arguments.first == "\"readSize\"")
        #expect(property.setter?.annotations.first?.arguments.first == "\"writeSize\"")
    }

    @Test
    func followingAnnotatedDeclarationIsNotAnAccessor() throws {
        let (ast, context) = try buildASTModule(from: """
        class Probe {
            val size = 1
            @Marker fun after() {}
        }
        """, includeStdlib: false)
        #expect(!context.diagnostics.hasError)
        let property = try #require(memberProperty(named: "size", ofClass: "Probe", in: ast, interner: context.interner))
        #expect(property.getter == nil)
        #expect(property.setter == nil)
        let after = try #require(firstFunDecl(named: "after", in: ast, interner: context.interner))
        #expect(after.annotations.map(\.name) == ["Marker"])
    }

    @Test(arguments: ["get", "set"])
    func followingAccessorNamedCallIsNotAbsorbed(name: String) {
        let parsed = parse("fun main() { val value = 1\n\(name)() }")
        #expect(!parsed.diagnostics.hasError)
        #expect(parsed.arena.nodes.count { $0.kind == .propertyAccessor } == 0)
        #expect(parsed.arena.nodes.count { $0.kind == .callExpr } == 1)
    }

    @Test(arguments: ["get", "set"], ["", "@Suppress(\"x\") "])
    func followingAccessorNamedReferenceRemainsLambdaResult(name: String, prefix: String) throws {
        let (ast, context) = try buildASTModule(from: """
        fun result(\(name): Int): Int = run {
            val unused = 0
            \(prefix)\(name)
        }
        """, includeStdlib: false)
        #expect(!context.diagnostics.hasError)
        #expect(ast.arena.exprs.contains { expression in
            guard case let .nameRef(reference, _) = expression else { return false }
            return context.interner.resolve(reference) == name
        })
    }

    @Test
    func annotatedExpectGetterLinksToActualProperty() throws {
        let sources = [
            """
            package kotlin.jvm
            annotation class JvmName(val name: String)
            """,
            """
            package repro
            import kotlin.jvm.JvmName
            expect open class Probe {
                val size: Int
                    @JvmName("size")
                    get
            }
            """,
            """
            package repro
            import kotlin.jvm.JvmName
            actual open class Probe {
                actual val size: Int
                    @JvmName("size")
                    get() = 0
            }
            """,
        ]
        let paths = sources.indices.map { "/virtual/accessor-\($0).kt" }
        let context = makeCompilationContext(inputs: paths, includeStdlib: false)
        for (path, source) in zip(paths, sources) {
            _ = context.sourceManager.addFile(path: path, contents: Data(source.utf8))
        }
        try runSema(context)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let sema = try #require(context.sema)
        let names = ["repro", "Probe", "size"].map(context.interner.intern)
        let properties = sema.symbols.lookupAll(fqName: names).compactMap { sema.symbols.symbol($0) }
        let expected = try #require(properties.first { $0.flags.contains(.expectDeclaration) })
        let actual = try #require(properties.first { $0.flags.contains(.actualDeclaration) })
        #expect(sema.symbols.actualSymbol(for: expected.id) == actual.id)
    }
}

#if canImport(Testing)
@Suite
struct MisplacedAccessorModifierParsingTests {
    @Test(arguments: [
        "class C { private set var x = 1 }",
        "class C { private get var x = 1 }",
        "class C { internal set val x = 1 }",
        "class C { protected set var x = 1 }",
        "private set var x = 1",
    ])
    func rejectsGetSetAfterModifierPrefix(_ source: String) throws {
        let (_, context) = try buildASTModule(from: source, includeStdlib: false)
        let diagnostics = context.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-PARSE-0002" && $0.message == "Expecting member declaration."
        }

        #expect(diagnostics.count >= 1)
        #expect(diagnostics.first?.severity == .error)
    }

    @Test
    func trailingAccessorAfterPropertyStaysValid() throws {
        let source = """
        class C {
            var x = 1
                private set
        }
        """
        let (_, context) = try buildASTModule(from: source, includeStdlib: false)

        assertNoDiagnostic("KSWIFTK-PARSE-0002", in: context)
        #expect(!context.diagnostics.hasError)
    }

    @Test
    func customGetSetAccessorsStayValid() throws {
        let source = """
        class C {
            var x = 1
                get() = 2
                set(v) { field = v }
        }
        """
        let (_, context) = try buildASTModule(from: source, includeStdlib: false)

        assertNoDiagnostic("KSWIFTK-PARSE-0002", in: context)
        #expect(!context.diagnostics.hasError)
    }

    @Test(arguments: [
        "val set = 1",
        "var get = 2",
        "class C { private val set = 1 }",
        "class C { var get = 2 }",
        "fun set() {}",
    ])
    func getSetAsDeclarationNameStaysValid(_ source: String) throws {
        let (_, context) = try buildASTModule(from: source, includeStdlib: false)

        assertNoDiagnostic("KSWIFTK-PARSE-0002", in: context)
    }
}

extension PropertyAccessorParsingTests {
    @Test(arguments: ["get(1) { 2 }", "this.get() { 2 }", "peer?.get() { 2 }"], [" ", "; "])
    func inlineGetterRetainsTrailingLambdaOnGetCall(expression: String, separator: String) throws {
        let (ast, ctx) = try buildASTModule(from: """
        class C {
            val peer: C? = null
            fun get(block: () -> Int): Int = block()
            fun get(value: Int, block: () -> Int): Int = value + block()
            var value: Int? get() = \(expression)\(separator)set(v) {}
        }
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let property = try #require(memberProperty(named: "value", ofClass: "C", in: ast, interner: ctx.interner))
        guard case let .expr(id, _) = property.getter?.body else {
            Issue.record("Expected an expression getter")
            return
        }
        let arguments: [CallArgument]
        switch ast.arena.expr(id) {
        case let .call(_, _, args, _), let .memberCall(_, _, _, args, _), let .safeMemberCall(_, _, _, args, _):
            arguments = args
        default:
            Issue.record("Expected the getter body to retain the call")
            return
        }
        let lambda = try #require(arguments.last)
        guard case .lambdaLiteral = ast.arena.expr(lambda.expr) else {
            Issue.record("Expected the trailing lambda to belong to the call")
            return
        }
        guard case .block = property.setter?.body else {
            Issue.record("Expected a separate setter block")
            return
        }
    }

    @Test
    func getterDeclarationRejectsParameters() throws {
        let (_, ctx) = try buildASTModule(from: """
        class C {
            val value: Int get(unused: Int): Int = 1
        }
        """, includeStdlib: false)
        #expect(ctx.diagnosticsWithCode("KSWIFTK-PARSE-0031", severity: .error).count == 1)
    }

    @Test(arguments: ["= 1", "{ return 1 }"], [" ", "; "])
    func inlineSetterEndsAtGetterWithExplicitReturnType(getterBody: String, separator: String) throws {
        let (ast, ctx) = try buildASTModule(from: """
        class C {
            fun set(v: Int) {}
            var value: Int set(v) = this.set(v)\(separator)get(): Int \(getterBody)
        }
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let property = try #require(memberProperty(named: "value", ofClass: "C", in: ast, interner: ctx.interner))
        guard case let .expr(id, _) = property.setter?.body,
              case let .memberCall(_, callee, _, args, _) = ast.arena.expr(id)
        else {
            Issue.record("Expected the setter body to retain the call")
            return
        }
        #expect(ctx.interner.resolve(callee) == "set")
        #expect(args.count == 1)
        let getter = try #require(property.getter)
        let returnType = try #require(getter.returnType.flatMap { ast.arena.typeRef($0) })
        guard case let .named(path, _, _) = returnType else {
            Issue.record("Expected the explicit getter return type")
            return
        }
        #expect(path.map(ctx.interner.resolve) == ["Int"])
        switch (getterBody.first, getter.body) {
        case ("=", .expr), ("{", .block): break
        default: Issue.record("Expected the getter's own body")
        }
    }
}

extension PropertyAccessorParsingTests {
    @Test
    func bareDefaultSetterDoesNotConsumeLateinitPropertyType() throws {
        let (ast, ctx) = try buildASTModule(from: """
        class Holder {
            lateinit var instance: Holder set
        }
        """, includeStdlib: false)

        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let property = try #require(memberProperty(named: "instance", ofClass: "Holder", in: ast, interner: ctx.interner))
        let typeRef = try #require(property.type.flatMap { ast.arena.typeRef($0) })
        guard case let .named(path, _, nullable) = typeRef else {
            Issue.record("The property's explicit Holder type must remain intact")
            return
        }
        #expect(path.map(ctx.interner.resolve) == ["Holder"])
        #expect(!nullable)
        #expect(property.modifiers.contains(.lateinit))
        #expect(property.setter?.kind == .setter)
        #expect(property.setter?.visibility == nil)
        #expect(property.setter?.parameterName == nil)
        #expect(property.setter?.body == .unit)
    }

    @Test
    func bareDefaultSetterKeepsPrimitiveLateinitType() throws {
        let (ast, ctx) = try buildASTModule(from: """
        class Holder {
            lateinit var number: Int set
        }
        """, includeStdlib: false)

        let property = try #require(memberProperty(named: "number", ofClass: "Holder", in: ast, interner: ctx.interner))
        let typeRef = try #require(property.type.flatMap { ast.arena.typeRef($0) })
        guard case let .named(path, _, nullable) = typeRef else {
            Issue.record("The property's explicit Int type must remain intact")
            return
        }
        #expect(path.map(ctx.interner.resolve) == ["Int"])
        #expect(!nullable)
    }
}
#endif
