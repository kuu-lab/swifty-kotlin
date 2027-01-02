@testable import CompilerBackend
@testable import CompilerCore
import JVMFrontend
import Foundation
import Testing

#if canImport(Testing)
@Suite
struct JVMMethodParametersTests {
    @Test
    func encodesNamesAndAccessFlagsInClassfileOrder() throws {
        let pool = JVMConstantPool()
        for index in 1 ... 256 {
            _ = try pool.utf8("existing\(index)")
        }
        let parameters = [
            JVMMethodParameter("ascii", access: 0x0010),
            JVMMethodParameter("引数😀．\u{0}", access: 0x1000),
            JVMMethodParameter("period.\u{301}", access: 0x8000),
            JVMMethodParameter("semi;colon"),
            JVMMethodParameter("left[bracket"),
            JVMMethodParameter("forward/slash"),
            JVMMethodParameter("", access: 0x9000),
            JVMMethodParameter("last", access: 0x8000),
        ]
        let payload = try #require(try JVMClassFile.methodParameters(parameters, pool: pool))
        #expect(Array(payload) == [
            8,
            0x01, 0x01, 0x00, 0x10,
            0x01, 0x02, 0x10, 0x00,
            0x00, 0x00, 0x80, 0x00,
            0x00, 0x00, 0x00, 0x00,
            0x00, 0x00, 0x00, 0x00,
            0x00, 0x00, 0x00, 0x00,
            0x00, 0x00, 0x90, 0x00,
            0x01, 0x03, 0x80, 0x00,
        ])
        #expect(try pool.utf8("ascii") == 0x0101)
        #expect(try pool.utf8("引数😀．\u{0}") == 0x0102)
        #expect(try pool.utf8("last") == 0x0103)
        #expect(try pool.utf8("after") == 0x0104)
    }

    @Test
    func scalarProjectionAPIKeepsNameInternAndAccessOrder() throws {
        let names = ["first", "bad/name", "last"]
        let flags: [UInt16] = [0x0010, 0x1000, 0x8000]
        var trace: [String] = []
        let bytes = try LeanJVMMethodParameters.encode(
            [0, 1, 2],
            name: { index in trace.append("name:\(index)"); return names[index] },
            access: { index in trace.append("access:\(index)"); return flags[index] },
            internName: { name in trace.append("intern:\(name)"); return name == "first" ? 0x0101 : 0x0102 }
        )
        #expect(bytes == [
            3, 0x01, 0x01, 0x00, 0x10, 0, 0, 0x10, 0, 0x01, 0x02, 0x80, 0,
        ])
        #expect(trace == [
            "name:0", "name:1", "name:2",
            "name:0", "intern:first", "access:0",
            "access:1", "name:2", "intern:last", "access:2",
        ])
    }

    @Test
    func scalarProjectionAPIStopsOnInternErrorAndRejectsOverflowBeforeAccess() throws {
        enum Stop: Error { case intern }
        var trace: [String] = []
        #expect(throws: Stop.self) {
            try LeanJVMMethodParameters.encode(
                [0, 1, 2],
                name: { index in trace.append("name:\(index)"); return "name\(index)" },
                access: { index in trace.append("access:\(index)"); return 0 },
                internName: { name in
                    trace.append("intern:\(name)")
                    if name == "name1" { throw Stop.intern }
                    return 1
                }
            )
        }
        #expect(trace == [
            "name:0", "name:1", "name:2",
            "name:0", "intern:name0", "access:0",
            "name:1", "intern:name1",
        ])

        var names = 0
        var accesses = 0
        var interns = 0
        let overflow = #expect(throws: LeanJVMMethodParameters.Failure.self) {
            try LeanJVMMethodParameters.encode(
                Array(0..<256),
                name: { _ in names += 1; return "parameter" },
                access: { _ in accesses += 1; return 0 },
                internName: { _ in interns += 1; return 1 }
            )
        }
        guard case .countOverflow? = overflow else {
            Issue.record("Expected MethodParameters count overflow")
            return
        }
        #expect(names == 256)
        #expect(accesses == 0)
        #expect(interns == 0)
    }

    @Test
    func omitsEmptyAttributeAndEnforcesU1CountBeforeInterning() throws {
        let pool = JVMConstantPool()
        #expect(try JVMClassFile.methodParameters([], pool: pool) == nil)

        let parameters = Array(repeating: JVMMethodParameter("parameter", access: 0x8000), count: 255)
        let payload = try #require(try JVMClassFile.methodParameters(parameters, pool: pool))
        #expect(Array(payload) == [0xFF] + Array(repeating: [0x00, 0x01, 0x80, 0x00], count: 255).flatMap { $0 })

        let overflowPool = JVMConstantPool()
        let overLimit = parameters + [JVMMethodParameter("overflow")]
        let error = #expect(throws: JVMEmissionError.self) {
            try JVMClassFile.methodParameters(overLimit, pool: overflowPool)
        }
        #expect(error?.description == "JVM MethodParameters count exceeds the classfile limit.")
        #expect(try overflowPool.utf8("after") == 1)
    }
}

