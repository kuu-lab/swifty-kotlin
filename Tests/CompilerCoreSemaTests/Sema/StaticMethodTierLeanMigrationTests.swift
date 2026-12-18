@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct StaticMethodTierLeanMigrationTests {
    private let owner: UInt64 = 42

    @Test
    func noStdlibEnumValuesBindsThroughProductionSema() throws {
        let source = """
        enum class Direction { NORTH, SOUTH }
        fun probe() = Direction.values()
        """
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".kt").path
        let context = makeCompilationContext(inputs: [path], includeStdlib: false)
        _ = context.sourceManager.addFile(path: path, contents: Data(source.utf8))
        try runSema(context)
        #expect(!context.diagnostics.hasError, "Unexpected diagnostics: \(context.diagnostics.diagnostics)")

        let sema = try #require(context.sema)
        let directionName = context.interner.intern("Direction")
        let valuesName = context.interner.intern("values")
        let owner = try #require(sema.symbols.lookup(fqName: [directionName]))
        let valuesSymbol = try #require(sema.symbols.lookupAll(fqName: [directionName, valuesName]).first {
            sema.symbols.parentSymbol(for: $0) == owner
        })
        #expect(sema.symbols.functionSignature(for: valuesSymbol)?.receiverType == nil)
        #expect(sema.bindings.callBindings.values.contains { $0.chosenCallee == valuesSymbol })
    }
}
