#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct PrimaryConstructorHeaderLeanTests {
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
