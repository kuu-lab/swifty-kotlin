@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct PropertyStabilityLeanMigrationTests {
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
