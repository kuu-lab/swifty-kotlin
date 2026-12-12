@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct InheritedInterfaceAccessorsLeanMigrationTests {
    @Test
    func selectsAccessorsRequiredByDescendantInterfaces() throws {
        let ctx = try semaContext(from: """
        interface Readable {
            val immutable: Int
            val readOnly: Int
        }
        interface Writable {
            var readWrite: Int
        }
        open class Base {
            val immutable: Int = 1
            var readOnly: Int = 2
            var readWrite: Int = 3
            var unrelated: Int = 4
        }
        open class Middle : Base()
        class Leaf : Middle(), Readable, Writable
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let owner = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern("Base")]))

        for (name, getter, setter) in [
            ("immutable", true, false),
            ("readOnly", true, false),
            ("readWrite", true, true),
            ("unrelated", false, false),
        ] {
            let property = try #require(sema.symbols.lookup(fqName: ["Base", name].map(ctx.interner.intern)))
            let accessors = kirStoredPropertyInheritedInterfaceAccessors(
                propertySymbol: property,
                ownerSymbol: owner,
                sema: sema
            )
            #expect(accessors.getter == getter, "Getter for \(name)")
            #expect(accessors.setter == setter, "Setter for \(name)")
        }
    }
}
