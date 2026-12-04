@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct ErasedVirtualReceiverCodegenTests {
    @Test
    func checksOnlyUncoveredVTableReceivers() throws {
        let source = """
        interface BoundaryMarker
        interface BoundaryInterface { fun member(): Int }
        open class BoundaryParent { open fun member(): Int = 7 }
        open class BoundaryChild : BoundaryParent()

        fun <T> uncoveredReceiver(x: T): Int where T : BoundaryMarker, T : BoundaryParent = x.member()
        fun <U : BoundaryChild, T : U> compatibleReceiver(x: T): Int = x.member()
        fun concreteReceiver(x: BoundaryParent): Int = x.member()
        fun <T : BoundaryInterface> interfaceReceiver(x: T): Int = x.member()
        fun main() {}
        """
        try withTemporaryFile(contents: source) { path in
            let output = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: output) }
            let ctx = try runCodegenPipeline(
                inputPath: path,
                moduleName: "ErasedVirtualReceiver",
                emit: .llvmIR,
                outputPath: output.appendingPathComponent("output").path,
                includeStdlib: false
            )
            #expect(!ctx.diagnostics.hasError)
            let ir = try String(contentsOfFile: #require(ctx.generatedLLVMIRPath), encoding: .utf8)
            let lines = ir.split(separator: "\n")

            func body(_ name: String) throws -> ArraySlice<Substring> {
                let header = try #require(lines.firstIndex { $0.hasPrefix("define ") && $0.contains(name) })
                return lines[lines.index(after: header)...].prefix { $0 != "}" }
            }

            let uncovered = try body("uncoveredReceiver")
            let cast = try #require(uncovered.firstIndex { $0.contains("@kk_op_cast(") && $0.contains("%vcast_receiver_") })
            let lookup = try #require(uncovered.firstIndex { $0.contains("@kk_vtable_lookup") })
            #expect(cast < lookup)
            #expect(uncovered[lookup].contains("%vcast_receiver_"))

            for name in ["compatibleReceiver", "concreteReceiver"] {
                let covered = try body(name)
                #expect(covered.contains { $0.contains("@kk_vtable_lookup") })
                #expect(!covered.contains { $0.contains("@kk_op_cast(") })
            }

            let interface = try body("interfaceReceiver")
            let interfaceLookup = try #require(interface.firstIndex { $0.contains("@kk_itable_lookup_dynamic") })
            let missCast = try #require(interface.firstIndex { $0.contains("@kk_op_cast(") && $0.contains("%imiss_cast_") })
            #expect(interfaceLookup < missCast)
            #expect(!interface.contains { $0.contains("%vcast_receiver_") })
        }
    }
}
