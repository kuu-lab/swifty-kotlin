@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct InterfaceAccessorLayoutTests {}

extension InterfaceAccessorLayoutTests {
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

extension InterfaceAccessorLayoutTests {
    @Test
    func collectionPropertiesMatchRuntimeSlots() throws {
        let (sema, symbols, _, interner) = makeSemaModule()
        for (owner, members, expectedNames, expectedSlots) in [
            ("Collection", [], ["size"], [4]),
            ("Map", ["values", "entries", "keys"], ["entries", "keys", "size", "values"], [4, 5, 6, 7]),
        ] {
            let name = ["kotlin", "collections", owner].map(interner.intern)
            let symbol = symbols.define(
                kind: .interface, name: interner.intern(owner), fqName: name,
                declSite: nil, visibility: .public
            )
            symbols.setNominalLayout(
                NominalLayout(
                    objectHeaderWords: 0, instanceFieldCount: 0, instanceSizeWords: 0,
                    vtableSlots: [:], itableSlots: [:], vtableSize: 4, superClass: nil
                ),
                for: symbol
            )
            for member in members {
                let propertyName = interner.intern(member)
                let property = symbols.define(
                    kind: .property, name: propertyName, fqName: name + [propertyName],
                    declSite: nil, visibility: .public, flags: [.synthetic]
                )
                symbols.setParentSymbol(symbol, for: property)
                symbols.setExternalLinkName("kk_map_\(member)", for: property)
            }

            let slots = kirInterfacePropertyLayout(interfaceSymbol: symbol, sema: sema, interner: interner)
            #expect(slots.getters.map { interner.resolve($0.propertyName) } == expectedNames)
            #expect(slots.getters.map(\.slot) == expectedSlots)
            let size = try #require(slots.getters.first { interner.resolve($0.propertyName) == "size" })
            #expect(size.propertySymbol == nil)
            #expect(slots.setters.isEmpty)
        }
    }

    @Test
    func canonicallyEquivalentNamesUseSymbolOrderForGetterAndSetterSlots() throws {
        let decomposed = "e\u{0301}"
        let composed = "\u{00E9}"
        let ctx = try semaContext(
            from: """
                interface UnicodeProperties {
                    fun first(): Int
                    var `\(decomposed)`: Int
                    var `\(composed)`: Int
                    val ascii: Int
                }
                """,
            includeStdlib: false
        )
        let sema = try #require(ctx.sema)
        let name = [ctx.interner.intern("UnicodeProperties")]
        let symbol = try #require(sema.symbols.lookup(fqName: name))
        let properties = try ["ascii", decomposed, composed].map { spelling in
            let propertyName = name + [ctx.interner.intern(spelling)]
            return try #require(sema.symbols.lookup(fqName: propertyName))
        }
        #expect(properties[1] != properties[2])
        let unicodeProperties = properties.suffix(2).sorted { $0.rawValue < $1.rawValue }
        let getterProperties = ([properties[0]] + unicodeProperties).map(Optional.some)

        let slots = kirInterfacePropertyLayout(interfaceSymbol: symbol, sema: sema, interner: ctx.interner)
        #expect(slots.getters.map(\.propertySymbol) == getterProperties)
        #expect(slots.getters.map(\.slot) == [1, 2, 3])
        #expect(slots.setters.map(\.propertySymbol) == unicodeProperties)
        #expect(slots.setters.map(\.slot) == [4, 5])
    }
}

import Foundation
import Testing
@testable import CompilerCore
@testable import CompilerTestSupport

@Suite("Property reference getter route planner")
struct PropertyReferenceGetterRoutePlannerTests {
    @Test("Source property overrides use virtual getter dispatch")
    func sourceOverrideUsesVirtualThunk() throws {
        let ctx = makeContextFromSource("""
        package kotlin.reflect

        open class Base { open val tag: Int get() = 1 }
        class Derived : Base() { override val tag: Int get() = 2 }
        fun read(value: Base): Int {
            val property: (Base) -> Int = Base::tag
            return property(value)
        }
        """, includeStdlib: false)
        try runToLowering(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let dispatches = findAllKIRFunctions(in: module).flatMap { function in
            function.body.compactMap { instruction -> KIRDispatchKind? in
                guard case let .virtualCall(_, callee, _, _, _, _, _, dispatch) = instruction,
                      ctx.interner.resolve(callee) == "get"
                else { return nil }
                return dispatch
            }
        }
        #expect(dispatches.contains { if case .vtable = $0 { true } else { false } }, "\(dispatches)")
    }

    @Test("Imported extension property references use the KLIB getter link")
    func importedKlibExtensionPropertyUsesExternalGetter() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".kklib")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try """
        {"formatVersion":2,"sourceVarargStorageABI":"array-v1","moduleName":"PropertyFixture","metadata":"metadata.bin"}
        """.write(to: directory.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        let records = [MetadataRecord(
            kind: .property, mangledName: "_", fqName: "callbacks.doubled", typeSignature: "I",
            propertyReceiverTypeSignature: "I", propertyGetterExternalLinkName: "fixture_doubled"
        )]
        try MetadataEncoder().serializeCompactIndexed(records)
            .write(to: directory.appendingPathComponent("metadata.bin"), options: .atomic)

        try withTemporaryFile(contents: """
        import callbacks.doubled
        fun main() {
            val getter: (Int) -> Int = Int::doubled
            getter(21)
        }
        """) { path in
            let context = makeCompilationContext(
                inputs: [path],
                moduleName: "PropertyConsumer",
                emit: .kirDump,
                searchPaths: [directory.path],
                includeStdlib: false
            )
            try runToLowering(context)
            #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
            let module = try #require(context.kir)
            let sema = try #require(context.sema)
            let property = try #require(sema.symbols.lookup(
                fqName: ["callbacks", "doubled"].map(context.interner.intern)
            ))
            let getter = try #require(sema.symbols.extensionPropertyGetterAccessor(for: property))
            #expect(sema.symbols.symbol(property)?.flags.contains(.importedLibrary) == true)
            #expect(sema.symbols.externalLinkName(for: getter) == "fixture_doubled")
            let calls = findAllKIRFunctions(in: module).flatMap { function in
                function.body.filter { instruction in
                    guard case let .call(_, callee, _, _, _, _, _, _) = instruction else { return false }
                    return context.interner.resolve(callee) == "fixture_doubled"
                }
            }
            #expect(calls.count == 1, "Expected one imported getter call in the property-reference thunk")
            if let call = calls.first, case let .call(symbol, _, _, _, _, _, _, _) = call {
                #expect(symbol == getter)
            }
        }
    }

}

