@testable import CompilerCore
import Testing
@testable import CompilerTestSupport
import Foundation

@Suite
struct PrimaryConstructorVisibilityTests {
    @Test
    func constructorPropertyModifiersRoundTripAndDecodeOlderAST() throws {
        let parameter = ValueParamDecl(
            name: InternedString(rawValue: 1), type: nil, isProperty: true,
            propertyVisibilityModifiers: [.private]
        )
        let data = try JSONEncoder().encode(parameter)
        #expect(try JSONDecoder().decode(ValueParamDecl.self, from: data) == parameter)
        var object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object.removeValue(forKey: "propertyVisibilityModifiers")
        let legacy = try JSONSerialization.data(withJSONObject: object)
        let decoded = try JSONDecoder().decode(ValueParamDecl.self, from: legacy)
        #expect(decoded.propertyVisibilityModifiers == nil)
        #expect(decoded.isProperty)
    }

    @Test
    func privateConstructorPropertyAllowsContravariantParameter() throws {
        let ctx = try semaContext(from: ["class Sink<in T>(private val value: T)"], includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test(arguments: ["private", "protected"])
    func constructorPropertyIsNotAccessibleOutsideOwner(visibility: String) throws {
        let source = """
        open class Owner(\(visibility) val value: Int)
        fun reveal(owner: Owner): Int = owner.value
        """
        let ctx = try semaContext(from: [source], expecting: [.error(atLeast: true)], includeStdlib: false)
        #expect(ctx.diagnostics.hasError)
        let expectedCode = visibility == "private" ? "KSWIFTK-SEMA-0040" : "KSWIFTK-SEMA-0041"
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == expectedCode })
    }
}

#if canImport(Testing)
@Suite
struct PrimaryConstructorDefaultExpressionTests {
    @Test(arguments: [
        ("fun(): Int { return 7 }", "anonymousFunction"),
        ("object {}", "object"),
        ("object : Any() {}", "object"),
        ("{ 7 }", "lambda"),
    ])
    func multilineDefaultPreservesConstructorAndFollowingDeclarations(expression: String, expectedKind: String) throws {
        let source = """
        class Target constructor(val value: Any =
            \(expression))
        fun after() = 1
        fun main() { println(7) }
        """
        let parsed = parse(source)
        #expect(parsed.diagnostics.diagnostics.isEmpty)
        #expect(parsed.arena.node(parsed.root).kind == .kotlinFile)
        let declarations = parsed.arena.children(of: parsed.root).compactMap { child -> SyntaxNode? in
            guard case let .node(id) = child else { return nil }
            return parsed.arena.node(id)
        }
        #expect(declarations.map(\.kind) == [.classDecl, .funDecl, .funDecl])
        #expect(declarations.first?.range.end.offset == "class Target constructor(val value: Any =\n    \(expression))".utf8.count)

        let (ast, ctx) = try buildASTModule(from: source, includeStdlib: false)
        #expect(ctx.diagnostics.diagnostics.isEmpty)
        let target = try #require(firstClassDecl(named: "Target", in: ast, interner: ctx.interner))
        let parameter = try #require(target.primaryConstructorParams.first)
        #expect(target.primaryConstructorParams.count == 1)
        #expect(ctx.interner.resolve(parameter.name) == "value")
        #expect(parameter.hasDefaultValue)
        let value = try #require(parameter.defaultValue)
        switch ast.arena.expr(value) {
        case .lambdaLiteral:
            #expect(expectedKind == "lambda")
        case let .blockExpr(statements, trailingExpr, _):
            #expect(expectedKind == "anonymousFunction")
            #expect(statements.count == 1)
            let callable = try #require(trailingExpr)
            guard case .callableRef = ast.arena.expr(callable) else {
                Issue.record("Expected an anonymous function callable reference")
                return
            }
        case .objectLiteral:
            #expect(expectedKind == "object")
        default:
            Issue.record("Expected a function or object default expression")
        }
        _ = try #require(firstFunDecl(named: "after", in: ast, interner: ctx.interner))
        _ = try #require(firstFunDecl(named: "main", in: ast, interner: ctx.interner))
    }

