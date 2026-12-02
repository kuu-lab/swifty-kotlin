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

    @Test
    func bareAccessorChildClassification() {
        let lexed = lex("get set ; private @ `get`")
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        let children = lexed.tokens.map { SyntaxChild.token(parser.arena.appendToken($0)) }
        let body = parser.arena.appendNode(kind: .block, range: parser.invalidRange, [])
        let invalidToken = SyntaxChild.token(TokenID(rawValue: -1))
        let bare = Array(children.prefix(3))

        #expect(LeanParser.isBarePropertyAccessor(parser, children: []))
        #expect(LeanParser.isBarePropertyAccessor(parser, children: bare))
        for child in Array(children.dropFirst(3)) + [.node(body), invalidToken] {
            #expect(!LeanParser.isBarePropertyAccessor(parser, children: [bare[0], child, bare[2]]))
        }
        #expect(parser.stream.index == 0)
        #expect(lexed.diagnostics.diagnostics.isEmpty)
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
