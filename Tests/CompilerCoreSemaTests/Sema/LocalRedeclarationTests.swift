@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct LocalRedeclarationTests {
    @Test
    func sameScopeLocalValuesAndClassifiersCannotRedeclareNames() throws {
        let source = """
        fun duplicateVals() {
            val x = 1
            val x = 2
        }
        fun duplicateValAndVar() {
            val x = 1
            var x = 2
        }
        fun duplicateVarAndVal() {
            var x = 1
            val x = 2
        }
        fun duplicateValueAndClass() {
            val Local = 1
            class Local
        }
        """

        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-0001", atLeast: true)], includeStdlib: false, allowDefaultStdlibLibrary: false)

        let conflicts = ctx.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-SEMA-0001" && $0.message.contains("Conflicting local declarations")
        }
        #expect(conflicts.count == 4, "Expected one diagnostic for each redeclaration, got \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func nestedShadowingAndLocalFunctionNameSharingRemainValid() throws {
        let source = """
        fun main() {
            val x = 1
            if (true) {
                val x = 2
            }
            fun x() = 2
        }
        """

        let ctx = try semaContext(from: source, includeStdlib: false, allowDefaultStdlibLibrary: false)

        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func separateTopLevelAccessorBodiesHaveIndependentLocalScopes() throws {
        let source = """
        val first: Int
            get() {
                val value = 1
                return value
            }
        val second: Int
            get() {
                val value = 2
                return value
            }
        """

        let ctx = try semaContext(from: source, includeStdlib: false, allowDefaultStdlibLibrary: false)

        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
    }
}
