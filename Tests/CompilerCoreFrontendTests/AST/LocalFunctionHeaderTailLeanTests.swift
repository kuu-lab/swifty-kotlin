@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct LocalFunctionHeaderTailLeanTests {
    @Test(arguments: [
        ("fun local(x: where): where = x", 0),
        ("fun <T> local(x: where): where = x", 0),
        ("fun <T> local(x: where): where where T : Any = x", 1),
        ("fun <T> local(x: where): where where T : Any { return x }", 1),
        ("fun <`where`> local(x: where): where where `where` : Any = x", 1),
    ])
    func preservesWhereAsReturnTypeAndConstraintName(declaration: String, constraintCount: Int) throws {
        let (ast, context) = try buildASTModule(from: "fun host() { \(declaration) }", includeStdlib: false)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let hostID = try #require(ast.files.first?.topLevelDecls.first)
        guard case let .funDecl(host) = ast.arena.decl(hostID),
              case let .block(statements, _) = host.body,
              let localID = statements.first,
              case let .localFunDecl(_, _, _, returnType, body, _, _, typeParams, _) = ast.arena.expr(localID),
              let returnType,
              case let .named(path, arguments, nullable) = ast.arena.typeRef(returnType)
        else {
            Issue.record("Expected a local function with a named return type")
            return
        }

        #expect(path.map(context.interner.resolve) == ["where"])
        #expect(arguments.isEmpty && !nullable)
        #expect(body != .unit)
        #expect((typeParams.first?.upperBounds.count ?? 0) == constraintCount)
    }

    @Test(arguments: [
        ("fun local(): = 1", "="),
        ("fun local(): { }", "{"),
        ("fun <T> local(x: T): where T : Any = x", "where"),
        ("fun local():", ":"),
    ])
    func missingReturnTypeUsesBoundaryOrColon(declaration: String, marker: String) throws {
        let prefix = "fun host() { "
        let (_, context) = try buildASTModule(from: prefix + declaration + " }", includeStdlib: false)
        let diagnostics = context.diagnosticsWithCode("KSWIFTK-PARSE-0020", severity: .error)
        let diagnostic = try #require(diagnostics.first)
        let markerStart = try #require(declaration.range(of: marker)?.lowerBound)
        let start = prefix.utf8.count + declaration[..<markerStart].utf8.count

        #expect(diagnostics.count == 1)
        #expect(diagnostic.primaryRange?.start.offset == start)
        #expect(diagnostic.primaryRange?.end.offset == start + marker.utf8.count)
    }
}
