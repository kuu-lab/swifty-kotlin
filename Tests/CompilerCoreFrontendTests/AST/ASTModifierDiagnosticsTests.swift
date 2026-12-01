#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ASTModifierDiagnosticsTests {
    private struct Report: Equatable {
        let code: String
        let message: String
        let token: String
        let offset: Int

        init(_ code: String, _ message: String, _ token: String, _ offset: Int) {
            self.code = code
            self.message = message
            self.token = token
            self.offset = offset
        }
    }

    private func reports(_ context: CompilationContext, source: String) throws -> [Report] {
        let bytes = Array(source.utf8)
        return try context.diagnostics.diagnostics.map { diagnostic in
            let range = try #require(diagnostic.primaryRange)
            let token = String(decoding: bytes[range.start.offset..<range.end.offset], as: UTF8.self)
            #expect(diagnostic.severity == .error)
            return Report(diagnostic.code, diagnostic.message, token, range.start.offset)
        }
    }

    @Test func localModifierDiagnosticsKeepSourceOrderAndDeclarationBoundaries() throws {
        let source = "fun f() { private private lateinit lateinit val x = 1; lateinit var y: String; val z = 2 }"
        let (ast, context) = try buildASTModule(from: source, includeStdlib: false)
        let diagnostics = try reports(context, source: source)
        #expect(diagnostics == [
            Report("KSWIFTK-SEMA-0400", "modifier 'private' is not applicable to 'local variable'.", "private", 10),
            Report("KSWIFTK-SEMA-0448", "repeated 'private'.", "private", 18),
            Report("KSWIFTK-SEMA-0418", "'lateinit' modifier is allowed only on mutable properties.", "lateinit", 26),
            Report("KSWIFTK-SEMA-0448", "repeated 'lateinit'.", "lateinit", 35),
        ])
        let locals = ast.arena.exprs.compactMap { expression -> String? in
            guard case let .localDecl(name, isMutable, _, _, _, isLateinit, _) = expression else { return nil }
            return "\(context.interner.resolve(name)):\(isMutable):\(isLateinit)"
        }
        #expect(locals == ["x:false:true", "y:true:true", "z:false:false"])
    }

    @Test func parameterConflictsAndDuplicatesKeepTheirTokensAndTheFollowingParameter() throws {
        let source = "fun f(private protected private internal x: Int, vararg tail: String) {}"
        let (ast, context) = try buildASTModule(from: source, includeStdlib: false)
        let diagnostics = try reports(context, source: source)
        #expect(diagnostics == [
            Report("KSWIFTK-SEMA-0400", "modifier 'private' is not applicable to 'value parameter'.", "private", 6),
            Report("KSWIFTK-SEMA-0402", "modifier 'protected' is incompatible with 'private'.", "protected", 14),
            Report("KSWIFTK-SEMA-0448", "repeated 'private'.", "private", 24),
            Report("KSWIFTK-SEMA-0402", "modifier 'internal' is incompatible with 'private'.", "internal", 32),
        ])
        let function = try #require(firstFunDecl(named: "f", in: ast, interner: context.interner))
        #expect(function.valueParams.map { context.interner.resolve($0.name) } == ["x", "tail"])
        #expect(function.valueParams.map(\.isVararg) == [false, true])
        #expect(function.valueParams.last?.varargRange?.start.offset == 49)
    }

    @Test func constructorPropertyCanReportAConflictWithAFollowingToken() throws {
        let source = "class C(private abstract open val x: Int, val open: String)"
        let (ast, context) = try buildASTModule(from: source, includeStdlib: false)
        let diagnostics = try reports(context, source: source)
        #expect(diagnostics == [
            Report("KSWIFTK-SEMA-0402", "modifier 'private' is incompatible with 'abstract'.", "private", 8),
            Report("KSWIFTK-SEMA-0402", "modifier 'abstract' is incompatible with 'private'.", "abstract", 16),
            Report("KSWIFTK-SEMA-0450", "property in primary constructor cannot be declared as abstract.", "abstract", 16),
            Report("KSWIFTK-SEMA-0402", "modifier 'open' is incompatible with 'private'.", "open", 25),
        ])
        let declaration = try #require(firstClassDecl(named: "C", in: ast, interner: context.interner))
        let parameters = declaration.primaryConstructorParams
        #expect(parameters.map { context.interner.resolve($0.name) } == ["x", "open"])
        #expect(parameters.map(\.isProperty) == [true, true])
        #expect(parameters.map(\.isOpenProperty) == [true, false])
    }

    @Test func setterModifierScanStopsBeforeTheName() throws {
        let source = "class C { var x: Int = 0; set(vararg private private protected value) { field = value } }"
        let (ast, context) = try buildASTModule(from: source, includeStdlib: false)
        let diagnostics = try reports(context, source: source)
        #expect(diagnostics == [
            Report("KSWIFTK-SEMA-0401", "modifier 'vararg' is not applicable inside 'setter'.", "vararg", 30),
            Report("KSWIFTK-SEMA-0400", "modifier 'private' is not applicable to 'value parameter'.", "private", 37),
            Report("KSWIFTK-SEMA-0448", "repeated 'private'.", "private", 45),
            Report("KSWIFTK-SEMA-0402", "modifier 'protected' is incompatible with 'private'.", "protected", 53),
        ])
        let declaration = try #require(firstClassDecl(named: "C", in: ast, interner: context.interner))
        let property = try #require(declaration.memberProperties.first)
        guard case let .propertyDecl(node) = ast.arena.decl(property) else {
            Issue.record("Expected property declaration")
            return
        }
        #expect(node.setter?.parameterName.map { context.interner.resolve($0) } == "value")
    }
}
#endif
