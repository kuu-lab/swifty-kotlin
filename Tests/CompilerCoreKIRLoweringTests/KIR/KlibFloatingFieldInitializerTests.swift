@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct KlibFloatingFieldInitializerTests {
    @Test
    func importedConstructorOmitsPositiveZeroAndStoresNegativeZero() throws {
        let fixture = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("CompilerCoreTests/Klib/Fixtures/Kotlin2_4_21/floating-field-initializers.klib")

        try withTemporaryFile(contents: """
        import klibfieldinitializers.FloatingFieldInitializers
        fun main() { FloatingFieldInitializers() }
        """) { path in
            let context = makeCompilationContext(
                inputs: [path],
                searchPaths: [fixture.path],
                includeStdlib: false
            )
            try runToKIR(context)
            let sema = try #require(context.sema)
            let module = try #require(context.kir)
            let constructor = try #require(findAllKIRFunctions(in: module).first {
                context.interner.resolve($0.name) == "<init>"
            })
            let storedValues = constructor.body.compactMap { instruction -> KIRExprID? in
                guard case let .call(_, callee, arguments, _, _, _, _, _) = instruction,
                      context.interner.resolve(callee) == "kk_array_set"
                else { return nil }
                return arguments.last
            }
            #expect(storedValues.count == 2)
            let constants = Dictionary(uniqueKeysWithValues: constructor.body.compactMap {
                instruction -> (KIRExprID, KIRExprKind)? in
                guard case let .constValue(result, value) = instruction else { return nil }
                return (result, value)
            })
            let negatedTypes = constructor.body.compactMap { instruction -> TypeID? in
                guard case let .binary(.multiply, lhs, rhs, result) = instruction,
                      storedValues.contains(result)
                else { return nil }
                switch (constants[lhs], constants[rhs]) {
                case let (.floatLiteral(value), .floatLiteral(-1)) where value.bitPattern == 0:
                    return sema.types.floatType
                case let (.doubleLiteral(value), .doubleLiteral(-1)) where value.bitPattern == 0:
                    return sema.types.doubleType
                default:
                    return nil
                }
            }
            #expect(Set(negatedTypes) == [sema.types.floatType, sema.types.doubleType])

            try LoweringPhase().run(context)
            #expect(context.errorDiagnostics.isEmpty)
        }
    }
}
