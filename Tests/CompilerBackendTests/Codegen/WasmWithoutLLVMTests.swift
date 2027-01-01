@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct WasmWithoutLLVMTests {
    private func context(_ emit: EmitMode, target: TargetTriple, output: URL) -> CompilationContext {
        let interner = StringInterner()
        let ctx = makeCompilationContext(
            inputs: [], emit: emit, outputPath: output.path, interner: interner, target: target
        )
        let (module, _) = makeModule(body: [.returnUnit], interner: interner, arena: KIRArena())
        ctx.storeKIR(module)
        return ctx
    }

    @Test(arguments: [false, true])
    func emitsExecutableAndLibraryWithoutLoadingBindings(isWASI: Bool) throws {
        let target: TargetTriple = isWASI ? .wasmWASI : .wasmJS
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let session = LLVMBackendSession(bindingLoader: {
            Issue.record("Wasm code generation attempted to load LLVM")
            return nil
        })
        let phase = CodegenPhase(session: session)
        let binary = directory.appendingPathComponent("main.wasm")
        let executable = context(.executable, target: target, output: binary)
        try phase.run(executable)
        #expect(!executable.diagnostics.hasError)
        let bytes = try Data(contentsOf: binary)
        #expect(bytes.starts(with: [0x00, 0x61, 0x73, 0x6D]))

        let artifact = directory.appendingPathComponent("lib.kklib")
        let library = context(.library, target: target, output: artifact)
        try phase.run(library)
        #expect(!library.diagnostics.hasError)
        let data = try Data(contentsOf: artifact.appendingPathComponent("manifest.json"))
        let manifest = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let objects = try #require(manifest["objects"] as? [String])
        #expect(objects.isEmpty)
        #expect(FileManager.default.fileExists(atPath: artifact.appendingPathComponent("metadata.bin").path))
    }

    @Test
    func nativeObjectStillRequiresBindings() throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let output = directory.appendingPathComponent("main.o")
        let ctx = context(.object, target: .hostDefault(), output: output)
        let phase = CodegenPhase(session: LLVMBackendSession(bindingLoader: { nil }))
        #expect(throws: (any Error).self) { try phase.run(ctx) }
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-BACKEND-1007" })
        #expect(!FileManager.default.fileExists(atPath: output.path))
    }
}
