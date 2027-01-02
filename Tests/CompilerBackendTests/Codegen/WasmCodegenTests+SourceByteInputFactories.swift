@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

extension WasmCodegenTests {
    @Test(arguments: [TargetTriple.wasmWASI, .wasmJS])
    func sharedByteArrayInputFactoriesUseImplementedWasmABI(target: TargetTriple) throws {
        let source = """
        import kotlin.io.inputStream as stream

        fun probe(): Int {
            val bytes = byteArrayOf(1, 2, 3, 4)
            val whole = bytes.stream()
            val ranged = bytes.stream(length = 2, offset = 1)
            var flags = 0
            bytes[1] = 9
            if (whole.read() == 1 && whole.read() == 9) flags += 1
            if (ranged.available() == 2 && ranged.read() == 9) flags += 2
            ranged.mark(10)
            if (ranged.read() == 3 && ranged.read() == -1) flags += 4
            ranged.reset()
            if (ranged.read() == 3) flags += 8
            ranged.close()
            ranged.reset()
            if (ranged.read() == 3) flags += 16
            val empty = bytes.stream(offset = 4, length = 0)
            if (empty.read() == -1 && empty.available() == 0) flags += 32
            if (whole.available() == 2 && whole.read() == 3) flags += 64
            return flags
        }

        fun main(): Int {
            var flags = probe()
            try {
                byteArrayOf(1, 2, 3, 4).stream(offset = 1, length = 99)
            } catch (failure: IndexOutOfBoundsException) {
                flags += 128
            }
            return flags
        }
        """
        let declaration = try #require(BundledStdlib.collectBundledStdlibSources(forWasmTarget: true).first {
            $0.path == "__bundled_kotlin/io/ByteArrayInputStreamFactory.kt"
        })
        try withTemporaryFile(contents: source) { input in
            let context = CompilationContext(options: CompilerOptions(
                moduleName: "WasmAuthoredByteInputFactories", inputs: [input], outputPath: "unused.wasm",
                emit: .executable, target: target, includeStdlib: false, allowDefaultStdlibLibrary: false
            ), sourceManager: SourceManager(), diagnostics: DiagnosticEngine(), interner: StringInterner())
            _ = context.sourceManager.addFile(path: declaration.path, contents: declaration.contents, origin: .bundledStdlib)
            try runToLowering(context)
            try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
            let module = try #require(context.kir)
            let sema = try #require(context.sema)
            let emission = try WasmEmitter().emitModule(module: module, interner: context.interner,
                symbols: sema.symbols, types: sema.types, entrySymbol: nil, target: target,
                diagnostics: context.diagnostics)
            try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
            #expect(emission.stubbedCallees.isEmpty)
            guard nodePath() != nil else { return }
            let run = try runUnderNode(emission.bytes, script: """
                import fs from 'node:fs';
                import { WASI } from 'node:wasi';
                const wasi = new WASI({version:'preview1', args:[], env:{}, returnOnExit:true});
                const { instance } = await WebAssembly.instantiate(fs.readFileSync(process.argv[2]),
                    {wasi_snapshot_preview1:wasi.wasiImport});
                console.log(instance.exports.main().toString());
                """)
            let result = try #require(run)
            #expect(result.status == 0, Comment(rawValue: result.stderr))
            // Low seven bits match stock Kotlin. The high bit preserves the
            // existing checked Native/Wasm range contract, not JVM clamping.
            #expect(result.stdout == "255\n")
        }
    }
}