    @Test
    func multilineParameterPrefixesAfterAnonymousDefaultRemainInConstructor() throws {
        let (ast, ctx) = try buildASTModule(from: """
        class Target private constructor(
            val callback: () -> Int =
                fun(): Int { return 7 },
            @Suppress("unused")
            private
            val value: Any =
                object {},
            @Suppress("unused")
            public val tail: Int = 3,
        )
        fun after() = 1
        """, includeStdlib: false)
        #expect(ctx.diagnostics.diagnostics.isEmpty)
        let target = try #require(firstClassDecl(named: "Target", in: ast, interner: ctx.interner))
        #expect(target.primaryConstructorParams.map { ctx.interner.resolve($0.name) } == ["callback", "value", "tail"])
        try #require(target.primaryConstructorParams.count == 3)
        #expect(target.primaryConstructorParams.allSatisfy { $0.defaultValue != nil })
        #expect(target.primaryConstructorParams[1].annotations.map(\.name) == ["Suppress"])
        #expect(target.primaryConstructorParams[1].propertyVisibilityModifiers == [.private])
        _ = try #require(firstFunDecl(named: "after", in: ast, interner: ctx.interner))
    }

    @Test(arguments: ["", " =", " = 7", " =\nfun(): Int { return 7 }", " =\nobject {}", " = { 7 }"])
    func missingClosingParenthesisRecoversRealDeclarations(defaultValue: String) {
        let parsed = parse("""
        class Target constructor(val value: Any\(defaultValue)
        fun after() = 1
        class Following
        object Named {}
        """)
        #expect(parsed.diagnostics.diagnostics.map(\.code) == ["KSWIFTK-PARSE-0004"])
        let kinds = parsed.arena.children(of: parsed.root).compactMap { child -> SyntaxKind? in
            guard case let .node(id) = child else { return nil }
            return parsed.arena.node(id).kind
        }
        #expect(kinds == [.classDecl, .funDecl, .classDecl, .objectDecl])
    }

    enum ExpectedFollowingDeclaration: Sendable {
        case function, classDeclaration, object

        var syntaxKind: SyntaxKind {
            switch self {
            case .function: .funDecl
            case .classDeclaration: .classDecl
            case .object: .objectDecl
            }
        }
    }

    @Test(arguments: [
        ("fun after() = 1", ExpectedFollowingDeclaration.function),
        ("class Following", .classDeclaration),
        ("object Named {}", .object),
    ])
    func missingDefaultExpressionDoesNotAbsorbNamedDeclaration(declaration: String, expectedKind: ExpectedFollowingDeclaration) {
        let parsed = parse("class Target constructor(val value: Any =\n\(declaration)")
        #expect(parsed.diagnostics.diagnostics.map(\.code) == ["KSWIFTK-PARSE-0004"])
        let declarations = parsed.arena.children(of: parsed.root).compactMap { child -> SyntaxNode? in
            guard case let .node(id) = child else { return nil }
            return parsed.arena.node(id)
        }
        #expect(declarations.count == 2)
        #expect(declarations.first?.kind == .classDecl)
        #expect(declarations.last?.kind == expectedKind.syntaxKind)
        #expect(declarations.last?.range.start.offset == "class Target constructor(val value: Any =\n".utf8.count)
    }

    @Test(arguments: ["fun(): Int { return 7 }", "object {}"])
    func secondaryConstructorRetainsAnonymousDefault(expression: String) {
        let parsed = parse("""
        class Target {
            constructor(value: Any =
                \(expression)) {}
            fun member() = 1
        }
        fun after() = 2
        """)
        #expect(parsed.diagnostics.diagnostics.isEmpty)
        #expect(parsed.arena.node(parsed.root).kind == .kotlinFile)
        #expect(parsed.arena.nodes.count { $0.kind == .constructorDecl } == 1)
        #expect(parsed.arena.nodes.count { $0.kind == .funDecl } == 2)
        #expect(parsed.arena.nodes.count { $0.kind == .objectDecl } == 0)
    }

    @Test(arguments: ["fun(): Int { return 7 }", "object {}"])
    func secondaryConstructorRecoversAfterDefaultWithMissingParenthesis(expression: String) {
        let parsed = parse("""
        class Target {
            constructor(value: Any =
                \(expression)
            fun member() = 1
        }
        fun after() = 2
        """)
        #expect(parsed.diagnostics.diagnostics.map(\.code) == ["KSWIFTK-PARSE-0004"])
        #expect(parsed.arena.nodes.count { $0.kind == .constructorDecl } == 1)
        #expect(parsed.arena.nodes.count { $0.kind == .funDecl } == 2)
    }
}

