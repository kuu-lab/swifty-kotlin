#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

private let publishedSecondaryConstructorsEnumFixture = """
enum class A1(val prop1: String) {
    X("asd"),
    Y() {
        override fun f() = super.f() + "#Y"
    },
    Z(5);

    val prop2: String = "const2"
    var prop3: String = ""

    constructor(): this("default") {
        prop3 = "empty"
    }
    constructor(x: Int): this(x.toString()) {
        prop3 = "int"
    }

    open fun f(): String = "$prop1#$prop2#$prop3"
}

enum class A2 {
    X("asd"),
    Y() {
        override fun f() = super.f() + "#Y"
    },
    Z(5);
    val prop1: String
    val prop2: String = "const2"
    var prop3: String = ""

    constructor(arg: String) {
        prop1 = arg
    }
    constructor() {
        prop1 = "default"
        prop3 = "empty"
    }
    constructor(x: Int): this(x.toString()) {
        prop3 = "int"
    }

    open fun f(): String = "$prop1#$prop2#$prop3"
}
fun box(): String {
    val a1x = A1.X
    if (a1x.f() != "asd#const2#") return "fail1: ${a1x.f()}"
    val a1y = A1.Y
    if (a1y.f() != "default#const2#empty#Y") return "fail2: ${a1y.f()}"
    val a1z = A1.Z
    if (a1z.f() != "5#const2#int") return "fail3: ${a1z.f()}"
    val a2x = A2.X
    if (a2x.f() != "asd#const2#") return "fail4: ${a2x.f()}"
    val a2y = A2.Y
    if (a2y.f() != "default#const2#empty#Y") return "fail5: ${a2y.f()}"
    val a2z = A2.Z
    if (a2z.f() != "5#const2#int") return "fail6: ${a2z.f()}"

    return "OK"
}
"""

@Suite
struct CodegenBackendEnumEntryConstructionTests {

    @Test
    func testPublishedFixtureAndControlsAcrossStdlibModes() throws {
        let source = publishedSecondaryConstructorsEnumFixture + """

        enum class MinimalEnum(val value: String) {
            A("a"), B();
            constructor() : this("b")
        }

        enum class PrimaryOnly(val value: Int) { A(1), B(2) }

        class OrdinarySecondary(val value: String) {
            constructor() : this("secondary")
        }

        fun main() {
            if (box() == "OK"
                && MinimalEnum.B.value == "b"
                && PrimaryOnly.A.value == 1
                && PrimaryOnly.B.value == 2
                && OrdinarySecondary().value == "secondary") {
                print("OK")
            } else {
                print("FAIL")
            }
        }
        """

        let configurations: [(useStdlibArtifact: Bool, optimization: Int)] = [
            (useStdlibArtifact: true, optimization: 0),
            (useStdlibArtifact: true, optimization: 2),
            (useStdlibArtifact: false, optimization: 0),
        ]
        for (useStdlibArtifact, optimization) in configurations {
            let level = try #require(OptimizationLevel(rawValue: optimization))
            let stdlibArtifact = useStdlibArtifact ? try testStdlibArtifactPath() : nil
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: directory) }
            let inputPath = directory.appendingPathComponent("fixture.kt").path
            let outputPath = directory.appendingPathComponent("fixture").path
            try source.write(toFile: inputPath, atomically: true, encoding: .utf8)

            let options = CompilerOptions(
                moduleName: "EnumSecondaryConstructors_\(useStdlibArtifact)_O\(optimization)",
                inputs: [inputPath],
                outputPath: outputPath,
                emit: .executable,
                target: defaultTargetTriple(),
                optLevel: level,
                stdlibLibraryPath: stdlibArtifact,
                allowDefaultStdlibLibrary: useStdlibArtifact
            )
            let compilation = makeTestDriver().runForTesting(options: options)
            try assertCompilationSucceeded(
                compilation,
                context: "KUU-2287 source mode=\(useStdlibArtifact), O\(optimization)"
            )

            let result = try CommandRunner.run(executable: outputPath, arguments: [])
            #expect(result.exitCode == 0, "\(result.stderr)")
            #expect(result.stdout == "OK")
        }
    }

}
#endif
