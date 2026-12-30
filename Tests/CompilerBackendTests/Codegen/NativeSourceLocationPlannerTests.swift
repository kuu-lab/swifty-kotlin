#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct NativeSourceLocationPlannerTests {

    @Test
    func stackTraceLocationCachePreservesFileAndLineAcrossRepeatedPositions() throws {
        try #require(loadBundledLeanRuntime())
        let sourceManager = SourceManager()
        let first = sourceManager.addFile(
            path: "/tmp/trace/First.kt", contents: Data("é\r\n日本語\nlast".utf8)
        )
        let second = sourceManager.addFile(
            path: "/tmp/trace/Second.kt", contents: Data("first\nsecond".utf8)
        )
        let positions = [
            SourceLocation(file: first, offset: 0),
            SourceLocation(file: first, offset: 0),
            SourceLocation(file: first, offset: 4),
            SourceLocation(file: first, offset: 4),
            SourceLocation(file: second, offset: 4),
            SourceLocation(file: second, offset: 6),
            SourceLocation(file: first, offset: 4),
            SourceLocation(file: .invalid, offset: 8),
            SourceLocation(file: .invalid, offset: 8),
            SourceLocation(file: first, offset: Int.max),
        ]
        var cache = NativeStackTraceLocationCache(sourceManager: sourceManager)
        for position in positions {
            let line = sourceManager.lineColumn(of: position).line
            let fileName = URL(fileURLWithPath: sourceManager.path(of: position.file)).lastPathComponent
            #expect(cache.lookup(position) == .init(fileName: fileName, line: line))
        }
        // Each function owns its own cache and source manager identity.
        let otherManager = SourceManager()
        let other = otherManager.addFile(path: "/tmp/Other.kt", contents: Data("line".utf8))
        var otherCache = NativeStackTraceLocationCache(sourceManager: otherManager)
        #expect(other == first)
        #expect(otherCache.lookup(.init(file: other, offset: 0)) == .init(fileName: "Other.kt", line: 1))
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
        let functionContents = "first\nsecond\n  fun mismatch()\n"
        let functionFile = sourceManager.addFile(
            path: "/tmp/NativeLocationFunction.kt",
            contents: Data(functionContents.utf8)
        )
        let functionOffset = "first\nsecond\n  ".utf8.count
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
        let otherRange = sourceRange(file: primaryFile, offset: "first\n".utf8.count)
        let otherDecl = arena.appendDecl(.function(KIRFunction(
            symbol: SymbolID(rawValue: 9003), name: interner.intern("otherLocation"),
            params: [], returnType: types.unitType, body: [.returnUnit],
            isSuspend: false, isInline: false, sourceRange: otherRange,
            instructionLocations: [otherRange]
        )))
        let nominalDecl = arena.appendDecl(.nominalType(KIRNominalType(symbol: SymbolID(rawValue: 9004))))
        let excludedDecl = arena.appendDecl(.function(KIRFunction(
            symbol: SymbolID(rawValue: 9005), name: interner.intern("excludedLocation"),
            params: [], returnType: types.unitType, body: [.returnUnit],
            isSuspend: false, isInline: true, isInlineOnly: true,
            sourceRange: otherRange, instructionLocations: [otherRange]
        )))
        let module = KIRModule(
            files: [
                KIRFile(fileID: primaryFile, decls: [otherDecl, nominalDecl, excludedDecl]),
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
        #expect(ir.contains("!DILocation(line: 3, column: 3,"))
        let localVariable = try #require(
            ir.split(separator: "\n").map(String.init).first { $0.contains("!DILocalVariable(") }
        )
        #expect(localVariable.contains("line: 3"))
        let fileMarker = try #require(localVariable.range(of: "file: !"))
        let fileID = localVariable[fileMarker.upperBound...].prefix(while: \.isNumber)
        #expect(!fileID.isEmpty)
        #expect(ir.contains("!\(fileID) = !DIFile(filename: \"NativeLocationPrimary.kt\""))
        let otherSubprogram = try #require(ir.split(separator: "\n").first {
            $0.contains("!DISubprogram(name: \"otherLocation\"")
        })
        #expect(otherSubprogram.contains("line: 2,"))
        let otherFileMarker = try #require(otherSubprogram.range(of: "file: !"))
        let otherFileID = otherSubprogram[otherFileMarker.upperBound...].prefix(while: \.isNumber)
        #expect(!otherFileID.isEmpty)
        #expect(ir.contains("!\(otherFileID) = !DIFile(filename: \"NativeLocationPrimary.kt\""))
        #expect(!ir.contains("!DISubprogram(name: \"excludedLocation\""))
    }

    @Test(arguments: [false, true], [false, true])
    func reachableLabelAfterRethrowPreservesStackTraceLocation(distinctLabel: Bool, debug: Bool) throws {
        let interner = StringInterner()
        let types = TypeSystem()
        let arena = KIRArena()
        let sourceManager = SourceManager()
        let file = sourceManager.addFile(
            path: "/tmp/LabelLocation.kt", contents: Data("first\nsecond\nthird\n".utf8)
        )
        let first = sourceRange(file: file, offset: 0)
        let second = sourceRange(file: file, offset: 6)
        let label = distinctLabel ? sourceRange(file: file, offset: 13) : second
        let parameter = SymbolID(rawValue: 9101)
        let condition = arena.appendExpr(.symbolRef(parameter), type: types.intType)
        let zero = arena.appendExpr(.intLiteral(0), type: types.intType)
        let thrown = arena.appendExpr(.intLiteral(7), type: types.anyType)
        let function = KIRFunction(
            symbol: SymbolID(rawValue: 9100), name: interner.intern("labelLocation"),
            params: [KIRParameter(symbol: parameter, type: types.intType)], returnType: types.unitType,
            body: [
                .jumpIfEqual(lhs: condition, rhs: zero, target: 1),
                .rethrow(value: thrown),
                .label(1),
                .returnUnit,
            ], isSuspend: false, isInline: false,
            sourceRange: first, instructionLocations: [first, second, label, label]
        )
        let module = KIRModule(
            files: [KIRFile(fileID: file, decls: [arena.appendDecl(.function(function))])], arena: arena
        )
        let backend = try LLVMBackend(
            target: CompilerTestSupport.defaultTargetTriple(),
            optLevel: .O2, debugInfo: debug, diagnostics: DiagnosticEngine()
        )
        let irPath = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + "_label_location.ll").path
        defer { try? FileManager.default.removeItem(atPath: irPath) }

        // O2 verifies the input module before optimizing, including all
        // instructions in the terminated predecessor.
        try backend.emitLLVMIR(
            module: module, outputIRPath: irPath, interner: interner, typeSystem: types,
            sourceManager: sourceManager
        )
        let ir = try String(contentsOfFile: irPath, encoding: .utf8)
        let location = try runtimeABICallee("runtime_stack_trace_set_location")
        let locationCalls = ir.split(separator: "\n").filter {
            $0.contains("call ") && $0.contains("@\(location)(")
        }
        #expect(locationCalls.contains { $0.contains(", i64 2)") })
        #expect(locationCalls.contains { $0.contains(", i64 3)") } == distinctLabel)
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
