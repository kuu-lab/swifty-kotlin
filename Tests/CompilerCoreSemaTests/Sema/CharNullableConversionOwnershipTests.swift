@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CharNullableConversionOwnershipTests {
    @Test(arguments: [false, true])
    func bundledCharNullableConversionsPreserveTypesAndRoute(hasBundledSource: Bool) throws {
        let path = "char-nullable-probe.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        let caller = """
        fun asInt(value: Char): Int? = value.toIntOrNull()
        fun asDouble(value: Char): Double? = value.toDoubleOrNull()
        """
        _ = ctx.sourceManager.addFile(path: path, contents: Data(caller.utf8))
        if hasBundledSource {
            let root = (0..<4).reduce(URL(fileURLWithPath: #filePath)) { path, _ in
                path.deletingLastPathComponent()
            }
            let source = try Data(contentsOf: root.appendingPathComponent(
                "Sources/CompilerCore/Stdlib/kotlin/text/CharNullableConversions.kt"
            ))
            _ = ctx.sourceManager.addFile(path: "char-nullable-bundled.kt", contents: source, origin: .bundledStdlib)
        }
        try runToKIR(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0102" })
        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        for (function, name, primitive, link) in [
            ("asInt", "toIntOrNull", sema.types.intType, "kk_char_toIntOrNull"),
            ("asDouble", "toDoubleOrNull", sema.types.doubleType, "kk_char_toDoubleOrNull"),
        ] {
            let fqName = ["kotlin", "text", name].map(ctx.interner.intern)
            let matching = sema.symbols.lookupAll(fqName: fqName).filter { id in
                sema.symbols.functionSignature(for: id)?.receiverType == sema.types.charType
            }
            #expect(matching.count == 1)
            let chosen = try #require(matching.first)
            #expect(sema.symbols.isSourceBackedSymbol(chosen) == hasBundledSource)
            #expect(sema.symbols.functionSignature(for: chosen)?.returnType == sema.types.makeNullable(primitive))
            #expect(sema.symbols.externalLinkName(for: chosen) == link)
            #expect(sema.bindings.callBindings.values.contains { $0.chosenCallee == chosen })
            let body = try findKIRFunctionBody(named: function, in: module, interner: ctx.interner)
            #expect(body.contains { instruction in
                guard case let .call(callee, _, arguments, _, _, _, _, _) = instruction else { return false }
                return callee == chosen && arguments.count == 1
            })
        }
    }
}
