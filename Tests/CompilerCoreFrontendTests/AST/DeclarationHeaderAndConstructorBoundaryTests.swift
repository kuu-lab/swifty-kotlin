#if canImport(Testing)
@testable import CompilerCore
import JVMFrontend
@testable import CompilerTestSupport
import Testing

@Suite
struct EnumHeaderScanLeanTests {
    @Test
    func typedEnumHeaderScanPreservesRelativeBoundaryAndBodyFlag() throws {
        let cases: [([UInt64], Bool, Int)] = [
            ([], false, 0), ([0, 1], true, 1), ([0, 2], false, 1),
            ([0, 0], false, 2), ([0, 3, 1, 2, 4, 1], true, 5),
            ([12, 13, 1, 2, 1], true, 4), ([0, 192], false, 1),
            ([7, 1, 2, 8, 1], true, 4), ([12, 9, 1], true, 2),
            ([12, 14, 1, 2, 1], true, 4),
        ]
        for (words, bodyFound, index) in cases {
            let outcome = try #require(LeanParser.enumHeaderScan(words: words))
            #expect(outcome.bodyFound == bodyFound)
            #expect(outcome.index == index)
        }
    }

    private func parseMembers(_ source: String) -> (kinds: [SyntaxKind], diagnostics: DiagnosticEngine, interner: StringInterner) {
        let lexed = lex(source)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        let (arena, root) = parser.parseFile()
        let declarations = arena.children(of: root).compactMap { child -> NodeID? in
            guard case let .node(id) = child else { return nil }
            return id
        }
        guard let declaration = declarations.first else {
            return ([], lexed.diagnostics, lexed.interner)
        }
        let body = arena.children(of: declaration).compactMap { child -> NodeID? in
            guard case let .node(id) = child, arena.node(id).kind == .block else { return nil }
            return id
        }.first
        guard let body else {
            return ([], lexed.diagnostics, lexed.interner)
        }
        let members = arena.children(of: body).compactMap { child -> NodeID? in
            guard case let .node(id) = child else { return nil }
            return id
        }
        return (members.map { arena.node($0).kind }, lexed.diagnostics, lexed.interner)
    }

    @Test
    func plainEnumEntriesParse() throws {
        let (kinds, diagnostics, _) = parseMembers("enum class E { A, B }")
        #expect(diagnostics.diagnostics.isEmpty)
        #expect(kinds == [.enumEntry, .enumEntry])
    }

    @Test
    func delegationByObjectLiteralBodyIsNotEnumBody() throws {
        // The braces of the object literal are delegate content; the enum body follows.
        let (kinds, diagnostics, _) = parseMembers("enum class E : I by object : I {} { A, B }")
        #expect(kinds == [.enumEntry, .enumEntry])
    }

    @Test
    func delegationByWhenBraceContinuesDelegate() throws {
        let (kinds, diagnostics, _) = parseMembers("enum class E : I by when (x) { else -> obj } { A }")
        #expect(kinds == [.enumEntry])
    }

    @Test
    func bracesInsideDelegationTypeArgumentsDoNotEndHeader() throws {
        let (kinds, diagnostics, _) = parseMembers("enum class E : I<out X> { A, B }")
        #expect(diagnostics.diagnostics.isEmpty)
        #expect(kinds == [.enumEntry, .enumEntry])
    }

    @Test
    func bracesInsideLambdaArgumentDoNotEndHeader() throws {
        let (kinds, diagnostics, _) = parseMembers("enum class E : I by lazy({ obj }) { A }")
        #expect(kinds == [.enumEntry])
    }

    @Test
    func commaSeparatedSupertypesEndAtBraceBy() throws {
        // After a comma a brace is the enum body, not a delegate continuation.
        let (kinds, diagnostics, _) = parseMembers("enum class E : J, I { A }")
        #expect(diagnostics.diagnostics.isEmpty)
        #expect(kinds == [.enumEntry])
    }
}

