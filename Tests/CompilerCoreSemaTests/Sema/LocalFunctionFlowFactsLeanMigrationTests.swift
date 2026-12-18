@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct LocalFunctionFlowFactsLeanMigrationTests {

    @Test(arguments: [
        "val box = Outer(Inner(input))",
        "var box = Outer(Inner(input))",
        "val box: Outer; box = Outer(Inner(input))",
    ])
    func inheritsVariableAndMemberFactsInTheSameLocalFunction(declaration: String) throws {
        _ = try semaContext(from: """
        val top: String? = "top"
        class Inner(val leaf: String?)
        class Outer(val middle: Inner)
        fun enclosing(input: String?) {
            \(declaration)
            if (top != null) {
                if (box.middle.leaf != null) {
                    fun nested(): String {
                        val first: String = top
                        return box.middle.leaf
                    }
                    nested()
                }
            }
        }
        """, includeStdlib: false)
    }

    @Test(arguments: [
        "class Outer(var middle: Inner)",
        "class Outer(private val source: Inner) { val middle: Inner get() = source }",
    ])
    func rejectsAnUnstableIntermediateProperty(declaration: String) throws {
        _ = try semaContext(from: """
        class Inner(val leaf: String?)
        \(declaration)
        fun enclosing(box: Outer) {
            if (box.middle.leaf != null) {
                fun nested(): String = box.middle.leaf
                nested()
            }
        }
        """, expecting: [.error("KSWIFTK-SEMA-0469", containing: "Return type mismatch")], includeStdlib: false)
    }

    @Test func rejectsMemberFactsAfterACapturedReceiverWrite() throws {
        _ = try semaContext(from: """
        class Inner(val leaf: String?)
        class Outer(val middle: Inner)
        fun enclosing(input: String?) {
            var box = Outer(Inner(input))
            val update: () -> Unit = { box = Outer(Inner(null)) }
            if (box.middle.leaf != null) {
                fun nested(): String = box.middle.leaf
                update()
                nested()
            }
        }
        """, expecting: [.error("KSWIFTK-SEMA-0469", containing: "Return type mismatch")], includeStdlib: false)
    }

    @Test func rejectsAReadOfAnUninitializedCapturedLocal() throws {
        _ = try semaContext(from: """
        class Box
        fun enclosing() {
            val box: Box
            fun nested(): Box = box
            nested()
            box = Box()
        }
        """, expecting: [.error("KSWIFTK-SEMA-0031", containing: "'box' must be initialized")], includeStdlib: false)
    }
}
