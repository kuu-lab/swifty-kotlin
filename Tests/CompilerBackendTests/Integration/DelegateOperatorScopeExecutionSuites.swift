@testable import CompilerCore
import TestStdlibCache
import Testing

@Suite(.serialized)
struct PropertyDelegateExtensionScopeExecutionTests {
    @Test
    func memberExtensionGetValueInDelegatingClass() throws {
        TestStdlibCache.shared.prepare()
        let source = """
        import kotlin.reflect.KProperty

        class Delegate {
        }

        class A {
            operator fun Delegate.getValue(t: Any?, p: KProperty<*>): Int = 1
            val prop: Int by Delegate()
        }

        fun box(): String {
            return if (A().prop == 1) "OK" else "fail"
        }

        fun main() {
            print(box())
        }
        """
        try compileAndRunKotlinSources(
            [source],
            expectedOutput: "OK", moduleName: "KUU2135MemberExtensionDelegate",
            allowDefaultStdlibLibrary: true,
            optLevel: .O0,
            expectedStderr: "", requireNoCompilerDiagnostics: true
        )
    }

    @Test
    func lazyWithoutShadowingExtensions() throws {
        TestStdlibCache.shared.prepare()
        try compileAndRunKotlinSources(
            [diffCaseSource("lazy_shadow_control.kt")],
            expectedOutput: "true\n", moduleName: "KUU2008UnshadowedLazyControl",
            allowDefaultStdlibLibrary: true,
            optLevel: .O0,
            expectedStderr: "", requireNoCompilerDiagnostics: true
        )
    }

    @Test
    func inapplicableMemberExtensionDoesNotHideLazy() throws {
        TestStdlibCache.shared.prepare()
        try compileAndRunKotlinSources(
            [diffCaseSource("lazy_delegate_inapplicable_member_extension.kt")],
            expectedOutput: "true\n", moduleName: "KUU2008LazyDelegate",
            allowDefaultStdlibLibrary: true,
            optLevel: .O0,
            expectedStderr: "", requireNoCompilerDiagnostics: true
        )
    }

    @Test
    func applicableMembersWinAndInapplicableScopesFallThrough() throws {
        TestStdlibCache.shared.prepare()
        try compileAndRunKotlinSources(
            [diffCaseSource("lazy_delegate_extension_scope_controls.kt")],
            expectedOutput: "true\n41\n42\n42\n43\n", moduleName: "KUU2008DelegateControls",
            allowDefaultStdlibLibrary: true,
            optLevel: .O0,
            expectedStderr: "", requireNoCompilerDiagnostics: true
        )
    }
}

@Suite(.serialized)
struct LocalOperatorDelegateExecutionTests {
    @Test
    func localOperatorWinsOverOuterExtension() throws {
        TestStdlibCache.shared.prepare()
        try compileAndRunKotlinSources(
            [diffCaseSource("local_operator_delegate_priority.kt")],
            expectedOutput: "2\n", moduleName: "KUU2023LocalOperatorPriority",
            allowDefaultStdlibLibrary: true,
            optLevel: .O0,
            expectedStderr: "", requireNoCompilerDiagnostics: true
        )
    }

    @Test
    func localOnlyAndConventionControls() throws {
        TestStdlibCache.shared.prepare()
        try compileAndRunKotlinSources(
            [diffCaseSource("local_operator_delegate_controls.kt")],
            expectedOutput: "3\n1\n4\n1\n9\n8\n13\n14\n", moduleName: "KUU2023LocalOperatorControls",
            allowDefaultStdlibLibrary: true,
            optLevel: .O0,
            expectedStderr: "", requireNoCompilerDiagnostics: true
        )
    }

    @Test
    func capturedOperatorsAcrossDirectAndNestedAccesses() throws {
        TestStdlibCache.shared.prepare()
        try compileAndRunKotlinSources(
            [diffCaseSource("local_operator_delegate_captures.kt")],
            expectedOutput: "40\n50\n52\n52\n52\n40\n40\n1\n2\n2\n", moduleName: "KUU2023LocalOperatorCaptures",
            allowDefaultStdlibLibrary: true,
            optLevel: .O0,
            expectedStderr: "", requireNoCompilerDiagnostics: true
        )
    }
}
