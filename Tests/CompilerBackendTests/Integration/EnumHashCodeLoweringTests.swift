@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite(.serialized)
struct EnumHashCodeLoweringTests {
    @Test(arguments: [false, true])
    func preservesEnumIdentityAndCustomDispatch(fromLibrary: Bool) throws {
        let producer = """
        package enumhash

        enum class Left {
            A, B;
            fun hashCode(salt: Int): Int = 400 + salt
        }

        enum class Right { A }

        class Custom {
            override fun hashCode(): Int = 789
        }
        """
        let consumer = """
        package enumhash

        fun leftHash(value: Left): Int = value.hashCode()
        fun rightHash(value: Right): Int = value.hashCode()
        fun overloadedHash(value: Left): Int = value.hashCode(7)
        fun customHash(value: Custom): Int = value.hashCode()

        fun main() {
            val left = Left.A
            val right = Right.A
            val erasedLeft: Any = left
            val erasedRight: Any = right
            println(leftHash(left) == erasedLeft.hashCode())
            println(rightHash(right) == erasedRight.hashCode())
            println(left.ordinal == right.ordinal && leftHash(left) != rightHash(right))
            println(leftHash(left) != leftHash(Left.B))
            println(overloadedHash(left))
            println(customHash(Custom()))
        }
        """

        if fromLibrary {
            try withCompiledLibrary(source: producer, moduleName: "EnumHashProducer") { library in
                try checkConsumer(
                    sources: [consumer],
                    searchPaths: [library],
                    stdlib: testStdlibArtifactPath()
                )
            }
        } else {
            try checkConsumer(sources: [producer, consumer], searchPaths: [], stdlib: nil)
        }
    }

    private func checkConsumer(sources: [String], searchPaths: [String], stdlib: String?) throws {
        try withTemporaryFiles(contents: sources) { paths in
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: directory) }
            let output = directory.appendingPathComponent("consumer").path
            let context = makeCompilationContext(
                inputs: paths,
                moduleName: "EnumHashConsumer",
                emit: .executable,
                outputPath: output,
                searchPaths: searchPaths,
                includeStdlib: true,
                stdlibLibraryPath: stdlib,
                allowDefaultStdlibLibrary: false
            )
            try runToKIR(context)
            try assertNoDiagnosticErrors(context)
            let module = try #require(context.kir)
            let sema = try #require(context.sema)
            let interner = context.interner
            let functions = findAllKIRFunctions(in: module)
            let enumHash = interner.intern("kk_enum_hash_code")
            let unboxInt = interner.intern("kk_unbox_int")
            for (functionName, className) in [("leftHash", "Left"), ("rightHash", "Right")] {
                let function = try #require(functions.first { interner.resolve($0.name) == functionName })
                let enumSymbol = try #require(sema.symbols.lookup(fqName: ["enumhash", className].map(interner.intern)))
                let classID = RuntimeTypeCheckToken.stableNominalTypeID(symbol: enumSymbol, sema: sema, interner: interner)
                let enumHashCalls = function.body.compactMap { instruction -> [KIRExprID]? in
                    guard case let .call(_, callee, arguments, _, _, _, _, _) = instruction,
                          callee == enumHash else { return nil }
                    return arguments
                }
                try #require(enumHashCalls.count == 1)
                let callArguments = enumHashCalls[0]
                try #require(callArguments.count == 2)
                #expect(function.body.contains {
                    if case let .call(_, callee, arguments, result, _, _, _, _) = $0 {
                        return callee == unboxInt && arguments.count == 1 && result == callArguments[0]
                    }
                    return false
                })
                #expect(function.body.contains {
                    if case let .constValue(result, .intLiteral(value)) = $0 {
                        return result == callArguments[1] && value == classID
                    }
                    return false
                })
            }
            for functionName in ["overloadedHash", "customHash"] {
                let function = try #require(functions.first { interner.resolve($0.name) == functionName })
                #expect(!extractCallees(from: function.body, interner: interner).contains("kk_enum_hash_code"))
            }

            try LoweringPhase().run(context)
            try CodegenPhase().run(context)
            try LinkPhase().run(context)
            let result = try CommandRunner.run(executable: output, arguments: [])
            #expect(result.exitCode == 0, "\(result.stderr)")
            #expect(result.stdout == "true\ntrue\ntrue\ntrue\n407\n789\n")
        }
    }
}
