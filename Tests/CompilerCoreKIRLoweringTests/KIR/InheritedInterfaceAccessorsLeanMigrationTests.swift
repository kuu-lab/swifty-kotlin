@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct InheritedInterfaceAccessorsLeanMigrationTests {
    @Test
    func storedPropertiesEmitOnlyAccessorsUsedByDescendantInterfaces() throws {
        let ctx = try kirContext(from: """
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
        let arena = try #require(ctx.kir?.arena)

        for (name, getter, setter) in [
            ("immutable", true, false),
            ("readOnly", true, false),
            ("readWrite", true, true),
            ("unrelated", false, false),
        ] {
            let property = try #require(sema.symbols.lookup(fqName: ["Base", name].map(ctx.interner.intern)))
            let getterSymbol = SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: property)
            let setterSymbol = SyntheticSymbolScheme.propertySetterAccessorSymbol(for: property)
            #expect((arena.function(for: getterSymbol) != nil) == getter, "Getter for \(name)")
            #expect((arena.function(for: setterSymbol) != nil) == setter, "Setter for \(name)")
        }
    }
}
