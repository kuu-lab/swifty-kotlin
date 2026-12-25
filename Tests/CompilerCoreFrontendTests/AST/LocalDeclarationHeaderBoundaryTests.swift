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