@Suite
struct PrimaryConstructorNewlineSupertypeTests {
    @Test(arguments: [
        "class ParseException(val value: Int) : Exception(\"parse\")",
        "class ParseException(val value: Int)\n    : Exception(\"parse\")",
        "class ParseException constructor(val value: Int)\n    : Exception(\"parse\")",
        "class ParseException(@Suppress(\"CanBeParameter\") public val value: Int)\n    : Exception(\"parse\")",
        "class ParseException(\n    @Suppress(\"CanBeParameter\")\n    public val value: Int,\n)\n    : Exception(\"parse\")",
    ])
    func exceptionHeaderPreservesConstructorAndSupertype(header: String) throws {
        let source = """
        \(header)
        class Following
        fun after() = 1
        """
        let (ast, ctx) = try buildASTModule(from: source, includeStdlib: false)
        #expect(ctx.diagnostics.diagnostics.isEmpty)
        let exception = try #require(firstClassDecl(named: "ParseException", in: ast, interner: ctx.interner))
        #expect(exception.primaryConstructorParams.map { ctx.interner.resolve($0.name) } == ["value"])
        #expect(exception.hasPrimaryConstructorSyntax)
        #expect(try supertypeNames(exception.superTypeEntries.map(\.typeRef), ast: ast, ctx: ctx) == ["Exception"])
        #expect(exception.superTypeEntries.first?.constructorArgs.count == 1)
        let following = try #require(firstClassDecl(named: "Following", in: ast, interner: ctx.interner))
        #expect(exception.range.end.offset <= following.range.start.offset)
        #expect(following.superTypeEntries.isEmpty)
        #expect(ast.arena.declarations().compactMap { decl -> String? in
            guard case let .funDecl(function) = decl else { return nil }
            return ctx.interner.resolve(function.name)
        } == ["after"])
    }

    @Test(arguments: ["()", "<T>(val value: T)", ""])
    func classHeaderRetainsMultipleSupertypesAndBody(constructor: String) throws {
        let (ast, ctx) = try buildASTModule(from: """
        interface First
        interface Second
        class Target\(constructor)
            : First,
              Second {
            fun member() = 1
        }
        fun after() = 2
        """, includeStdlib: false)
        #expect(ctx.diagnostics.diagnostics.isEmpty)
        let target = try #require(firstClassDecl(named: "Target", in: ast, interner: ctx.interner))
        #expect(try supertypeNames(target.superTypeEntries.map(\.typeRef), ast: ast, ctx: ctx) == ["First", "Second"])
        #expect(target.memberFunctions.count == 1)
    }

    @Test
    func interfaceHeaderRetainsMultipleSupertypesAcrossNewlines() throws {
        let (ast, ctx) = try buildASTModule(from: """
        interface First
        interface Second
        interface Combined
            : First,
              Second
        class Following()
        fun after() = 1
        """, includeStdlib: false)
        #expect(ctx.diagnostics.diagnostics.isEmpty)
        let combined = try #require(ast.arena.declarations().compactMap { decl -> InterfaceDecl? in
            guard case let .interfaceDecl(iface) = decl,
                  ctx.interner.resolve(iface.name) == "Combined" else { return nil }
            return iface
        }.first)
        #expect(try supertypeNames(combined.superTypes, ast: ast, ctx: ctx) == ["First", "Second"])
        _ = try #require(firstClassDecl(named: "Following", in: ast, interner: ctx.interner))
    }

    @Test(arguments: ["", "\n    : First", "\n    : First {}"])
    func constructorHeaderDoesNotAbsorbFollowingDeclarations(tail: String) {
        let parsed = parse("""
        class Target(val value: Int)\(tail)
        @Suppress("unused")
        class Following(val other: Int)
        fun after() = 1
        """)
        #expect(parsed.diagnostics.diagnostics.isEmpty)
        let declarations = parsed.arena.children(of: parsed.root).compactMap { child -> SyntaxNode? in
            guard case let .node(id) = child else { return nil }
            return parsed.arena.node(id)
        }
        #expect(declarations.map(\.kind) == [.classDecl, .classDecl, .funDecl])
        #expect(parsed.arena.node(parsed.root).kind == .kotlinFile)
        if declarations.count == 3 {
            #expect(declarations[0].range.end.offset <= declarations[1].range.start.offset)
            #expect(declarations[1].range.end.offset <= declarations[2].range.start.offset)
        }
    }

    @Test(arguments: ["println(7)", "val result = 7\nprintln(result)"])
    func implicitConstructorDoesNotAbsorbFollowingScriptStatements(statement: String) {
        let parsed = parse("class Target(val value: Int)\n\(statement)")
        #expect(parsed.diagnostics.diagnostics.isEmpty)
        #expect(parsed.arena.node(parsed.root).kind == .script)
        let declarations = parsed.arena.children(of: parsed.root).compactMap { child -> SyntaxNode? in
            guard case let .node(id) = child else { return nil }
            return parsed.arena.node(id)
        }
        #expect(declarations.first?.kind == .classDecl)
        #expect(declarations.first?.range.end.offset == "class Target(val value: Int)".utf8.count)
        #expect(declarations.count >= 2)
    }

    @Test(arguments: ["fun(): Int { return 7 }", "object {}"])
    func implicitConstructorRetainsDeclarationLikeDefaultExpressions(expression: String) throws {
        let (ast, ctx) = try buildASTModule(from: """
        class Target(val value: Any =
            \(expression))
        fun after() = 1
        """, includeStdlib: false)
        #expect(ctx.diagnostics.diagnostics.isEmpty)
        let target = try #require(firstClassDecl(named: "Target", in: ast, interner: ctx.interner))
        #expect(target.primaryConstructorParams.count == 1)
        #expect(target.primaryConstructorParams.first?.defaultValue != nil)
        _ = try #require(firstFunDecl(named: "after", in: ast, interner: ctx.interner))
    }

    @Test
    func annotatedExceptionAcceptsThrowWithExtensionReceiver() throws {
        let ctx = try semaContext(from: ["""
        abstract class ErrorResult
        public class ParseException(@Suppress("CanBeParameter") public val errorResult: ErrorResult)
            : Exception("Could not parse input: $errorResult")
        fun ErrorResult.toParsedOrThrow(): Nothing = throw ParseException(this)
        """], includeStdlib: true)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }.map { "\($0.code): \($0.message)" }
        #expect(errors.isEmpty, "Unexpected diagnostics: \(errors)")
    }

    private func supertypeNames(_ refs: [TypeRefID], ast: ASTModule, ctx: CompilationContext) throws -> [String] {
        try refs.map { ref in
            let type = try #require(ast.arena.typeRef(ref))
            guard case let .named(path, _, _) = type else {
                Issue.record("Expected named supertype, got \(type)")
                return ""
            }
            return path.map { ctx.interner.resolve($0) }.joined(separator: ".")
        }
    }
}
#endif

