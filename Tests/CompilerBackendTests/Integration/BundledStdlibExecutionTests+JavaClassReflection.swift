@testable import CompilerCore
import Foundation
import Testing

extension BundledStdlibExecutionTests {
    @Test
    func javaClassEnclosingMetadataAndTypeParameterClassifier() throws {
        try compileAndRunKotlin(
            try diffCaseSource("kuu_2746_enclosing_members_and_type_parameter.kt", file: #filePath),
            expectedOutput: """
            true
            true
            true
            true
            methodOwner
            true
            true
            true
            true
            true
            true
            true
            U
            INVARIANT
            false
            true
            """ + "\n",
            moduleName: "KUU2746EnclosingMembersAndTypeParameter",
            allowDefaultStdlibLibrary: true
        )
    }

    @Test
    func javaClassGetDeclaredMethodsAtO0() throws {
        try assertJavaClassGetDeclaredMethods(fromArtifact: true, optimization: 0)
    }

    @Test
    func javaClassGetDeclaredMethodsFromArtifactAtO2() throws {
        try assertJavaClassGetDeclaredMethods(fromArtifact: true, optimization: 2)
    }

    @Test
    func javaClassGetDeclaredMethodAtO0() throws {
        try assertJavaClassGetDeclaredMethod(fromArtifact: true, optimization: 0)
    }

    @Test
    func javaClassGetDeclaredMethodFromArtifactAtO2() throws {
        try assertJavaClassGetDeclaredMethod(fromArtifact: true, optimization: 2)
    }

    private func assertJavaClassGetDeclaredMethods(fromArtifact: Bool, optimization: Int) throws {
        let optLevel = try #require(OptimizationLevel(rawValue: optimization))
        try compileAndRunKotlin(
            try diffCaseSource("kuu_2377_java_class_get_declared_methods.kt", file: #filePath),
            expectedOutput: "true\ntrue\ntrue\n",
            moduleName: "KUU2377JavaClassGetDeclaredMethods",
            allowDefaultStdlibLibrary: fromArtifact,
            optLevel: optLevel
        )
    }

    private func assertJavaClassGetDeclaredMethod(fromArtifact: Bool, optimization: Int) throws {
        let optLevel = try #require(OptimizationLevel(rawValue: optimization))
        try compileAndRunKotlin(
            try diffCaseSource("kuu_2381_java_class_get_declared_method.kt", file: #filePath),
            expectedOutput: "OK\n",
            moduleName: "KUU2381JavaClassGetDeclaredMethod",
            allowDefaultStdlibLibrary: fromArtifact,
            optLevel: optLevel
        )
    }
}
