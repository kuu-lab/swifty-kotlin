#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct CodegenBackendCharJavaIdentifierPartTests {
    @Test(arguments: [false, true])
    func testCodegenCharJavaIdentifierPart(useArtifact: Bool) throws {
        let source = #"""
        import java.lang.Character as JCharacter

        fun main() {
            val inputs = charArrayOf('A', '0', '_', '$', '\u2160', '\u203f', '\u20ac',
                '\u0300', '\u0903', '\u0488', '\u20dd', '\u034f', '\u0000', '\u0009',
                '\u000e', '\u001b', '\u001c', '\u007f', '\u009f', '\u00a0', '\u00ad',
                '\u200c', '\ud800', '\udfff', '\uffff')
            for (input in inputs) {
                println(input.isJavaIdentifierPart())
            }
            println(JCharacter.isJavaIdentifierPart(0x10400))
            println(JCharacter.isJavaIdentifierPart(0x1f600))
        }
        """#
        try assertKotlinOutput(
            source,
            moduleName: "CharJavaIdentifierPart",
            expected: """
            true
            true
            true
            true
            true
            true
            true
            true
            true
            false
            false
            true
            true
            false
            true
            true
            false
            true
            true
            false
            true
            true
            false
            false
            false
            true
            false
            """ + "\n",
            allowDefaultStdlibLibrary: useArtifact,
            prepareTestStdlibCache: useArtifact
        )
    }

    @Test
    func testCharJavaIdentifierPartBindsBundledKotlin() throws {
        let ctx = try semaContext(
            from: "fun classify(c: Char): Boolean = c.isJavaIdentifierPart()",
            includeStdlib: true
        )
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let userFiles = Set(ctx.options.inputs)
        let call = try #require(ast.arena.exprs.indices.first { index in
            guard case let .memberCall(_, name, _, _, range) = ast.arena.exprs[index],
                  userFiles.contains(ctx.sourceManager.path(of: range.start.file))
            else { return false }
            return ctx.interner.resolve(name) == "isJavaIdentifierPart"
        })
        let binding = try #require(sema.bindings.callBinding(for: ExprID(rawValue: Int32(call))))
        #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
        #expect(sema.symbols.externalLinkName(for: binding.chosenCallee) == nil)
    }
}
#endif