@Suite
struct UniqueItablePropertyRegistrationTests {
    private struct Slot: Hashable {
        let interfaceIndex: Int64
        let methodIndex: Int64
    }

    @Test
    func concretePropertiesRegisterOnceInEachAllocation() throws {
        try assertUniqueRegistration(source: """
        interface Value {
            var n: Int
            val doubled: Int
        }
        class Outer(val base: Int) {
            inner class Inner(override var n: Int) : Value {
                override val doubled: Int get() = n + base
            }
        }
        data class Data(override var n: Int) : Value {
            override val doubled: Int get() = n * 2
        }
        fun readAndWrite(x: Value): Int { x.n = x.n + 1; return x.doubled }
        fun inner(x: Int): Value = Outer(10).Inner(x)
        fun copyData(x: Data): Value = x.copy(n = 3)
        fun newData(x: Int): Value = Data(x)
        """, expectedSlots: [
            Slot(interfaceIndex: 0, methodIndex: 0),
            Slot(interfaceIndex: 0, methodIndex: 1),
            Slot(interfaceIndex: 0, methodIndex: 2)
        ])
    }

    @Test
    func genericBridgesDefaultGetterAndOrdinaryMethodRetainTheirSlots() throws {
        try assertUniqueRegistration(source: """
        interface Box<T> { var value: T; fun marker(): Int }
        interface Letter { val text: String; val inherited: Int get() = 7 }
        class Outer(private val seed: Int) {
            inner class Inner(override var value: String) : Box<String>, Letter {
                override val text: String get() = value
                override fun marker(): Int = seed
            }
        }
        data class Data(override var value: String) : Box<String>, Letter {
            override val text: String get() = value
            override fun marker(): Int = 10
        }
        fun inner(s: String): Box<String> = Outer(3).Inner(s)
        fun copyData(x: Data): Box<String> = x.copy(value = "copy")
        fun newData(s: String): Box<String> = Data(s)
        fun readWrite(x: Box<String>): String { x.value = "ok"; return x.value }
        class Plain(val n: Int)
        fun withoutInterfaces(n: Int): Plain = Plain(n)
        """, expectedSlots: [
            Slot(interfaceIndex: 0, methodIndex: 0),
            Slot(interfaceIndex: 0, methodIndex: 1),
            Slot(interfaceIndex: 1, methodIndex: 0),
            Slot(interfaceIndex: 1, methodIndex: 1),
            Slot(interfaceIndex: 0, methodIndex: 2)
        ])
    }

    private func assertUniqueRegistration(source: String, expectedSlots: [Slot]) throws {
        let context = try loweringContext(from: source, includeStdlib: false)
        let module = try #require(context.kir)
        let functions = findAllKIRFunctions(in: module)
        let register = context.interner.intern("kk_object_register_itable_method")
        var allocationNames: [String] = []
        for function in functions {
            var constants: [KIRExprID: KIRExprKind] = [:]
            var slots: [Slot] = []
            var targets: [SymbolID] = []
            for instruction in function.body {
                if case let .constValue(result, value) = instruction {
                    constants[result] = value
                }
                guard case let .call(_, callee, arguments, _, _, _, _, _) = instruction,
                      callee == register
                else { continue }
                try #require(arguments.count == 4)
                guard case let .intLiteral(interfaceIndex)? = constants[arguments[1]],
                      case let .intLiteral(methodIndex)? = constants[arguments[2]],
                      case let .symbolRef(target)? = constants[arguments[3]]
                else {
                    Issue.record("Expected exact slot and function operands")
                    continue
                }
                slots.append(Slot(interfaceIndex: interfaceIndex, methodIndex: methodIndex))
                targets.append(target)
            }
            guard !slots.isEmpty else { continue }
            let name = context.interner.resolve(function.name)
            allocationNames.append(name)
            #expect(slots == expectedSlots, "\(name): \(slots)")
            #expect(Set(targets).count == expectedSlots.count)
        }
        #expect(allocationNames.count == 5)
        #expect(allocationNames.contains("inner"))
        #expect(allocationNames.contains("newData"))
        #expect(allocationNames.contains("copy"))
        #expect(allocationNames.filter { $0.hasPrefix("__kconstructor_callable_") }.count == 2)
        #expect(!allocationNames.contains("withoutInterfaces"))
    }
}
