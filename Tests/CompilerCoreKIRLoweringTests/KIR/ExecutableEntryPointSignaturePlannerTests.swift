@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ExecutableEntryPointSignaturePlannerTests {
    private func mode(
        for source: String,
        omitSignature: Bool = false
    ) throws -> ExecutableEntryPointArgumentMode? {
        let context = makeContextFromSource(
            source,
            includeStdlib: false,
            allowDefaultStdlibLibrary: false
        )
        try runToKIR(context)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics.map(\.message))")
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let kir = try #require(context.kir)
        let symbol = try #require(ExecutableEntryPointSelector.firstFileLevelSymbol(
            ast: ast,
            bindings: sema.bindings,
            arena: kir.arena,
            interner: context.interner,
            symbols: sema.symbols,
            entryPointFQName: nil
        ))
        let function = try #require(kir.arena.function(for: symbol))
        return ExecutableEntryPointSignaturePlanner.resolveMode(
            function: function,
            signature: omitSignature ? nil : sema.symbols.functionSignature(for: symbol),
            interner: context.interner,
            symbols: sema.symbols,
            types: sema.types
        )
    }

    @Test
    func noArgumentsDoNotNeedSignatureMetadata() throws {
        #expect(try mode(for: "fun main() {}", omitSignature: true) == .noArguments)
    }

    @Test(arguments: ["fun main(args: Array<String>) {}", "fun main(args: Array<out String>) {}"])
    func acceptsInvariantAndOutProjectedStringArrays(source: String) throws {
        #expect(try mode(for: source) == .stringArray)
    }

    @Test(arguments: [
        "fun main(value: Int) {}",
        "fun main(args: Array<Int>) {}",
        "fun main(args: Array<String>?) {}",
        "fun main(args: Array<String?>) {}",
        "fun main(args: Array<in String>) {}",
        "fun main(args: Array<*>) {}",
        "fun main(first: Int, second: Int) {}",
        "fun String.main(args: Array<String>) {}",
        "suspend fun main(args: Array<String>) {}",
        "fun <T> main(args: Array<String>) {}",
    ])
    func rejectsUnsupportedParameterOrSignature(source: String) throws {
        #expect(try mode(for: source) == nil)
    }
}