@Suite
struct ClassBodyInitOrderTests {
    @Test
    func constructorPropertiesOffsetOnlyBodyPropertyIndices() throws {
        let context = try semaContext(from: """
        class Ordered(val start: Int, step: Int, var end: Int) {
            init { end = start }
            val first = step
            fun read() = first
            class Nested { val nested = 5 }
            val second: Int
            init { second = end + first }
            val third = second
        }

        object Singleton {
            val first = 1
            init {}
            val second = 2
        }
        """, includeStdlib: false)
        let ast = try #require(context.ast)
        let declarations = try #require(ast.files.first).topLevelDecls
        let classID = try #require(declarations.first)
        let objectID = try #require(declarations.last)
        guard case let .classDecl(classDecl)? = ast.arena.decl(classID),
              case let .objectDecl(objectDecl)? = ast.arena.decl(objectID) else {
            Issue.record("Expected a class followed by a named object")
            return
        }

        #expect(classDecl.memberProperties.count == 5)
        #expect(classDecl.initBlocks.count == 2)
        #expect(classDecl.classBodyInitOrder == [
            .initBlock(0), .property(2), .property(3), .initBlock(1), .property(4),
        ])
        #expect(objectDecl.classBodyInitOrder == [.property(0), .initBlock(0), .property(1)])
    }
}