@Suite
struct LLVMTerminatedBlockEmissionTests {
    @Test(arguments: ["constant", "binary", "unary", "nullAssert"], [false, true])
    func unreachableValuesPreserveTerminators(producer: String, returns: Bool) throws {
        let interner = StringInterner()
        let types = TypeSystem()
        let arena = KIRArena()
        let answer = arena.appendExpr(.intLiteral(42), type: types.intType)
        let deadResult = arena.appendTemporary(type: types.intType)
        let deadInstruction: KIRInstruction
        switch producer {
        case "constant":
            let text = arena.appendExpr(.stringLiteral(interner.intern("unreachable")), type: types.stringType)
            deadInstruction = .constValue(result: text, value: .stringLiteral(interner.intern("unreachable")))
        case "binary":
            deadInstruction = .binary(op: .add, lhs: answer, rhs: answer, result: deadResult)
        case "unary":
            deadInstruction = .unary(op: .unaryPlus, operand: answer, result: deadResult)
        default:
            deadInstruction = .nullAssert(operand: answer, result: deadResult)
        }
        let function = KIRFunction(
            symbol: SymbolID(rawValue: 1), name: interner.intern("answer"), params: [],
            returnType: types.intType,
            body: [
                .constValue(result: answer, value: .intLiteral(42)),
                returns ? .returnValue(answer) : .jump(1),
                deadInstruction,
                .label(1),
                .returnValue(answer),
            ],
            isSuspend: false, isInline: false
        )
        let functionID = arena.appendDecl(.function(function))
        let module = KIRModule(
            files: [KIRFile(fileID: FileID(rawValue: 0), decls: [functionID])], arena: arena
        )
        let backend = try LLVMBackend(
            target: TargetTriple.hostDefault(), optLevel: .O2, debugInfo: false,
            diagnostics: DiagnosticEngine()
        )
        let output = FileManager.default.temporaryDirectory
            .appendingPathComponent("terminated-block-\(UUID().uuidString).ll").path
        defer { try? FileManager.default.removeItem(atPath: output) }

        try backend.emitLLVMIR(module: module, outputIRPath: output, interner: interner, typeSystem: types)
        let ir = try String(contentsOfFile: output, encoding: .utf8)
        #expect(ir.contains("i64 42"))
    }
}
#endif

extension JVMMethodParametersTests {
    @Test
    func emitsOneParameterNamePerConstructorDescriptorEntry() throws {
        let path = "/virtual/Meter.kt"
        let source = """
        class Meter(val offset: Long, val ratio: Double) {
            constructor(offset: Long) : this(offset, 0.0)
        }
        """
        let options = CompilerOptions(
            moduleName: "ConstructorParametersTest",
            inputs: [path],
            outputPath: "/virtual/classes",
            emit: .jvmClass,
            target: .hostDefault(),
            javaParameters: true
        )
        let frontend = CompilerDriver().runFrontend(options: options, inMemorySources: [path: Data(source.utf8)])
        try #require(!frontend.context.diagnostics.hasError, "\(frontend.diagnostics)")
        let program = try #require(frontend.context.jvmProgram)
        let meter = try #require(program.classes.first { $0.name == "Meter" })
        for (descriptor, names) in [("(JD)V", ["offset", "ratio"]), ("(J)V", ["offset"])] {
            let function = try #require(meter.functions.first {
                $0.isConstructor && $0.reference.descriptor == descriptor
            })
            #expect(function.javaParameters.map(\.name) == names)
        }

        let index = JVMClassFile.ClassIndex(program)
        let name = Array("MethodParameters".utf8)
        let attributeNameEntry = Data([1, 0, UInt8(name.count)] + name)
        let named = try JVMClassFile.emit(meter, program: program, javaParameters: true, classIndex: index)
        let unnamed = try JVMClassFile.emit(meter, program: program, classIndex: index)
        #expect(named.range(of: attributeNameEntry) != nil)
        #expect(unnamed.range(of: attributeNameEntry) == nil)
    }
}
