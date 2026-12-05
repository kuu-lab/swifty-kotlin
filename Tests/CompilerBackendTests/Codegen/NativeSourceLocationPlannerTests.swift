#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct NativeSourceLocationPlannerTests {

    @Test
    func leanPlanPreservesLocationPoliciesForAlignedAndMisalignedTables() {
        let primaryFile = FileID(rawValue: 0)
        let functionFile = FileID(rawValue: 1)
        let functionRange = sourceRange(file: functionFile, offset: 20)
        let instructionRange = sourceRange(file: primaryFile, offset: 5)

        let aligned = LeanNativeSourceLocationPlanner.plan(
            functionRange: functionRange,
            instructionRanges: [instructionRange],
            bodyCount: 1,
            sourceManagerAvailable: true,
            debugFileIDs: Set([primaryFile, functionFile])
        )
        #expect(aligned.functionPosition == .function)
        #expect(aligned.functionFile == .function)
        #expect(aligned.instructions[0].debugPosition == .instruction)
        #expect(aligned.instructions[0].localVariablePosition == .instruction)
        #expect(aligned.instructions[0].runtimeStackTracePosition == .instruction)
        #expect(aligned.instructions[0].localVariableFile == .instruction)

        let misaligned = LeanNativeSourceLocationPlanner.plan(
            functionRange: functionRange,
            instructionRanges: [instructionRange],
            bodyCount: 2,
            sourceManagerAvailable: true,
            debugFileIDs: Set([primaryFile, functionFile])
        )
        #expect(misaligned.instructions[0].debugPosition == .function)
        #expect(misaligned.instructions[0].localVariablePosition == .function)
        #expect(misaligned.instructions[0].runtimeStackTracePosition == .none)
        #expect(misaligned.instructions[0].localVariableFile == .defaultFile)
    }

    @Test
    func misalignedPositionTableEmitsFunctionDebugRangeAndDefaultLocalFile() throws {
        let bindings = try #require(LLVMCAPIBindings.loadUsable())
        guard bindings.debugInfoAvailable, bindings.debugLocationAvailable,
              bindings.localVariableAvailable
        else {
            return
        }

        let sourceManager = SourceManager()
        let primaryFile = sourceManager.addFile(
            path: "/tmp/NativeLocationPrimary.kt",
            contents: Data("first\nsecond\n".utf8)
        )
        let functionContents = "first\nsecond\nfun mismatch()\n"
        let functionFile = sourceManager.addFile(
            path: "/tmp/NativeLocationFunction.kt",
            contents: Data(functionContents.utf8)
        )
        let functionOffset = "first\nsecond\n".utf8.count
        let functionRange = sourceRange(file: functionFile, offset: functionOffset, length: 15)
        let instructionRange = sourceRange(file: functionFile, offset: 0)

        let interner = StringInterner()
        let types = TypeSystem()
        let arena = KIRArena()
        let value = arena.appendExpr(.intLiteral(42))
        let local = arena.appendExpr(.symbolRef(SymbolID(rawValue: 9002)))
        let function = KIRFunction(
            symbol: SymbolID(rawValue: 9001),
            name: interner.intern("mismatch"),
            params: [],
            returnType: types.unitType,
            body: [
                .constValue(result: value, value: .intLiteral(42)),
                .constValue(result: local, value: .symbolRef(SymbolID(rawValue: 9002))),
                .returnValue(value),
            ],
            isSuspend: false,
            isInline: false,
            sourceRange: functionRange,
            instructionLocations: [functionRange, functionRange, functionRange]
        )
        let functionDecl = arena.appendDecl(.function(function))
        arena.transformFunctions { original in
            var changed = original
            changed.instructionLocations = [instructionRange]
            return changed
        }
        let module = KIRModule(
            files: [
                KIRFile(fileID: primaryFile, decls: []),
                KIRFile(fileID: functionFile, decls: [functionDecl]),
            ],
            arena: arena
        )
        let backend = try LLVMBackend(
            target: CompilerTestSupport.defaultTargetTriple(),
            optLevel: .O0,
            debugInfo: true,
            diagnostics: DiagnosticEngine()
        )
        let irPath = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + "_native_location.ll").path
        defer { try? FileManager.default.removeItem(atPath: irPath) }

        try backend.emitLLVMIR(
            module: module,
            outputIRPath: irPath,
            interner: interner,
            typeSystem: types,
            sourceManager: sourceManager
        )

        let ir = try String(contentsOfFile: irPath, encoding: .utf8)
        #expect(ir.contains("DIFile(filename: \"NativeLocationPrimary.kt\""))
        #expect(ir.contains("DIFile(filename: \"NativeLocationFunction.kt\""))
        #expect(ir.contains("!DILocation(line: 3,"))
        let localVariable = try #require(
            ir.split(separator: "\n").map(String.init).first { $0.contains("!DILocalVariable(") }
        )
        #expect(localVariable.contains("line: 3"))
        let fileMarker = try #require(localVariable.range(of: "file: !"))
        let fileID = localVariable[fileMarker.upperBound...].prefix(while: \.isNumber)
        #expect(!fileID.isEmpty)
        #expect(ir.contains("!\(fileID) = !DIFile(filename: \"NativeLocationPrimary.kt\""))
    }

    @Test
    func runtimeStackTraceUsesPerInstructionFilesAcrossSourceFiles() throws {
        let helperSource = """
        package trace_locations

        fun explode() {
            throw Exception("boom")
        }
        """
        let mainSource = """
        package trace_locations

        fun main() {
            try { explode() } catch (e: Exception) {
                println(e.stackTraceToString())
            }
        }
        """

        try withTemporaryFiles(contents: [helperSource, mainSource]) { paths in
            let helperFile = URL(fileURLWithPath: paths[0]).lastPathComponent
            let mainFile = URL(fileURLWithPath: paths[1]).lastPathComponent
            let helperFacade = URL(fileURLWithPath: helperFile)
                .deletingPathExtension().lastPathComponent + "Kt"
            let mainFacade = URL(fileURLWithPath: mainFile)
                .deletingPathExtension().lastPathComponent + "Kt"
            let outputBase = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString).path
            defer { try? FileManager.default.removeItem(atPath: outputBase) }

            let options = makeTestOptions(
                moduleName: "NativeSourceLocationStackTrace",
                inputs: paths,
                outputPath: outputBase,
                emit: .executable
            )
            let context = CompilationContext(
                options: options,
                sourceManager: SourceManager(),
                diagnostics: DiagnosticEngine(),
                interner: StringInterner()
            )
            try runToKIR(context)
            try LoweringPhase().run(context)
            try CodegenPhase().run(context)
            try LinkPhase().run(context)

            let result = try CommandRunner.run(executable: outputBase, arguments: [])
            let expected = "java.lang.Exception: boom\n"
                + "\tat trace_locations.\(helperFacade).explode(\(helperFile):4)\n"
                + "\tat trace_locations.\(mainFacade).main(\(mainFile):4)\n"
            #expect(result.stdout == expected)
        }
    }

}

private func sourceRange(file: FileID, offset: Int, length: Int = 1) -> SourceRange {
    SourceRange(
        start: SourceLocation(file: file, offset: offset),
        end: SourceLocation(file: file, offset: offset + length)
    )
}
#endif
