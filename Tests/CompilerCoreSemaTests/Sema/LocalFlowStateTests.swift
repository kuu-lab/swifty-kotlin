@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct LocalFlowStateTests {}

extension LocalFlowStateTests {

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

extension LocalFlowStateTests {
    @Test(arguments: ["class", "open class", "abstract class"])
    func finalOverrideNarrows(owner: String) throws {
        _ = try semaContext(from: """
        open class Base { open val value: String? = null }
        \(owner) Derived : Base() { final override val value: String? = "value" }
        fun length(item: Derived): Int {
            if (item.value != null) return item.value.length
            return 0
        }
        """, includeStdlib: false)
    }

    @Test
    func overrideInAbstractOwnerDoesNotNarrow() throws {
        _ = try semaContext(from: """
        open class Base { open val value: String? = null }
        abstract class Derived : Base() { override val value: String? = "value" }
        fun length(item: Derived): Int {
            if (item.value != null) return item.value.length
            return 0
        }
        """, expecting: [.error("KSWIFTK-SEMA-0026")], includeStdlib: false)
    }

    @Test(arguments: ["", "    get"])
    func packagePropertyUsesMemberCacheAndImportedPropertyIsRejected(getter: String) throws {
        let ctx = try semaContext(from: """
        package sample
        val value: String? = "value"
        \(getter)
        fun length(): Int {
            if (value != null) return value.length
            return 0
        }
        """, includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let property = try #require(sema.symbols.lookup(
            fqName: ["sample", "value"].map { ctx.interner.intern($0) }
        ))

        let analyzer = DataFlowAnalyzer()
        #expect(analyzer.isStableTopLevelProperty(property, ast: ast, sema: sema))
        #expect(analyzer.stableMemberProperties[property] == true)
        sema.symbols.insertFlags(.importedLibrary, for: property)
        #expect(analyzer.isStableMemberProperty(property, ast: ast, sema: sema))

        let freshAnalyzer = DataFlowAnalyzer()
        #expect(!freshAnalyzer.isStableTopLevelProperty(property, ast: ast, sema: sema))
        #expect(freshAnalyzer.stableMemberProperties[property] == false)
    }
}
