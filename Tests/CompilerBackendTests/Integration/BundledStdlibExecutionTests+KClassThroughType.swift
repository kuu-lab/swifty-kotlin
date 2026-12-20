@testable import CompilerCore
import Foundation
import Testing

extension BundledStdlibExecutionTests {
    @Test
    func supertypesNestedClassesAndFlags() throws {
        try compileAndRunKotlin(
            try diffCaseSource("kclass_supertypes_nested_flags.kt", file: #filePath),
            expectedOutput: """
            3
            2
            3
            2
            [P, I1, I2]
            [kotlin.Number, kotlin.Comparable<kotlin.Int>, java.io.Serializable]
            [I1, kotlin.Any]
            [Nested, Inn]
            [Companion]
            PUBLIC
            true
            true
            true
            true
            false
            """ + "\n",
            moduleName: "KUU1983SupertypesNestedClassesAndFlags",
            allowDefaultStdlibLibrary: true
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test
    func kTypeClassifierKClassCastControls() throws {
        let classifiers = ["java.io.Serializable", "kotlin.Any", "kotlin.String", "ClassifierBase", "kotlin.String"]
        let expected = classifiers.map { "true\ntrue\n" + String(repeating: $0 + "\n", count: 4) }.joined()
            + "false\nnull\nnull\nfalse\nnull\nClassCastException\nfalse\nClassCastException\n"
        try compileAndRunKotlin(
            try diffCaseSource("ktype_classifier_kclass_cast_controls.kt", file: #filePath),
            expectedOutput: expected,
            moduleName: "KUU1990ClassifierCastControls",
            allowDefaultStdlibLibrary: true
        )
    }
}
