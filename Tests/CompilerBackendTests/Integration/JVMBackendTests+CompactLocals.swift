#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import JVMFrontend
@testable import CompilerTestSupport
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func compactLocalOpcodesPreserveSlotAndStackType() {
        let function = JVMFunction(
            reference: JVMFunctionReference(name: "probe", parameters: [], result: .unit),
            isPrivate: false, locals: [], parameterCount: 0, instructions: [], parameterNames: [], isInternal: false
        )
        func bytes(_ type: JVMValueType, _ slot: Int, _ optimization: OptimizationLevel) -> [UInt8] {
            let emitter = JVMMethodEmitter(
                function: function, owner: "Probe", pool: JVMConstantPool(), optimization: optimization
            )
            let value = JVMValue(slot: slot, type: type)
            emitter.load(value)
            emitter.store(value)
            return Array(emitter.assembler.code.data)
        }
        let cases: [(JVMValueType, Int, [UInt8], [UInt8])] = [
            (.int, 0, [0x15, 0, 0x36, 0], [0x1A, 0x3B]),
            (.boolean, 1, [0x15, 1, 0x36, 1], [0x1B, 0x3C]),
            (.long, 3, [0x16, 3, 0x37, 3], [0x21, 0x42]),
            (.float, 2, [0x17, 2, 0x38, 2], [0x24, 0x45]),
            (.double, 3, [0x18, 3, 0x39, 3], [0x29, 0x4A]),
            (.string, 0, [0x19, 0, 0x3A, 0], [0x2A, 0x4B]),
        ]
        for (type, slot, ordinary, compact) in cases {
            #expect(bytes(type, slot, .O0) == ordinary)
            #expect(bytes(type, slot, .O2) == compact)
        }
        for level in [OptimizationLevel.O0, .O2] {
            #expect(bytes(.unit, 0, level).isEmpty)
            #expect(bytes(.int, 4, level) == [0x15, 4, 0x36, 4])
            #expect(bytes(.double, 255, level) == [0x18, 255, 0x39, 255])
            #expect(bytes(.long, 256, level) == [0xC4, 0x16, 1, 0, 0xC4, 0x37, 1, 0])
        }
    }

    @Test
    func jvmRejectsUnsupportedOptimizationLevelsAndOutputs() throws {
        try withWorkspace { root in
            let input = root.appendingPathComponent("Probe.kt")
            try "fun main() {}".write(to: input, atomically: true, encoding: .utf8)
            let output = root.appendingPathComponent("rejected")
            let cases: [(EmitMode, OptimizationLevel, Bool)] = [
                (.jvmClass, .O1, false), (.jvmClass, .O3, false),
                (.jvmJar, .O1, false), (.jvmJar, .O3, false),
                (.dex, .O2, false), (.apk, .O2, false), (.jvmJar, .O2, true),
            ]
            for (mode, level, stdlib) in cases {
                let options = CompilerOptions(
                    moduleName: "Probe", inputs: stdlib ? [] : [input.path], outputPath: output.path,
                    emit: mode, target: .hostDefault(), optLevel: level, stdlibOnly: stdlib
                )
                let result = CompilerDriver(backendPhases: makeBackendPhases).runForTesting(options: options)
                #expect(result.exitCode != 0)
                #expect(result.diagnostics.contains { $0.code == "KSWIFTK-JVM-0001" })
                #expect(!FileManager.default.fileExists(atPath: output.path))
            }
        }
    }

    @Test
    func jvmCompactLocalsPreserveRuntimeAndClassfileContracts() throws {
        let official = try m11Runtime()
        let own = try ownStdlibLibrary().path
        try withWorkspace { root in
            let input = root.appendingPathComponent("Probe.kt")
            try diffCaseSource("jvm_compact_locals.kt").write(to: input, atomically: true, encoding: .utf8)
            let expected = "42\n5\n4000000000\n1.5\n-0.0\nok\n12\n8\n2\n4\n8\n0\ncaught\n-1\n9\n-1\n-9\n"
            let reference = root.appendingPathComponent("stock.jar").path
            let stock = try jvmTool("kotlinc", [
                "-jvm-target", "1.8", input.path, "-cp", official, "-d", reference,
            ], root: root)
            try #require(stock.exitCode == 0, "\(stock.stderr)")

            func verify(_ artifact: String) throws {
                for runtime in [official, own] {
                    let result = try java(["-cp", artifact + ":" + runtime, "ProbeKt"])
                    #expect(result.exitCode == 0, "\(result.stderr)")
                    #expect(result.stdout == expected)
                    #expect(result.stderr.isEmpty)
                }
            }
            try verify(reference)
            for (mode, runtime) in [(EmitMode.jvmClass, own), (.jvmJar, official)] {
                var baseline: [String] = []
                for level in [OptimizationLevel.O0, .O2] {
                    let name = "app-\(level.rawValue)" + (mode == .jvmJar ? ".jar" : "")
                    let output = root.appendingPathComponent(name).path
                    let options = CompilerOptions(
                        moduleName: "CompactLocals", inputs: [input.path], outputPath: output,
                        emit: mode, target: .hostDefault(), optLevel: level,
                        jvmClasspath: runtime.components(separatedBy: ":"), javaParameters: true
                    )
                    let result = CompilerDriver(backendPhases: makeBackendPhases).runForTesting(options: options)
                    try #require(result.exitCode == 0, "\(result.diagnostics.map(\.message))")
                    try verify(output)

                    let abi = try javap(["-p", "-s", "-classpath", output, "ProbeKt", "Offset"])
                    let dump = try javap(["-p", "-v", "-classpath", output, "ProbeKt", "Offset"])
                    try #require(abi.exitCode == 0 && dump.exitCode == 0)
                    let methods = dump.stdout.components(separatedBy: "\n\n")
                    let first = try #require(methods.first { $0.contains(" first(int);") })
                    let fifth = try #require(methods.first { $0.contains(" fifth(int, int, int, int, int);") })
                    let apply = try #require(methods.first { $0.contains(" apply(int);") })
                    let divide = try #require(methods.first { $0.contains(" divide(int, int);") })
                    #expect(first.contains(level == .O2 ? ": iload_0" : ": iload "))
                    #expect(first.contains(level == .O2 ? ": istore_1" : ": istore "))
                    #expect(apply.contains(level == .O2 ? ": aload_0" : ": aload "))
                    #expect(fifth.contains(": iload "))
                    #expect(divide.contains("Exception table:"))
                    #expect(divide.contains("StackMapTable: number_of_entries"))
                    let parameters = methods.compactMap { method in
                        method.components(separatedBy: "MethodParameters:").dropFirst().first?
                            .components(separatedBy: "Code:").first
                    }
                    #expect(!parameters.isEmpty)
                    let metadata = dump.stdout.components(separatedBy: "\n").filter {
                        $0.hasPrefix("SourceFile:") || $0.contains("d1=[") || $0.contains("d2=[")
                    }
                    #expect(metadata.contains("SourceFile: \"Probe.kt\""))
                    #expect(metadata.contains { $0.contains("d1=[") })
                    #expect(metadata.contains { $0.contains("d2=[") })
                    let contracts = [abi.stdout, fifth] + metadata + parameters
                    if level == .O0 {
                        baseline = contracts
                    } else {
                        #expect(contracts == baseline)
                    }
                }
            }
        }
    }
}
#endif
