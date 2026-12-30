@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct RuntimeVirtualStringABIBackendTests {
    @Test
    func actualRuntimeRootSlotUsesRawWordReturnBeforeStringConversion() throws {
        let input = "/virtual/runtime-slot-contract.kt"
        let output = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString).appendingPathExtension("ll")
        defer { try? FileManager.default.removeItem(at: output) }
        let context = CompilerTestSupport.makeCompilationContext(
            inputs: [input], moduleName: "RuntimeSlotContract", emit: .llvmIR,
            outputPath: output.path, includeStdlib: false, allowDefaultStdlibLibrary: false
        )
        _ = context.sourceManager.addFile(path: input, contents: Data("""
            import java.io.OutputStream
            fun probe(stream: OutputStream): String = stream.toString()
            """.utf8))
        try runToLowering(context)
        try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let module = try #require(context.kir)
        let sema = try #require(context.sema)
        let owner = try #require(sema.symbols.lookupNominal(fqName: ["java", "io", "OutputStream"].map(context.interner.intern)))
        let method = try #require(sema.symbols.children(of: owner).first {
            sema.symbols.externalLinkName(for: $0) == "__kk_io_stream_to_string"
        })
        let slot = try #require(sema.symbols.nominalLayout(for: owner)?.vtableSlots[method])
        let probe = try #require(module.arena.declarations.compactMap { declaration -> KIRFunction? in
            guard case let .function(function) = declaration,
                  context.interner.resolve(function.name) == "probe" else { return nil }
            return function
        }.first)

        // The current compatibility declaration is final, so Sema emits a
        // direct call. Exercise the backend's actual reserved slot contract
        // with that same selected symbol and ordinary argument/result types.
        // This is a physical-ABI fixture, not a source resolution assertion.
        var replaced = 0
        module.arena.transformFunctions { function in
            guard function.symbol == probe.symbol else { return function }
            var updated = function
            let body = function.body.map { instruction -> KIRInstruction in
                guard case let .call(symbol, callee, arguments, result, canThrow, thrown, _, _) = instruction,
                      symbol == method, arguments.count == 1 else { return instruction }
                replaced += 1
                return .virtualCall(symbol: method, callee: callee, receiver: arguments[0], arguments: [],
                                    result: result, canThrow: canThrow, thrownResult: thrown, dispatch: .vtable(slot: slot))
            }
            updated.replaceBody(body, locations: function.instructionLocations)
            return updated
        }
        try #require(replaced == 1)
        try CodegenPhase().run(context)
        let ir = try String(contentsOf: output, encoding: .utf8)
        let lines = ir.split(separator: "\n")
        let start = try #require(lines.firstIndex { $0.hasPrefix("define ") && $0.contains("@kk_fn_probe_") })
        let end = try #require(lines[start...].firstIndex { $0 == "}" })
        let probeBody = lines[start...end]
        let virtual = try #require(probeBody.first { $0.contains(" = call ") && $0.contains("%lookup_fptr_") })
        #expect(virtual.contains(" = call i64 "))
        let callResult = try #require(virtual.split(separator: " ").first)
        #expect(probeBody.contains {
            $0.contains("call ") && $0.contains("@kk_string_to_flat(")
                && $0.contains("i64 \(callResult)")
        })
    }
}