@Suite
struct NamedDeclarationPrimaryConstructorTests {
    @Test(arguments: [
        ("object O() {}", true),
        ("object O(value: Int) {}", true),
        ("interface I() {}", false),
        ("interface I(value: Int) {}", false),
    ])
    func rejectsPrimaryConstructorParametersOnObjectsAndInterfaces(source: String, expectsObject: Bool) {
        let parsed = parse("\(source)\nfun after() = 1")

        #expect(parsed.diagnostics.diagnostics.map(\.code) == ["KSWIFTK-PARSE-0006"])
        #expect(parsed.arena.nodes.count { $0.kind == (expectsObject ? .objectDecl : .interfaceDecl) } == 1)
        #expect(parsed.arena.nodes.count { $0.kind == .funDecl } == 1)
    }

    @Test(arguments: [
        "class C() {}",
        "class C(value: Int) {}",
        "class C constructor() {}",
    ])
    func acceptsPrimaryConstructorParametersOnClasses(source: String) {
        let parsed = parse(source)

        #expect(parsed.diagnostics.diagnostics.isEmpty)
        #expect(parsed.arena.nodes.count { $0.kind == .classDecl } == 1)
    }
}

@Suite
struct PrimaryConstructorHeaderLeanTests {
    @Test(arguments: [
        ("class Box @A private @B(1) constructor(val value: Int)\nfun next() = 0", true),
        ("class C private @A constructor()", true),
        ("class C @A private @B @C constructor(val x: Int)", true),
        ("class C @A private constructor()", true),
        ("class C private constructor()", true),
        ("class C(val x: Int)", true),
        ("class Empty\nprivate @A fun next() = 0", true),
        ("class Empty\nprivate @A class Next", true),
        ("class C private @A( constructor()", false),
        ("class C @A private @B(1) constructor(val value:)", false),
        ("class C private @A constructor(,)", false),
    ])
    func validatesJVMInterleavedPrimaryConstructorHeader(source: String, accepted: Bool) throws {
        let context = makeContextFromSource(source, emit: .jvmJar, includeStdlib: false)
        try LexPhase().run(context)
        try JVMSourceValidationPhase().run(context)
        #expect(context.diagnostics.hasError == !accepted, "\(context.diagnostics.diagnostics)")
    }

