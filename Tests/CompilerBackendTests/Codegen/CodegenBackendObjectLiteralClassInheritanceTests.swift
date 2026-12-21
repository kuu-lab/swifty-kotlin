#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CodegenBackendObjectLiteralClassInheritanceTests {

    @Test
    func testObjectLiteralOverrideDispatchesThroughBaseTypedStaticType() throws {
        let source = """
        open class Base { open fun describe(): String = "base" }
        fun make(): Base = object : Base() { override fun describe(): String = "anon" }
        fun main() { println(make().describe()) }
        """
        try assertKotlinOutput(source, moduleName: "ObjectLiteralOverrideDispatch", expected: "anon\n")
    }

    @Test
    func testObjectLiteralOverrideDispatchesThroughPairedActualClass() throws {
        let expectSource = """
        package x
        interface Pool<T> { fun borrow(): T }
        // Plain ctor param — kotlinc forbids `val`/`var` on expect ctors.
        expect abstract class DP<T : Any>(capacity: Int) : Pool<T> {
            protected fun produce(): T
        }
        """
        let actualSource = """
        package x
        actual abstract class DP<T : Any>(actual val capacity: Int) : Pool<T> {
            protected actual open fun produce(): T = TODO()
            actual override fun borrow(): T = produce()
        }
        val P2: Pool<Int> = object : DP<Int>(8) { override fun produce(): Int = 4096 }
        val P3: Pool<String> = object : DP<String>(8) { override fun produce(): String = "ok" }
        fun main() { println(P2.borrow()); println(P3.borrow()) }
        """
        let context = try semaContext(from: [expectSource, actualSource], moduleName: "ObjectLiteralPairedActualClassOverrideDispatch", allowDefaultStdlibLibrary: true)

        let sema = try #require(context.sema)
        let symbols = sema.symbols
        let dpFQName = [context.interner.intern("x"), context.interner.intern("DP")]
        let dpSymbols = symbols.lookupAll(fqName: dpFQName).compactMap { symbols.symbol($0) }
        let expectDP = try #require(dpSymbols.first { $0.flags.contains(.expectDeclaration) })
        let actualDP = try #require(dpSymbols.first { $0.flags.contains(.actualDeclaration) })
        #expect(symbols.actualSymbol(for: expectDP.id) == actualDP.id)

        let actualProduce = try #require(symbols.lookupAll(fqName: dpFQName + [context.interner.intern("produce")]).first {
            symbols.symbol($0)?.flags.contains(.actualDeclaration) == true
        })
        let actualLayout = try #require(symbols.nominalLayout(for: actualDP.id))
        let actualProduceSlot = try #require(actualLayout.vtableSlots[actualProduce])
        let anonymousClasses = symbols.allSymbols().filter { symbol in
            guard symbol.kind == .class else { return false }
            return symbols.directSupertypes(for: symbol.id).contains(expectDP.id)
                || symbols.directSupertypes(for: symbol.id).contains(actualDP.id)
        }
        #expect(anonymousClasses.count == 2)
        for anonymousClass in anonymousClasses {
            let override = try #require(symbols.children(of: anonymousClass.id).first { memberID in
                symbols.symbol(memberID)?.name == context.interner.intern("produce")
            })
            let layout = try #require(symbols.nominalLayout(for: anonymousClass.id))
            #expect(layout.superClass == actualDP.id)
            #expect(layout.vtableSlots[override] == actualProduceSlot)
            let registrations = kirVtableImplementations(for: anonymousClass.id, sema: sema)
            #expect(registrations.contains {
                $0.slot == actualProduceSlot
                    && $0.dispatchMethod == actualProduce
                    && $0.implementation == override
            })
        }
        try compileAndRunKotlinSources(
            [expectSource, actualSource],
            expectedOutput: "4096\nok\n",
            moduleName: "ObjectLiteralPairedActualClassOverrideDispatch",
            allowDefaultStdlibLibrary: true
        )
    }

    @Test
    func testObjectLiteralRunsSuperclassConstructorWithArguments() throws {
        let source = """
        open class Vehicle(val name: String) {
            open fun describe(): String = "Vehicle($name)"
        }
        fun makeVehicle(name: String): Vehicle = object : Vehicle(name) {
            override fun describe(): String = "Custom($name)"
        }
        fun main() {
            val vehicle = makeVehicle("car")
            println(vehicle.name)
            println(vehicle.describe())
        }
        """
        try assertKotlinOutput(source, moduleName: "ObjectLiteralSuperCtorArgs", expected: "car\nCustom(car)\n")
    }

    @Test
    func testObjectLiteralSuperclassConstructorArgumentResolvesGenericOuterParameter() throws {
        let source = """
        open class Box<V>(val value: V) {
            open fun render(): String = "Box($value)"
        }
        fun <T> makeBox(value: T, onRender: (T) -> String): Box<T> = object : Box<T>(value) {
            override fun render(): String = onRender(value)
        }
        fun main() {
            val box = makeBox(42) { v -> "Rendered($v)" }
            println(box.value)
            println(box.render())
        }
        """
        try assertKotlinOutput(source, moduleName: "ObjectLiteralGenericSuperCtorArg", expected: "42\nRendered(42)\n")
    }

    @Test
    func testObjectLiteralBodyStartingOnNextLineAfterEqualsParses() throws {
        let source = """
        open class Base { open fun describe(): String = "base" }
        fun make(): Base =
            object : Base() {
                override fun describe(): String = "anon"
            }
        fun main() { println(make().describe()) }
        """
        try assertKotlinOutput(source, moduleName: "ObjectLiteralMultilineBody", expected: "anon\n")
    }

    @Test
    func testObjectLiteralAsBareLambdaBodyDispatchesOverride() throws {
        let source = """
        open class Base { open fun f(): String = "base" }
        fun make(): () -> Base = { object : Base() { override fun f(): String = "anon" } }
        fun main() { println(make()().f()) }
        """
        try assertKotlinOutput(source, moduleName: "ObjectLiteralBareLambdaBody", expected: "anon\n")
    }

    @Test
    func testEmptyBodyObjectLiteralRunsSuperclassConstructorWithArguments() throws {
        let source = """
        open class Base2(val v: Int)
        fun make2(x: Int): Base2 = object : Base2(x) {}
        fun main() { println(make2(7).v) }
        """
        try assertKotlinOutput(source, moduleName: "EmptyObjectLiteralSuperCtorArgs", expected: "7\n")
    }

}
#endif
