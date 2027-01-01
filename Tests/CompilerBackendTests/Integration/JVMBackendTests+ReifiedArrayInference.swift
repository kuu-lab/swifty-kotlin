#if canImport(Testing)
import Testing

@testable import CompilerCore

extension JVMBackendTests {
    @Test
    func reifiedArrayFactoriesRejectIncomparableArrayBounds() throws {
        try withWorkspace { root in
            let source = """
            fun mixed(x: IntArray, y: BooleanArray) = arrayOf(x, y)
            fun nested(x: Array<Int>, y: Array<String>, z: IntArray): String {
                val value = arrayOf(x, y, z)
                return value.contentDeepToString()
            }
            """
            let (status, diagnostics) = try compile(source, root: root)
            let errors = diagnostics.filter { $0.severity == .error }
            #expect(status != 0)
            try #require(errors.count == 2, "\(errors)")
            for error in errors {
                #expect(error.code == "KSWIFTK-SEMA-REIFIED")
                #expect(error.message.contains("intersection"))
                #expect(error.message.contains("Cloneable"))
                #expect(error.message.contains("Serializable"))
            }
        }
    }

    @Test
    func nonReifiedAndDenotableArrayArgumentsStillCompile() throws {
        try withWorkspace { root in
            let source = """
            fun <T> select(a: T, b: T): T = a
            fun common(x: IntArray, y: BooleanArray): Any = select(x, y)
            fun explicit(x: IntArray, y: BooleanArray) = arrayOf<Any?>(x, y)
            fun uniform(x: IntArray, y: IntArray) = arrayOf(x, y)
            fun objects(x: Array<Int>, y: Array<String>) = arrayOf(x, y)
            """
            let (status, diagnostics) = try compile(source, root: root)
            #expect(status == 0, "\(diagnostics)")
        }
    }
}
#endif