    @Test
    func annotationArgumentsSplitAtTopLevelAndFoldStringConcatenation() throws {
        let (ast, context) = try buildASTModule(from: #"""
        class C @Ctor("a" + "b", xs = [1, 2], nested = Call(3, 4)) private constructor()
        """#, includeStdlib: false)
        let decl = try #require(firstClassDecl(named: "C", in: ast, interner: context.interner))

        #expect(context.diagnostics.diagnostics.isEmpty)
        #expect(decl.primaryConstructorAnnotations.map(\.arguments) == [
            [#""\u0061\u0062""#, "xs=[1,2]", "nested=Call(3,4)"],
        ])
    }
}

@Suite
struct SecondaryConstructorDelegationLeanTests {
    @Test
    func parsesNestedArgumentsAndPreservesConstructorBody() throws {
        let prefix = "class Child { constructor(x: Int = defaultValue(0)) : "
        let source = prefix + "super(first = outer(inner(1)), second = 2) { 3 } }"
        let (ast, context) = try buildASTModule(from: source, includeStdlib: false)
        let child = try #require(firstClassDecl(named: "Child", in: ast, interner: context.interner))
        let constructor = try #require(child.secondaryConstructors.first)
        let delegation = try #require(constructor.delegationCall)
        let keywordOffset = prefix.utf8.count

        #expect(context.diagnostics.diagnostics.isEmpty)
        #expect(delegation.kind == .super_)
        #expect(delegation.range.start.offset == keywordOffset)
        #expect(delegation.range.end.offset == keywordOffset + "super".utf8.count)
        #expect(delegation.args.map { $0.label.map(context.interner.resolve) } == ["first", "second"])
        let first = try #require(delegation.args.first)
        let second = try #require(delegation.args.last)
        guard case let .call(_, _, outerArguments, _) = ast.arena.expr(first.expr),
              case let .call(_, _, innerArguments, _) = ast.arena.expr(try #require(outerArguments.first).expr),
              case .intLiteral(1, _) = ast.arena.expr(try #require(innerArguments.first).expr),
              case .intLiteral(2, _) = ast.arena.expr(second.expr),
              case let .block(body, _) = constructor.body,
              case .intLiteral(3, _) = ast.arena.expr(try #require(body.first))
        else {
            Issue.record("Expected nested delegation arguments and a separate constructor body")
            return
        }
    }

    @Test(arguments: [
        (" : this()", true),
        (" : this", true),
        (" this()", true),
        (" :", false),
        ("", false),
    ])
    func parsesEmptyAndMissingDelegationTails(tail: String, hasDelegation: Bool) throws {
        let source = "class Child { constructor()\(tail) {} }"
        let (ast, context) = try buildASTModule(from: source, includeStdlib: false)
        let child = try #require(firstClassDecl(named: "Child", in: ast, interner: context.interner))
        let constructor = try #require(child.secondaryConstructors.first)

        #expect(context.diagnostics.diagnostics.isEmpty)
        if hasDelegation {
            let delegation = try #require(constructor.delegationCall)
            #expect(delegation.kind == .this)
            #expect(delegation.args.isEmpty)
        } else {
            #expect(constructor.delegationCall == nil)
        }
    }

    @Test
    func retainsParsedArgumentWhenDelegationCloseIsMissing() throws {
        let source = "class Child { constructor() : this(1"
        let (ast, context) = try buildASTModule(from: source, includeStdlib: false)
        let child = try #require(firstClassDecl(named: "Child", in: ast, interner: context.interner))
        let constructor = try #require(child.secondaryConstructors.first)
        let delegation = try #require(constructor.delegationCall)
        let argument = try #require(delegation.args.first)

        #expect(delegation.kind == .this)
        #expect(delegation.args.count == 1)
        guard case .intLiteral(1, _) = ast.arena.expr(argument.expr) else {
            Issue.record("Expected the integer argument before the missing closing parenthesis")
            return
        }
    }

    @Test
    func preservesMissingArgumentDiagnosticRange() throws {
        let prefix = "class Child { constructor() : this(1,"
        let (ast, context) = try buildASTModule(from: prefix + ", 2) {} }", includeStdlib: false)
        let child = try #require(firstClassDecl(named: "Child", in: ast, interner: context.interner))
        let constructor = try #require(child.secondaryConstructors.first)
        let delegation = try #require(constructor.delegationCall)
        let diagnostics = context.diagnostics.diagnostics
        #expect(diagnostics.map(\.code) == ["KSWIFTK-PARSE-0022"])
        #expect(diagnostics.first?.primaryRange?.start.offset == prefix.utf8.count)
        #expect(diagnostics.first?.primaryRange?.end.offset == prefix.utf8.count + 1)
        #expect(delegation.kind == .this)
        #expect(delegation.args.count == 2)
    }
}
#endif

@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct DeclarationTypeParameterWhereTests {
    @Test
    func classInterfacePropertyAndAliasKeepTypeParameterBounds() throws {
        let (ast, ctx) = try buildASTModule(from: """
        interface Root
        interface Marker
        class Box<T : Root> where T : Marker {}
        interface Host<T : Root> where T : Marker {}
        val <T : Root> T.value: T get() = this
        typealias Alias<T> = Box<T>
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        var bounds: [String: [String]] = [:]
        for file in ast.files where ctx.sourceManager.origin(of: file.fileID) == .user {
            for id in file.topLevelDecls {
                let name: InternedString
                let typeParams: [TypeParamDecl]
                switch ast.arena.decl(id) {
                case let .classDecl(decl)?:
                    name = decl.name
                    typeParams = decl.typeParams
                case let .interfaceDecl(decl)?:
                    name = decl.name
                    typeParams = decl.typeParams
                case let .propertyDecl(decl)?:
                    name = decl.name
                    typeParams = decl.typeParams
                case let .typeAliasDecl(decl)?:
                    name = decl.name
                    typeParams = decl.typeParams
                default:
                    continue
                }
                guard let parameter = typeParams.first else { continue }
                #expect(typeParams.count == 1)
                #expect(ctx.interner.resolve(parameter.name) == "T")
                bounds[ctx.interner.resolve(name)] = try parameter.upperBounds.map { bound in
                    let type = try #require(ast.arena.typeRef(bound)?.namedType)
                    let first = try #require(type.path.first)
                    return ctx.interner.resolve(first)
                }
            }
        }
        #expect(bounds["Box"] == ["Root", "Marker"])
        #expect(bounds["Host"] == ["Root", "Marker"])
        #expect(bounds["value"] == ["Root"])
        #expect(bounds["Alias"] == [])
    }
}

#if canImport(Testing)
extension ParserDeclarationHeaderTests {

