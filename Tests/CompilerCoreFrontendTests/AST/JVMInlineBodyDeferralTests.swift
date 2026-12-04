@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite struct JVMInlineBodyDeferralTests {
    @Test(arguments: [
        ("inline fun candidate(x: Int) { val n = x; use(n) }", true),
        ("inline fun candidate() { use(\"contract class\"); use(`class`); use(Contract) }", true),
        ("fun candidate() { use(1); use(2) }", false),
        ("@Marker inline fun candidate() { use(1); use(2) }", false),
        ("context(value: String) inline fun candidate() { use(1); use(2) }", false),
        ("inline fun candidate(x: Int = 1) { use(x); use(2) }", false),
        ("external inline fun candidate(): Int", false),
        ("inline fun candidate() = run { use(1); use(2) }", false),
        ("inline fun candidate() {}", false),
        ("inline fun candidate() { use(1) }", false),
        ("inline fun candidate() { use(1)\n  ?.also { use(2) } }", false),
        ("inline fun candidate() { use(1); class Local {} }", false),
        ("inline fun candidate() { use(1); interface Local {} }", false),
        ("inline fun candidate() { use(1); val local = object {} }", false),
        ("inline fun candidate() { use(1); typealias Local = Int }", false),
        ("inline fun candidate() { use(1); if (true) { use(super.value) } }", false),
        ("inline fun candidate() { use(1); contract {} }", false),
        ("inline fun candidate() { use(1); use(`contract`) }", false),
    ])
    func stdlibFunctionDeferral(_ source: String, _ shouldDefer: Bool) throws {
        let context = makeCompilationContext(inputs: [], includeStdlib: false)
        let parsed = parse(source, interner: context.interner, diagnostics: context.diagnostics)
        let fileID = FileID(rawValue: 0)
        context.storeFallbackSyntaxTree(fileID: fileID, arena: parsed.arena, root: parsed.root)
        context.jvmStdlibDeclarationFiles.insert(fileID)

        try BuildASTPhase(diagnostics: context.diagnostics).run(context)

        let ast = try #require(context.ast)
        let declID = try #require(ast.sortedFiles.first?.topLevelDecls.first)
        guard case let .funDecl(function)? = ast.arena.decl(declID) else {
            Issue.record("Expected candidate function")
            return
        }
        #expect(context.interner.resolve(function.name) == "candidate")
        #expect(context.diagnostics.diagnostics.isEmpty)
        let deferred = context.deferredJVMInlineBodies[declID]
        #expect((deferred != nil) == shouldDefer)
        if let deferred {
            #expect(deferred.arena === parsed.arena)
            #expect(function.body == .block([], deferred.arena.node(deferred.block).range))
        }
    }
}
