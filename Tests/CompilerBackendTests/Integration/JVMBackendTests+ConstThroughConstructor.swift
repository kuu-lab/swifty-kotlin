#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: ["companion_property_callable_reference", "const_val_references_and_infix", "interface_companion", "constPropertyCallerArityContracts", "constPropertyInitialization", "object_const_val_no_lazy_init", "constPropertyReflectionFields"], [EmitMode.jvmClass, .jvmJar])
    func constPropertiesUseFieldsWithoutCompanionGetters(name: String, mode: EmitMode) throws {
        let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/JVMOwnStdlib")
        let source = try fixtureOrDiffCaseSource(fixtures, name)
        let expected = try String(contentsOf: fixtures.appendingPathComponent(name + ".out"), encoding: .utf8)
        try withWorkspace { root in
            try runRuntimeParity(source, expected: expected, mode: mode, root: root)
            let candidate = root.appendingPathComponent(mode == .jvmJar ? "own.jar" : "own-classes")
            let cross = try java(["-cp", candidate.path + ":" + m11Runtime(), "HelloKt"])
            #expect(cross.stdout == expected)
            #expect(cross.stderr.isEmpty)
        }
    }

    @Test
    func constFieldOwnersAndAccessorAbsenceMatchKotlin() throws {
        let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/JVMOwnStdlib")
        let source = try String(contentsOf: fixtures.appendingPathComponent("constPropertyCallerArityContracts.kt"), encoding: .utf8)
        try withWorkspace { root in
            let library = try ownStdlibLibrary()
            let app = try m22Build(root: root, sources: [("hello.kt", source)], name: "fields.jar", mode: .jvmJar, classpath: [library.path])
            try #require(app.1 == 0, "\(app.2.map(\.message))")
            let expectedFields = [
                "ConstInterface": true, "ConstInterface$Named": true,
                "ConstObject": true, "ConstClass": true, "ConstClass$Named": false,
            ]
            for (owner, present) in expectedFields {
                let output = try jvmTool("javap", ["-p", "-cp", app.0.path, owner], root: root).stdout
                #expect(output.contains("public static final int X;") == present, "\(owner): \(output)")
                #expect(!output.contains("getX("), "Const properties have no getter: \(owner)")
            }
            let facade = try jvmTool("javap", ["-p", "-cp", app.0.path, "HelloKt"], root: root).stdout
            #expect(facade.contains("public static final int TOP;"))
            #expect(!facade.contains("getTOP("))
            for (owner, present) in ["PrivateInterface": false, "PrivateInterface$Named": true, "PrivateClass": true, "PrivateClass$Companion": false] {
                let output = try jvmTool("javap", ["-p", "-cp", app.0.path, owner], root: root).stdout
                #expect(output.contains("private static final java.lang.String SECRET;") == present, "\(owner): \(output)")
            }
        }
    }
}

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func constantStringConcatenationFoldsToInternedLiteral(mode: EmitMode) throws {
        let source = """
        const val C = "cd"
        val plainVal = "ab"
        object O { const val OC = "oc" }
        fun box(): Any = "abc"
        fun main() {
            println("ab" + "c" === "abc")
            println("a" + 'b' === "ab")
            println("a" + 5 === "a5")
            println("a" + true === "atrue")
            println("" + null === "null")
            println("x" + "y" + "z" === "xyz")
            println("a" + 1.5 === "a1.5")
            println("a" + 1.5f === "a1.5")
            println("x" + C === "xcd")
            println("x" + O.OC === "xoc")
            println("p" + "${5}" === "p5")
            val dyn = "ab" + "c"
            println(dyn === "abc")
            println(box() === dyn)
            println("a".plus("b") === "ab")
            println('a' + "bc" === "abc")
            println('a'.plus("bc") === "abc")
            val rt = "ab"
            println(rt + "c" === "abc")
            println("x" + plainVal === "xab")
            var v = "ab"
            println("x" + v === "xab")
            println("intern" === "intern")
        }
        """
        try assertJVMOutput(source, expected: "true\ntrue\ntrue\ntrue\ntrue\ntrue\ntrue\ntrue\ntrue\ntrue\ntrue\ntrue\ntrue\ntrue\nfalse\nfalse\nfalse\nfalse\nfalse\ntrue\n", mode: mode)
    }
}

extension JVMBackendTests {
    @Test
    func objectInitializerIgnoresUnrelatedSecondaryConstructorParameters() throws {
        let source = """
        interface Listener { fun signal() }
        class Entry {
            constructor()
            constructor(other: String, extra: String) { if (other == extra) changes = 8 }
            var changes = 0
            val callback = object : Listener {
                override fun signal() { changes += 1 }
            }
        }
        fun main() {
            val first = Entry()
            val second = Entry("a", "b")
            first.callback.signal()
            second.callback.signal()
            second.callback.signal()
            println(first.changes)
            println(second.changes)
        }
        """
        try assertJVMOutput(source, expected: "1\n2\n", moduleName: "M22", inputName: "Main.kt", mainClass: "MainKt", useJarLauncher: false, javaOptions: ["-Xverify:all"])
    }
}
#endif
