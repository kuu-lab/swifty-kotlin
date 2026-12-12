#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct ConstPropertyValidationTests {
    @Test
    func diagnosesMutableNullableClassConstant() throws {
        _ = try semaContext(from: "class Box { const var invalid: Int? = 1 }", expecting: [
            .error("KSWIFTK-SEMA-0403", containing: "only allowed on top level"),
            .error("KSWIFTK-SEMA-0400", containing: "modifier 'const' is not applicable to 'vars'"),
            .error("KSWIFTK-SEMA-0080", containing: "'const' modifier is not applicable to 'var'"),
            .error("KSWIFTK-SEMA-0082", containing: "type must be a primitive type or String"),
            .error("KSWIFTK-SEMA-0083", containing: "initializer must be a compile-time constant expression"),
        ], includeStdlib: false)
    }

    @Test
    func diagnosesGetterAtAccessorAndNullableTypeAtProperty() throws {
        let source = #"const val invalid: String? get() = "value""#
        let ctx = try semaContext(from: source, expecting: [
            .error("KSWIFTK-SEMA-0081", containing: "cannot have a getter"),
            .error("KSWIFTK-SEMA-0082", containing: "type must be a primitive type or String"),
        ], includeStdlib: false)
        let getter = try #require(source.range(of: "get()"))
        let getterOffset = source[..<getter.lowerBound].utf8.count
        let getterDiagnostic = try #require(ctx.diagnosticsWithCode("KSWIFTK-SEMA-0081", severity: .error).first)
        let typeDiagnostic = try #require(ctx.diagnosticsWithCode("KSWIFTK-SEMA-0082", severity: .error).first)
        #expect(getterDiagnostic.primaryRange?.start.offset == getterOffset)
        #expect(typeDiagnostic.primaryRange?.start.offset == 0)
    }

    @Test
    func diagnosesMissingInitializerWithoutGetter() throws {
        _ = try semaContext(from: "const val missing: Int", expecting: [
            .error("KSWIFTK-SEMA-0081", containing: "'const val' must have an initializer"),
            .error("KSWIFTK-SEMA-0424", containing: "property must be initialized"),
        ], includeStdlib: false)
    }

    @Test
    func acceptsInferredAndAnnotatedConstantsInAllowedPositions() throws {
        _ = try semaContext(from: """
            const val TOP = 1
            object Named { const val VALUE: String = "value" }
            class Box { companion object { const val VALUE: Int = 2 } }
            var ordinary: Int? = 3
            """, includeStdlib: false)
    }
}
#endif