    @Test
    func primaryConstructorLookaheadKeepsFollowingDeclarationSeparate() {
        let parsed = parse("""
        class Box @A private @B(1) constructor(val value: Int)
        fun next() = 0
        """)
        #expect(parsed.arena.nodes.filter { $0.kind == .classDecl }.count == 1)
        #expect(parsed.arena.nodes.filter { $0.kind == .funDecl }.count == 1)
        #expect(parsed.diagnostics.diagnostics.isEmpty)
    }
}

extension ParserDeclarationHeaderTests {
    @Test
    func valueParameterPrefixContracts() {
        let cases: [(source: String, end: TokenKind)] = [
            ("@param: pkg.A<T>((1)) private val suspend: T )", .eof),
            ("@A private: T )", .eof),
            ("@A var `when`: T )", .eof),
            ("@param: ( T )", .symbol(.at)),
            ("@ ( T )", .symbol(.at)),
            ("@A( T\nfun next() {}", .symbol(.at)),
            ("@A<T", .symbol(.at)),
            ("@A . : T )", .symbol(.at)),
        ]
        for fixture in cases {
            let lexed = lex("(\n" + fixture.source)
            let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
            _ = parser.parseBalancedGroup(opening: .lParen, closing: .rParen, allowsValueParameters: true)
            #expect(parser.stream.peek().kind == fixture.end, "\(fixture.source)")
            if fixture.end == .eof {
                #expect(parser.diagnostics.diagnostics.isEmpty)
            } else {
                #expect(parser.stream.index == 1)
                #expect(parser.diagnostics.diagnostics.map(\.code) == ["KSWIFTK-PARSE-0004"])
                #expect(parser.diagnostics.diagnostics.first?.primaryRange == lexed.tokens[1].range)
            }
        }
    }

    @Test
    func valueParameterPrefixBudgetContracts() {
        let limit = KotlinParser.declarationLookaheadWorkLimit
        let lastDot = 3 + 2 * (limit - 1)
        let cases: [(dots: Int, suffix: String, budgetIndex: Int?, closes: Bool)] = [
            (limit - 2, " p: T )", nil, true),
            (limit - 1, "( (1) ) p: T )", lastDot + 5, false),
            (limit, " p: T )", lastDot, false),
            (limit - 1, "( T\nfun next() {}", nil, false),
        ]
        for fixture in cases {
            let source = "(\n@A" + String(repeating: " . X", count: fixture.dots) + fixture.suffix
            let lexed = lex(source)
            let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
            _ = parser.parseBalancedGroup(opening: .lParen, closing: .rParen, allowsValueParameters: true)
            if fixture.closes {
                #expect(parser.stream.atEOF())
                #expect(parser.diagnostics.diagnostics.isEmpty)
            } else {
                #expect(parser.stream.index == 1)
                let codes = parser.diagnostics.diagnostics.map(\.code)
                if let index = fixture.budgetIndex {
                    #expect(codes == ["KSWIFTK-PARSE-0007", "KSWIFTK-PARSE-0004"])
                    #expect(parser.diagnostics.diagnostics.first?.primaryRange == lexed.tokens[index].range)
                } else {
                    #expect(codes == ["KSWIFTK-PARSE-0004"])
                }
                #expect(parser.diagnostics.diagnostics.last?.primaryRange == lexed.tokens[1].range)
            }
        }
    }
}
#endif