#if canImport(Testing)
@Suite
struct ClassBodyNewlineTests {
    @Test(arguments: [
        "class Target(val value: Int) {",
        "class Target(val value: Int)\n{",
        "class Target constructor(val value: Int)\n{",
        "class Target\n{",
        "class Target(val value: Int) : Base()\n{",
        "class Target(val value: Int)\n    : Base()\n{",
        "class Target(val value: Int) : First, Second\n{",
        "class Target<T>(val value: T)\n/* body */\n{",
    ])
    func bodyBelongsToClassInCSTAndAST(header: String) throws {
        let declaration = "\(header)\n    fun read(): Int = 7\n}"
        let source = "\(declaration)\nclass Following\nfun after() = 1"
        let parsed = parse(source)
        let roots = parsed.arena.children(of: parsed.root).compactMap { child -> NodeID? in
            guard case let .node(id) = child else { return nil }
            return id
        }
        #expect(parsed.diagnostics.diagnostics.isEmpty)
        #expect(parsed.arena.node(parsed.root).kind == .kotlinFile)
        #expect(roots.map { parsed.arena.node($0).kind } == [.classDecl, .classDecl, .funDecl])
        let targetID = try #require(roots.first)
        #expect(parsed.arena.node(targetID).range.end.offset == declaration.utf8.count)
        let bodyID = try #require(parsed.arena.children(of: targetID).compactMap { child -> NodeID? in
            guard case let .node(id) = child, parsed.arena.node(id).kind == .block else { return nil }
            return id
        }.first)
        #expect(parsed.arena.children(of: bodyID).compactMap { child -> SyntaxKind? in
            guard case let .node(id) = child else { return nil }
            return parsed.arena.node(id).kind
        } == [.funDecl])

        let (ast, ctx) = try buildASTModule(from: source, includeStdlib: false)
        #expect(ctx.diagnostics.diagnostics.isEmpty)
        let target = try #require(firstClassDecl(named: "Target", in: ast, interner: ctx.interner))
        #expect(target.range.end.offset == declaration.utf8.count)
        #expect(target.memberFunctions.count == 1)
        let member = try #require(target.memberFunctions.first)
        guard case let .funDecl(read) = ast.arena.decl(member) else {
            Issue.record("Expected member function")
            return
        }
        #expect(ctx.interner.resolve(read.name) == "read")
        _ = try #require(firstClassDecl(named: "Following", in: ast, interner: ctx.interner))
        _ = try #require(firstFunDecl(named: "after", in: ast, interner: ctx.interner))
        let file = try #require(ast.files.first)
        #expect(file.topLevelDecls.compactMap { id -> String? in
            switch ast.arena.decl(id) {
            case let .classDecl(declaration):
                return ctx.interner.resolve(declaration.name)
            case let .funDecl(declaration):
                return ctx.interner.resolve(declaration.name)
            default:
                return nil
            }
        } == ["Target", "Following", "after"])
    }

    @Test(arguments: ["println(7)", "val result = 7\nprintln(result)", "{ println(7) }", "+7"])
    func bodyDoesNotAbsorbFollowingScriptStatement(statement: String) throws {
        let declaration = "class Target(val value: Int)\n{\n    fun read() = value\n}"
        let parsed = parse("\(declaration)\n\(statement)")
        let roots = parsed.arena.children(of: parsed.root).compactMap { child -> SyntaxNode? in
            guard case let .node(id) = child else { return nil }
            return parsed.arena.node(id)
        }
        #expect(parsed.diagnostics.diagnostics.isEmpty)
        #expect(parsed.arena.node(parsed.root).kind == .script)
        #expect(roots.first?.kind == .classDecl)
        #expect(roots.first?.range.end.offset == declaration.utf8.count)
        #expect(roots.count >= 2)
        #expect(try #require(roots.last).range.start.offset >= declaration.utf8.count)
    }

    @Test
    func semicolonBeforeBlockKeepsBlockOutsideClass() {
        let declaration = "class Target(val value: Int);"
        let parsed = parse("\(declaration)\n{ println(7) }")
        #expect(parsed.diagnostics.diagnostics.isEmpty)
        #expect(parsed.arena.node(parsed.root).kind == .script)
        #expect(parsed.arena.nodes.first { $0.kind == .classDecl }?.range.end.offset == declaration.utf8.count)
    }
}
#endif
