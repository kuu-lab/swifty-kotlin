#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct SetterParameterLeanTests {
    @Test(arguments: ["out", "`private`"])
    func nestedAnnotationsAndTypeStayOutsideTheParameterName(_ spelling: String) throws {
        let source = """
        var item: Int = 0
            set(@Outer(Inner([Decoy::class])) \(spelling): Int) { field = \(spelling) }
        """
        let (ast, context) = try buildASTModule(from: source, includeStdlib: false)
        let property = try #require(topLevelProperty(named: "item", in: ast, interner: context.interner))
        let name = try #require(property.setter?.parameterName)

        #expect(context.interner.resolve(name) == (spelling == "out" ? "out" : "private"))
        #expect(context.errorDiagnostics.isEmpty)
    }

    @Test
    func missingTypeIsReportedAtTheClosingParen() throws {
        let prefix = "var item: Int = 0\n    set(out:"
        let source = prefix + ") { field = out }"
        let (ast, context) = try buildASTModule(from: source, includeStdlib: false)
        let property = try #require(topLevelProperty(named: "item", in: ast, interner: context.interner))
        let diagnostic = try #require(context.errorDiagnostics.first)

        #expect(property.setter?.parameterName == context.interner.intern("out"))
        #expect(context.errorDiagnostics.count == 1)
        #expect(diagnostic.code == "KSWIFTK-PARSE-0020")
        #expect(diagnostic.message == "Expected type after ':'.")
        #expect(diagnostic.primaryRange?.start.offset == prefix.utf8.count)
        #expect(diagnostic.primaryRange?.end.offset == prefix.utf8.count + 1)
    }

    @Test
    func modifierDiagnosticsUseTheModifierAndTheFollowingName() throws {
        let prefix = "class C { var item: Int = 0; set("
        let source = prefix + "vararg val out: Int) { field = out } }"
        let (ast, context) = try buildASTModule(from: source, includeStdlib: false)
        let property = try #require(memberProperty(named: "item", ofClass: "C", in: ast, interner: context.interner))
        let diagnostics = context.errorDiagnostics.sorted {
            ($0.primaryRange?.start.offset ?? -1) < ($1.primaryRange?.start.offset ?? -1)
        }

        #expect(property.setter?.parameterName == context.interner.intern("out"))
        #expect(diagnostics.map(\.code) == ["KSWIFTK-SEMA-0401", "KSWIFTK-PARSE-0002", "KSWIFTK-PARSE-0002"])
        #expect(diagnostics.map(\.message) == [
            "modifier 'vararg' is not applicable inside 'setter'.",
            "Expected parameter name.",
            "Expected ')'.",
        ])
        #expect(diagnostics.compactMap { $0.primaryRange?.start.offset } == [
            prefix.utf8.count,
            (prefix + "vararg ").utf8.count,
            (prefix + "vararg val ").utf8.count,
        ])
    }
}
#endif
