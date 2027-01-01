#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct LLVMOptimizationPipelineTests {
    @Test(arguments: [1, 2, 3])
    func optimizedIREliminatesTemporaryStackSlots(optimization: Int) throws {
        let level = try #require(OptimizationLevel(rawValue: optimization))
        let source = """
        fun answer(): Int {
            var result = 20
            result = result + 22
            return result
        }
        """
        let unoptimized = try compileIR(source, level: .O0)
        let optimized = try compileIR(source, level: level)
        let unoptimizedBody = functionBody("answer", in: unoptimized)
        let optimizedBody = functionBody("answer", in: optimized)
        // The per-frame stack-overflow guard's marker escapes via ptrtoint by design.
        func temporaryStackSlots(_ body: [Substring]) -> [Substring] {
            body.filter { $0.contains("alloca ") && !$0.contains("%soe_marker") }
        }
        #expect(!temporaryStackSlots(unoptimizedBody).isEmpty, "The probe must exercise stack-slot promotion.")
        let remainingStackSlots = temporaryStackSlots(optimizedBody)
        #expect(remainingStackSlots.isEmpty, "The new pass manager must eliminate temporary stack slots: \(remainingStackSlots)")

        // LLVM may merge the normal return with the exceptional return in a phi.
        // Require the constant to reach this function's return, not just appear
        // somewhere in the module or as an argument to a particular helper.
        let instructions = optimizedBody.map { $0.trimmingCharacters(in: .whitespaces) }
        let returns = instructions.filter { $0.hasPrefix("ret i64 ") }
        let foldsArithmetic = returns.contains("ret i64 42") || instructions.contains { line in
            guard let phi = line.range(of: " = phi i64 "),
                  line[phi.upperBound...].contains("[ 42,") else { return false }
            return returns.contains("ret i64 \(line[..<phi.lowerBound])")
        }
        #expect(foldsArithmetic)
        #expect(!instructions.contains { $0.contains(" = add ") })
        let hasDataLayout = optimized.contains("target datalayout =")
        #expect(hasDataLayout)
    }

    private func functionBody(_ name: String, in ir: String) -> [Substring] {
        let lines = ir.split(separator: "\n")
        guard let start = lines.firstIndex(where: { $0.hasPrefix("define ") && $0.contains(name) }) else {
            return []
        }
        let end = lines[start...].firstIndex { $0 == "}" } ?? lines.endIndex
        return Array(lines[start ..< end])
    }

    @Test
    func optimizedIRRetainsFinalizedDebugMetadata() throws {
        let ir = try compileIR("fun answer(): Int = 42", level: .O2, debugInfo: true)
        #expect(ir.contains("!DICompileUnit("))
        #expect(ir.contains("isOptimized: true"))
        #expect(ir.contains("!DISubprogram("))
    }

    @Test
    func instructionsAfterRethrowAreSkippedUntilTheNextLabel() throws {
        let interner = StringInterner()
        let types = TypeSystem()
        let arena = KIRArena()
        let condition = arena.appendExpr(.intLiteral(1), type: types.intType)
        let thrown = arena.appendExpr(.intLiteral(7), type: types.intType)
        let deadTail = arena.appendExpr(.temporary(0), type: types.intType)
        let function = KIRFunction(
            symbol: SymbolID(rawValue: 45_000),
            name: interner.intern("rethrowWithDeadTail"),
            params: [],
            returnType: types.unitType,
            body: [
                .constValue(result: condition, value: .intLiteral(1)),
                .constValue(result: thrown, value: .intLiteral(7)),
                .jumpIfEqual(lhs: condition, rhs: condition, target: 1),
                .rethrow(value: thrown),
                .binary(op: .add, lhs: condition, rhs: thrown, result: deadTail),
                .label(1),
                .returnUnit,
            ],
            isSuspend: false,
            isInline: false
        )
        let module = KIRModule(
            files: [KIRFile(fileID: FileID(rawValue: 0), decls: [arena.appendDecl(.function(function))])],
            arena: arena
        )
        let backend = try LLVMBackend(
            target: TargetTriple.hostDefault(),
            optLevel: .O2,
            debugInfo: false,
            diagnostics: DiagnosticEngine()
        )
        let irPath = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".ll").path
        defer { try? FileManager.default.removeItem(atPath: irPath) }

        try backend.emitLLVMIR(module: module, outputIRPath: irPath, interner: interner, typeSystem: types)
        let ir = try String(contentsOfFile: irPath, encoding: .utf8)
        #expect(!ir.isEmpty)
    }

    @Test
    func invalidIRIsRejectedBeforeRunningOptimization() throws {
        let bindings = try #require(LLVMCAPIBindings.loadUsable())
        let context = try #require(bindings.createContext())
        defer { bindings.disposeContext(context) }
        let module = try #require(bindings.createModule(name: "InvalidIR", context: context))
        defer { bindings.disposeModule(module) }
        let integerType = try #require(bindings.int64Type(context: context))
        let functionType = try #require(bindings.functionType(returnType: integerType, parameters: [], isVarArg: false))
        let function = try #require(bindings.addFunction(module: module, name: "missingTerminator", functionType: functionType))
        _ = try #require(bindings.appendBasicBlock(context: context, function: function, name: "entry"))
        try CodegenCriticalSection.withLinuxLLVMProcessLock(target: TargetTriple.hostDefault()) {
            let triple = try #require(bindings.defaultTargetTriple())
            let machine = try #require(bindings.createTargetMachine(triple: triple, optLevel: .O2))
            defer { bindings.disposeTargetMachine(machine) }
            bindings.setTarget(module, triple: triple)
            #expect(bindings.applyTargetMachine(machine, to: module))
            let message = try #require(bindings.optimizeModule(module, targetMachine: machine, optLevel: .O2))
            #expect(message.contains("Invalid LLVM IR before optimization"))
            #expect(message.contains("terminator"))
            #expect(bindings.optimizeModule(module, targetMachine: machine, optLevel: .O0) == nil)
        }
    }

    @Test
    func invalidPipelineReportsLLVMErrorAndSubsequentOptimizationSucceeds() throws {
        let bindings = try #require(LLVMCAPIBindings.loadUsable())
        let context = try #require(bindings.createContext())
        defer { bindings.disposeContext(context) }
        let module = try #require(bindings.createModule(name: "PassErrors", context: context))
        defer { bindings.disposeModule(module) }
        try CodegenCriticalSection.withLinuxLLVMProcessLock(target: TargetTriple.hostDefault()) {
            let triple = try #require(bindings.defaultTargetTriple())
            let machine = try #require(bindings.createTargetMachine(triple: triple, optLevel: .O2))
            defer { bindings.disposeTargetMachine(machine) }
            bindings.setTarget(module, triple: triple)
            #expect(bindings.applyTargetMachine(machine, to: module))

            let message = try #require(bindings.runPassPipeline(
                "kswiftk-invalid-pass", module: module, targetMachine: machine
            ))
            #expect(message.contains("kswiftk-invalid-pass"))
            #expect(bindings.optimizeModule(module, targetMachine: machine, optLevel: .O2) == nil)
        }
    }

    private func compileIR(_ source: String, level: OptimizationLevel, debugInfo: Bool = false) throws -> String {
        var ir = ""
        try withTemporaryFile(contents: source) { path in
            let outputPath = FileManager.default.temporaryDirectory
                .appendingPathComponent("optimization-\(UUID().uuidString).ll").path
            defer { try? FileManager.default.removeItem(atPath: outputPath) }
            let options = CompilerOptions(
                moduleName: "OptimizationProbe", inputs: [path], outputPath: outputPath,
                emit: .llvmIR, target: TargetTriple.hostDefault(), optLevel: level,
                debugInfo: debugInfo, includeStdlib: false
            )
            let context = CompilationContext(
                options: options, sourceManager: SourceManager(),
                diagnostics: DiagnosticEngine(), interner: StringInterner()
            )
            try runToKIR(context)
            try LoweringPhase().run(context)
            try CodegenPhase().run(context)
            let generatedPath = try #require(context.generatedLLVMIRPath)
            ir = try String(contentsOfFile: generatedPath, encoding: .utf8)
        }
        return ir
    }
}
#endif
