import Testing

extension StdlibArtifactRegressionTests {
    @Test(arguments: [false, true], [0, 2])
    func testKClassConstructors(useArtifact: Bool, optimization: Int) throws {
        try assertStdlibArtifactDiffCase(
            "kclass_constructors.kt",
            moduleName: "KClassConstructors",
            expected: "1\n42\n1\n1\n1\n1\n1\n1\ntrue\nfunction\nfunction\ntrue\nfunction\n",
            useArtifact: useArtifact,
            optimization: optimization,
            checkEmptyStderr: true
        )
    }
}
