@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct KIRVarargParameterTypeTests {
    @Test
    func varargArrayTypePrefersPrimitiveThenReferenceThenElement() {
        let fixture = makeKIRDirectLoweringFixture()
        fixture.types.symbolTable = fixture.symbols
        let types = fixture.types
        let nullableInt = types.make(.primitive(.int, .nullable))

        func lower(_ element: TypeID) -> TypeID {
            kirVarargParameterType(elementType: element, sema: fixture.sema, interner: fixture.interner)
        }

        #expect(lower(types.intType) == types.intType)
        #expect(lower(nullableInt) == nullableInt)

        let array = defineSemanticSymbol(in: fixture, kind: .class, fqName: ["kotlin", "Array"])
        let referenceInt = types.make(.classType(ClassType(
            classSymbol: array, args: [.out(types.intType)], nullability: .nonNull
        )))
        let referenceNullable = types.make(.classType(ClassType(
            classSymbol: array, args: [.out(nullableInt)], nullability: .nonNull
        )))
        #expect(lower(types.intType) == referenceInt)
        #expect(lower(nullableInt) == referenceNullable)

        let intArray = defineSemanticSymbol(in: fixture, kind: .class, fqName: ["kotlin", "IntArray"])
        let primitiveInt = types.make(.classType(ClassType(
            classSymbol: intArray, args: [], nullability: .nonNull
        )))
        #expect(lower(types.intType) == primitiveInt)
        #expect(lower(nullableInt) == referenceNullable)
    }
}

@Suite
struct KIRInterfacePropertyDispatchTests {
    @Test
    func matchingMethodUsesFallbackOnlyWhenSignatureInformationIsMissing() {
        let fixture = makeKIRDirectLoweringFixture()
        fixture.types.symbolTable = fixture.symbols
        let iface = defineSemanticSymbol(in: fixture, kind: .interface, fqName: ["Contract"])
        let owner = defineSemanticSymbol(in: fixture, kind: .class, fqName: ["Owner"])
        fixture.symbols.setDirectSupertypes([iface], for: owner)

        func method(_ parent: SymbolID, _ path: [String], parameters: [TypeID]?) -> SymbolID {
            let symbol = defineSemanticSymbol(in: fixture, kind: .function, fqName: path)
            fixture.symbols.setParentSymbol(parent, for: symbol)
            if let parameters {
                fixture.symbols.setFunctionSignature(
                    FunctionSignature(parameterTypes: parameters, returnType: fixture.types.unitType),
                    for: symbol
                )
            }
            return symbol
        }

        let requirement = method(iface, ["Contract", "run"], parameters: [fixture.types.intType])
        _ = method(owner, ["Owner", "run"], parameters: [fixture.types.stringType])
        func match(_ requirement: SymbolID) -> SymbolID? {
            // Exercise just the class search through the module-visible
            // entry: the owner has no superclass and default-interface
            // candidates are explicitly disabled in this fixture.
            kirFindOverrideMethod(
                for: requirement, in: owner, sema: fixture.sema,
                interner: fixture.interner, transitiveInterfaces: []
            )
        }
        // Equal arity must not make two incompatible complete signatures a fallback.
        #expect(match(requirement) == nil)
        let missing = method(owner, ["Owner", "run"], parameters: nil)
        #expect(match(requirement) == missing)
        let exact = method(owner, ["Owner", "run"], parameters: [fixture.types.intType])
        #expect(match(requirement) == exact)

        let incompleteRequirement = method(iface, ["Contract", "other"], parameters: nil)
        let completeCandidate = method(owner, ["Owner", "other"], parameters: [])
        #expect(match(incompleteRequirement) == completeCandidate)
    }

    @Test
    func itableMethodEntriesKeepSortedSlotsAndMutableIterableIteratorFallback() {
        let fixture = makeKIRDirectLoweringFixture()
        let iterablePath = ["kotlin", "collections", "MutableIterable"]
        let mutable = defineSemanticSymbol(in: fixture, kind: .interface, fqName: iterablePath)
        let ordinary = defineSemanticSymbol(in: fixture, kind: .interface, fqName: ["Ordinary"])
        let iterator = defineSemanticSymbol(in: fixture, kind: .function, fqName: iterablePath + ["iterator"])
        let first = defineSemanticSymbol(in: fixture, kind: .function, fqName: iterablePath + ["first"])
        let second = defineSemanticSymbol(in: fixture, kind: .function, fqName: iterablePath + ["second"])
        let property = defineSemanticSymbol(in: fixture, kind: .property, fqName: iterablePath + ["value"])

        func entries(_ owner: SymbolID, _ slots: [SymbolID: Int]) -> [(methodSymbol: SymbolID, methodSlot: Int)] {
            let layout = NominalLayout(
                objectHeaderWords: 1, instanceFieldCount: 0, instanceSizeWords: 1,
                vtableSlots: slots, itableSlots: [:], superClass: nil
            )
            return kirItableMethodEntries(
                for: owner, interfaceLayout: layout, sema: fixture.sema, interner: fixture.interner
            )
        }
        let slots = [second: 3, first: 3, property: 1]
        let plain = entries(ordinary, slots)
        #expect(plain.map(\.methodSymbol) == [first, second])
        #expect(plain.map(\.methodSlot) == [3, 3])
        let synthesized = entries(mutable, slots)
        #expect(synthesized.map(\.methodSymbol) == [iterator, first, second])
        #expect(synthesized.map(\.methodSlot) == [0, 3, 3])
        var existing = slots
        existing[iterator] = 7
        let preserved = entries(mutable, existing)
        #expect(preserved.map(\.methodSymbol) == [first, second, iterator])
        #expect(preserved.map(\.methodSlot) == [3, 3, 7])
    }

    @Test
    func bothAccessorsSkipPrivateAndStaticDirectProperties() throws {
        let fixture = makeKIRDirectLoweringFixture()
        let symbols = fixture.symbols
        let sema = fixture.sema
        let iface = defineSemanticSymbol(in: fixture, kind: .interface, fqName: ["I"])
        let base = defineSemanticSymbol(in: fixture, kind: .class, fqName: ["Base"])
        let middle = defineSemanticSymbol(in: fixture, kind: .class, fqName: ["Middle"])
        let leaf = defineSemanticSymbol(in: fixture, kind: .class, fqName: ["Leaf"])
        let direct = defineSemanticSymbol(in: fixture, kind: .class, fqName: ["Direct"])
        let fallback = defineSemanticSymbol(in: fixture, kind: .class, fqName: ["Fallback"])
        symbols.setDirectSupertypes([iface], for: base)
        symbols.setDirectSupertypes([base], for: middle)
        symbols.setDirectSupertypes([middle], for: leaf)
        symbols.setDirectSupertypes([leaf], for: direct)
        symbols.setDirectSupertypes([iface], for: fallback)
        let propertyName = fixture.interner.intern("value")

        func property(owner: SymbolID, visibility: Visibility = .public, flags: SymbolFlags = []) throws -> SymbolID {
            let fqName = try #require(symbols.symbol(owner)?.fqName)
            let symbol = symbols.define(
                kind: .property, name: propertyName, fqName: fqName + [propertyName],
                declSite: nil, visibility: visibility, flags: flags
            )
            symbols.setParentSymbol(owner, for: symbol)
            return symbol
        }
        let requirement = try property(owner: iface)
        let valid = try property(owner: base)
        _ = try property(owner: middle, flags: [.static])
        _ = try property(owner: leaf, visibility: .private)
        let nearest = try property(owner: direct)
        _ = try property(owner: fallback, visibility: .private)

        let getter = defineSemanticSymbol(in: fixture, kind: .function, fqName: ["Base", "explicitGet"])
        let setter = defineSemanticSymbol(in: fixture, kind: .function, fqName: ["Base", "explicitSet"])
        symbols.setExtensionPropertyGetterAccessor(getter, for: valid)
        symbols.setExtensionPropertySetterAccessor(setter, for: valid)

        #expect(kirFindOverridePropertyGetter(for: requirement, in: leaf, sema: sema) == getter)
        #expect(kirFindOverridePropertySetter(for: requirement, in: leaf, sema: sema) == setter)
        for (owner, selected) in [(direct, nearest), (fallback, requirement)] {
            #expect(kirFindOverridePropertyGetter(for: requirement, in: owner, sema: sema)
                    == SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: selected))
            #expect(kirFindOverridePropertySetter(for: requirement, in: owner, sema: sema)
                    == SyntheticSymbolScheme.propertySetterAccessorSymbol(for: selected))
        }
    }

    @Test
    func continuationContextRetainsRuntimeFallbackGetterSlot() throws {
        let ctx = try semaContext(from: "import kotlin.coroutines.*\nfun read(c: Continuation<Int>): CoroutineContext = c.context\n", includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        let continuationName = ["kotlin", "coroutines", "Continuation"].map(ctx.interner.intern)
        let continuation = try #require(sema.symbols.lookup(fqName: continuationName))
        let slots = kirInterfacePropertyGetterSlots(interfaceSymbol: continuation, sema: sema, interner: ctx.interner)
        #expect(slots.map { ctx.interner.resolve($0.propertyName) } == ["context"])
        #expect(slots.map(\.slot) == [1])

        // Imported metadata can put the bridge on the accessor rather than the property.
        let context = try #require(sema.symbols.lookup(fqName: continuationName + [ctx.interner.intern("context")]))
        sema.symbols.setExternalLinkName("", for: context)
        let imported = kirInterfacePropertyGetterSlots(interfaceSymbol: continuation, sema: sema, interner: ctx.interner)
        #expect(imported.map(\.slot) == [1])
    }

    /// `kirInterfacePropertyGetterSlots` must produce the same table whether a
    /// runtime bridge is recorded as the property's `externalLinkName` (the
    /// source-compiled stdlib shape) or only as a surviving `@KsSymbolName`
    /// annotation — precompiled-library metadata puts the link name on the
    /// getter accessor, leaving the property's own link name empty.
    ///
    /// `Job` can no longer model this mix: KUU-1386 bridged all of its
    /// properties (`key` included — `job.key` reads lower to the
    /// `__kkCoroutineElementKey` helper, which re-dispatches source objects
    /// through `Element.key`'s non-bridged slot, while `kk_job_key_get`
    /// covers raw handles and `super<Job>.key`), so the KUU-1087
    /// `NonCancellable.key` regression is reproduced on a synthetic
    /// interface instead.
    @Test
    func runtimeBridgedPropertiesDoNotShiftSourceBackedGetterSlot() throws {
        let source = """
        interface BridgedSlotProbe {
            val alpha: Int
            val beta: Int
            val gamma: Int
            val sourceBacked: Int
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        let interfaceName = [ctx.interner.intern("BridgedSlotProbe")]
        let interfaceSymbol = try #require(sema.symbols.lookup(fqName: interfaceName))
        let bridged = try ["alpha", "beta", "gamma"].map { name in
            try #require(sema.symbols.lookup(fqName: interfaceName + [ctx.interner.intern(name)]))
        }

        // Source-compiled stdlib shape: `@KsSymbolName` leaves both the
        // annotation record and the resolved external link name on the
        // property (HeaderHelpers).
        for (index, property) in bridged.enumerated() {
            let linkName = "kk_bridged_slot_probe_\(index)"
            sema.symbols.setAnnotations(
                [MetadataAnnotationRecord(
                    annotationFQName: "kotlin.internal.KsSymbolName",
                    arguments: [linkName]
                )],
                for: property
            )
            sema.symbols.setExternalLinkName(linkName, for: property)
        }
        let expected = kirInterfacePropertyGetterSlots(
            interfaceSymbol: interfaceSymbol, sema: sema, interner: ctx.interner
        )
        #expect(expected.map { ctx.interner.resolve($0.propertyName) } == ["sourceBacked"])

        // Imported-library shape: the bridge lives on the getter accessor,
        // so the property's own link name is empty — but the annotation
        // still marks it bridged and the layout must not change.
        for property in bridged {
            sema.symbols.setExternalLinkName("", for: property)
        }
        let imported = kirInterfacePropertyGetterSlots(
            interfaceSymbol: interfaceSymbol, sema: sema, interner: ctx.interner
        )
        #expect(imported.map { ctx.interner.resolve($0.propertyName) } == ["sourceBacked"])
        #expect(imported.map(\.slot) == expected.map(\.slot))
    }

    @Test
    func setterSlotsReuseCachedGetterEligibilityAndOrdering() throws {
        let source = """
        interface SetterCacheProbe {
            val readOnly: Int
            var alpha: Int
            var excluded: Int
            var zeta: Int
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        let interfaceName = [ctx.interner.intern("SetterCacheProbe")]
        let interfaceSymbol = try #require(sema.symbols.lookup(fqName: interfaceName))
        let alpha = try #require(sema.symbols.lookup(fqName: interfaceName + [ctx.interner.intern("alpha")]))
        let readOnly = try #require(sema.symbols.lookup(fqName: interfaceName + [ctx.interner.intern("readOnly")]))
        let excluded = try #require(sema.symbols.lookup(fqName: interfaceName + [ctx.interner.intern("excluded")]))
        let zeta = try #require(sema.symbols.lookup(fqName: interfaceName + [ctx.interner.intern("zeta")]))

        // An externally bridged mutable property has no getter slot and
        // therefore must not acquire a setter slot either.
        sema.symbols.setExternalLinkName("__kk_setter_cache_excluded", for: excluded)

        let cache = KIRNominalDispatchCache()
        let getterSlots = cache.interfacePropertyGetterSlots(
            for: interfaceSymbol,
            sema: sema,
            interner: ctx.interner
        )
        #expect(getterSlots.map { ctx.interner.resolve($0.propertyName) } == ["alpha", "readOnly", "zeta"])

        let setterSlots = cache.interfacePropertySetterSlots(
            for: interfaceSymbol,
            sema: sema,
            interner: ctx.interner
        )
        #expect(setterSlots.map { ctx.interner.resolve($0.propertyName) } == ["alpha", "zeta"])
        let firstSetterSlot = (getterSlots.map(\.slot).max() ?? -1) + 1
        #expect(setterSlots.map(\.slot) == [firstSetterSlot, firstSetterSlot + 1])

        #expect(cache.interfacePropertySetterSlot(
            for: alpha, in: interfaceSymbol, sema: sema, interner: ctx.interner
        ) == firstSetterSlot)
        #expect(cache.interfacePropertySetterSlot(
            for: zeta, in: interfaceSymbol, sema: sema, interner: ctx.interner
        ) == firstSetterSlot + 1)
        #expect(cache.interfacePropertySetterSlot(
            for: readOnly, in: interfaceSymbol, sema: sema, interner: ctx.interner
        ) == nil)
        #expect(cache.interfacePropertySetterSlot(
            for: excluded, in: interfaceSymbol, sema: sema, interner: ctx.interner
        ) == nil)

        // Lowering's sema is immutable. Changing it here proves that
        // repeated cache lookups reuse the original table and property map.
        sema.symbols.setExternalLinkName("__kk_setter_cache_now_excluded", for: alpha)
        let cachedSetterSlots = cache.interfacePropertySetterSlots(
            for: interfaceSymbol,
            sema: sema,
            interner: ctx.interner
        )
        #expect(cachedSetterSlots.map(\.slot) == setterSlots.map(\.slot))
        #expect(cache.interfacePropertySetterSlot(
            for: alpha, in: interfaceSymbol, sema: sema, interner: ctx.interner
        ) == firstSetterSlot)
    }

    /// kt2477: a `private` member — whether on the superclass or on a
    /// sibling interface — never implements an interface property, so it
    /// must not be selected as the itable getter for `A.c`. The interface's
    /// own (possibly `private`) declaration remains the fallback for its own
    /// slot.
    @Test
    func privateMembersAreNotSelectedAsInterfacePropertyGetter() throws {
        let source = """
        interface Kt2477A {
            val c: Int
                get() = 1
        }

        interface Kt2477B {
            private val c: Int
                get() = 2
        }

        open class Kt2477C {
            private val c: Int = 3
        }

        class Kt2477D : Kt2477C(), Kt2477A, Kt2477B
        """
        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        let cName = ctx.interner.intern("c")
        let aC = try #require(sema.symbols.lookup(
            fqName: [ctx.interner.intern("Kt2477A"), cName]
        ))
        let bC = try #require(sema.symbols.lookup(
            fqName: [ctx.interner.intern("Kt2477B"), cName]
        ))
        let dClass = try #require(ctx.symbol("Kt2477D"))

        #expect(
            kirFindOverridePropertyGetter(for: aC, in: dClass, sema: sema)
                == SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: aC)
        )
        // The sibling interface's private slot keeps its own default.
        #expect(
            kirFindOverridePropertyGetter(for: bC, in: dClass, sema: sema)
                == SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: bC)
        )
    }

    /// kt2477 (method shape): the same name-only search used for interface
    /// methods must likewise skip `private` members on the class chain and
    /// on unrelated interfaces.
    @Test
    func privateMembersAreNotSelectedAsInterfaceMethodImplementation() throws {
        let source = """
        interface Kt2477MethodA {
            fun c(): Int = 1
        }

        interface Kt2477MethodB {
            private fun c(): Int = 2
        }

        open class Kt2477MethodC {
            private fun c(): Int = 3
        }

        class Kt2477MethodD : Kt2477MethodC(), Kt2477MethodA, Kt2477MethodB
        """
        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        let cName = ctx.interner.intern("c")
        let aC = try #require(sema.symbols.lookup(
            fqName: [ctx.interner.intern("Kt2477MethodA"), cName]
        ))
        let bC = try #require(sema.symbols.lookup(
            fqName: [ctx.interner.intern("Kt2477MethodB"), cName]
        ))
        let dClass = try #require(ctx.symbol("Kt2477MethodD"))

        #expect(
            kirFindOverrideMethod(for: aC, in: dClass, sema: sema, interner: ctx.interner)
                == aC
        )
        #expect(
            kirFindOverrideMethod(for: bC, in: dClass, sema: sema, interner: ctx.interner)
                == bC
        )
    }

    @Test
    func emptyInterfaceSetterTableCanBeRequestedRepeatedly() throws {
        let ctx = try semaContext(from: "interface EmptySetterTable {}\n", includeStdlib: false)
        #expect(!ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        let interfaceSymbol = try #require(
            ctx.symbol("EmptySetterTable")
        )
        let cache = KIRNominalDispatchCache()

        #expect(cache.interfacePropertySetterSlots(
            for: interfaceSymbol, sema: sema, interner: ctx.interner
        ).isEmpty)
        #expect(cache.interfacePropertySetterSlots(
            for: interfaceSymbol, sema: sema, interner: ctx.interner
        ).isEmpty)
    }

    @Test
    func privateInterfacePropertyDoesNotAcquireGetterSlot() throws {
        let source = """
        interface PrivatePropProbe {
            val publicProp: String
            private val privateProp: String get() = "FAIL"
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        let interfaceSymbol = try #require(
            ctx.symbol("PrivatePropProbe")
        )
        let slots = kirInterfacePropertyGetterSlots(interfaceSymbol: interfaceSymbol, sema: sema, interner: ctx.interner)
        #expect(slots.map { ctx.interner.resolve($0.propertyName) } == ["publicProp"])
    }

    @Test
    func boxedEnumInterfaceSlotsFollowSymbolOrderAndUnboxKeepsTypeGuard() throws {
        let fixture = makeKIRDirectLoweringFixture()
        let first = defineSemanticSymbol(in: fixture, kind: .interface, fqName: ["First"])
        let second = defineSemanticSymbol(in: fixture, kind: .interface, fqName: ["Second"])
        let enumSymbol = defineSemanticSymbol(in: fixture, kind: .enumClass, fqName: ["Choice"])
        fixture.symbols.setDirectSupertypes([first, second, first], for: enumSymbol)
        fixture.symbols.setDirectSupertypes([first], for: second)
        fixture.symbols.setNominalLayout(
            NominalLayout(
                objectHeaderWords: 1, instanceFieldCount: 0, instanceSizeWords: 1,
                vtableSlots: [:], itableSlots: [first: 9, second: 2], superClass: nil
            ),
            for: enumSymbol
        )
        let enumType = fixture.types.make(
            .classType(ClassType(classSymbol: enumSymbol, args: [], nullability: .nonNull))
        )
        let ordinal = fixture.kirArena.appendExpr(.intLiteral(0), type: enumType)
        let result = fixture.kirArena.appendTemporary(type: fixture.types.anyType)
        var body: [KIRInstruction] = []
        // This path exercises the layout-only registrations without requiring
        // an additional full compilation or an interface method fixture.
        emitEnumOrdinalBoxCall(
            ordinal: ordinal, classSymbol: enumSymbol, result: result,
            types: fixture.types, symbols: fixture.symbols, interner: fixture.interner,
            arena: fixture.kirArena, into: &body
        )
        var constants: [KIRExprID: Int64] = [:]
        var slots: [Int64] = []
        for instruction in body {
            if case let .constValue(value, .intLiteral(number)) = instruction {
                constants[value] = number
            }
            if case let .call(_, callee, arguments, _, canThrow, _, _, _) = instruction,
               callee == KIRRuntimeFunction.registerITableInterface.name(in: fixture.interner) {
                try #require(arguments.count == 3)
                #expect(arguments[0] == result)
                #expect(!canThrow)
                slots.append(try #require(constants[arguments[2]]))
            }
        }
        #expect(slots == (first.rawValue < second.rawValue ? [9, 2] : [2, 9]))

        var unboxing: [KIRInstruction] = []
        for type in [nil, fixture.types.intType] as [TypeID?] {
            #expect(unboxIfEnumTyped(
                ordinal, staticType: type, sema: fixture.sema, arena: fixture.kirArena,
                interner: fixture.interner, into: &unboxing
            ) == ordinal)
        }
        #expect(unboxing.isEmpty)
        let unboxed = unboxIfEnumTyped(
            ordinal, staticType: enumType, sema: fixture.sema, arena: fixture.kirArena,
            interner: fixture.interner, into: &unboxing
        )
        try #require(unboxing.count == 1)
        guard case let .call(_, callee, args, callResult, canThrow, _, _, _) = unboxing[0] else {
            Issue.record("Expected enum ordinal unboxing")
            return
        }
        #expect(callee == ABILoweringPass.primitiveUnboxingCallee(for: .int, interner: fixture.interner))
        #expect(args == [ordinal])
        #expect(callResult == unboxed)
        #expect(!canThrow)
    }

    @Test
    func privateSuperclassPropertyDoesNotOverrideInterfaceProperty() throws {
        let source = """
        interface Iface {
            val c: String get() = "OK"
        }
        open class Base {
            private val c: String = "FAIL"
        }
        class Sub : Base(), Iface
        """
        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        let ifaceProp = try #require(
            ctx.symbol("Iface.c")
        )
        let subSymbol = try #require(
            ctx.symbol("Sub")
        )
        let overrideGetter = kirFindOverridePropertyGetter(
            for: ifaceProp,
            in: subSymbol,
            sema: sema
        )
        let ifaceGetter = sema.symbols.extensionPropertyGetterAccessor(for: ifaceProp)
            ?? SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: ifaceProp)
        #expect(overrideGetter == ifaceGetter)
    }
}

#if canImport(Testing)
@Suite struct VirtualDispatchRouteTests {
    @Test
    func pluginMemberLookupAndEmissionRetainDispatchSelection() throws {
        let fixture = makeKIRDirectLoweringFixture()
        let symbols = fixture.symbols
        let types = fixture.types
        let iface = defineSemanticSymbol(in: fixture, kind: .interface, fqName: ["PluginInterface"])
        let base = defineSemanticSymbol(in: fixture, kind: .class, fqName: ["PluginBase"], flags: [.openType])
        let leaf = defineSemanticSymbol(in: fixture, kind: .class, fqName: ["PluginLeaf"])
        let requirement = defineSemanticSymbol(in: fixture, kind: .function, fqName: ["PluginInterface", "write"])
        let inherited = defineSemanticSymbol(in: fixture, kind: .function, fqName: ["PluginBase", "write"])
        let direct = defineSemanticSymbol(in: fixture, kind: .function, fqName: ["PluginLeaf", "direct"])
        for (symbol, owner) in [(requirement, iface), (inherited, base), (direct, leaf)] {
            symbols.setParentSymbol(owner, for: symbol)
        }
        symbols.setDirectSupertypes([base, iface], for: leaf)
        symbols.setFunctionSignature(FunctionSignature(parameterTypes: [types.intType], returnType: types.unitType), for: requirement)
        symbols.setFunctionSignature(FunctionSignature(parameterTypes: [], returnType: types.intType), for: inherited)

        func lookup() -> SymbolID? {
            fixture.driver.findPluginMethodSymbol(
                on: leaf, named: "write", arity: 1, sema: fixture.sema, interner: fixture.interner
            )
        }
        #expect(lookup() == requirement)
        symbols.setFunctionSignature(FunctionSignature(parameterTypes: [types.intType], returnType: types.intType), for: inherited)
        #expect(lookup() == inherited)

        symbols.setNominalLayout(NominalLayout(
            objectHeaderWords: 1, instanceFieldCount: 0, instanceSizeWords: 1,
            vtableSlots: [requirement: 3], itableSlots: [requirement: 5], superClass: nil
        ), for: iface)
        symbols.setNominalLayout(NominalLayout(
            objectHeaderWords: 1, instanceFieldCount: 0, instanceSizeWords: 1,
            vtableSlots: [inherited: 7, direct: 9], itableSlots: [:], superClass: base
        ), for: leaf)
        let linkName = "pluginExternalProbe"
        symbols.setExternalLinkName(linkName, for: direct)
        let receiverType = types.make(.classType(ClassType(classSymbol: leaf, args: [], nullability: .nonNull)))
        let receiver = fixture.kirArena.appendTemporary(type: receiverType)
        let argument = fixture.kirArena.appendTemporary(type: types.intType)
        let interfaceID = RuntimeTypeCheckToken.stableNominalTypeID(
            symbol: iface, sema: fixture.sema, interner: fixture.interner
        )
        let cases: [(method: SymbolID, dispatch: KIRDispatchKind?, returnType: TypeID)] = [
            (requirement, .itableDynamic(interfaceTypeID: interfaceID, methodSlot: 3), types.unitType),
            (inherited, .vtable(slot: 7), types.intType),
            (direct, nil, types.intType),
        ]
        for entry in cases {
            var instructions: [KIRInstruction] = []
            let result = fixture.driver.emitPluginMemberCall(
                receiver: receiver, receiverNominalSymbol: leaf, methodSymbol: entry.method,
                arguments: [argument], returnType: entry.returnType, sema: fixture.sema,
                arena: fixture.kirArena, interner: fixture.interner, instructions: &instructions
            )
            #expect((result == nil) == (entry.returnType == types.unitType))
            if let dispatch = entry.dispatch {
                let name = try #require(symbols.symbol(entry.method)?.name)
                #expect(instructions == [.virtualCall(
                    symbol: entry.method, callee: name, receiver: receiver, arguments: [argument],
                    result: result, canThrow: false, dispatch: dispatch
                )])
            } else {
                #expect(instructions == [.call(
                    symbol: entry.method, callee: fixture.interner.intern(linkName),
                    arguments: [receiver, argument], result: result, canThrow: false
                )])
            }
        }
    }

    @Test(arguments: ["Job", "Deferred"])
    func opaqueCoroutineCompletionUsesDirectCall(receiverName: String) {
        let fixture = makeKIRDirectLoweringFixture()
        let jobName = ["kotlinx", "coroutines", "Job"]
        let job = defineSemanticSymbol(in: fixture, kind: .interface, fqName: jobName)
        let method = defineSemanticSymbol(in: fixture, kind: .function, fqName: jobName + ["invokeOnCompletion"])
        fixture.symbols.setParentSymbol(job, for: method)
        fixture.symbols.setNominalLayout(
            NominalLayout(
                objectHeaderWords: 1, instanceFieldCount: 0, instanceSizeWords: 1,
                vtableSlots: [method: 3], itableSlots: [:], superClass: nil
            ),
            for: job
        )

        let receiverSymbol: SymbolID
        if receiverName == "Job" {
            receiverSymbol = job
        } else {
            receiverSymbol = defineSemanticSymbol(
                in: fixture, kind: .interface, fqName: ["kotlinx", "coroutines", receiverName]
            )
            fixture.symbols.setDirectSupertypes([job], for: receiverSymbol)
        }
        let receiverType = fixture.types.make(
            .classType(ClassType(classSymbol: receiverSymbol, args: [], nullability: .nonNull))
        )
        let handlerType = fixture.types.make(
            .functionType(FunctionType(
                params: [fixture.types.makeNullable(fixture.types.anyType)],
                returnType: fixture.types.unitType, isSuspend: false, nullability: .nonNull
            ))
        )
        let parameter = defineSemanticSymbol(
            in: fixture, kind: .valueParameter, fqName: jobName + ["invokeOnCompletion", "handler"]
        )
        fixture.symbols.setFunctionSignature(
            FunctionSignature(
                parameterTypes: [handlerType], returnType: fixture.types.unitType,
                valueParameterSymbols: [parameter]
            ),
            for: method
        )

        let range = makeRange()
        let callee = fixture.interner.intern("invokeOnCompletion")
        let receiver = appendTypedExpr(
            .nameRef(fixture.interner.intern("job"), range), type: receiverType, fixture: fixture
        )
        let handler = appendTypedExpr(
            .nameRef(fixture.interner.intern("handler"), range), type: handlerType, fixture: fixture
        )
        let args = [CallArgument(expr: handler)]
        let call = appendTypedExpr(
            .memberCall(receiver: receiver, callee: callee, typeArgs: [], args: args, range: range),
            type: fixture.types.unitType, fixture: fixture
        )
        fixture.bindings.bindCall(
            call,
            binding: CallBinding(chosenCallee: method, substitutedTypeArguments: [], parameterMapping: [0: 0])
        )

        var emit = KIRLoweringEmitContext()
        _ = fixture.driver.callLowerer.lowerMemberCallExpr(
            call, receiverExpr: receiver, calleeName: callee, args: args, shared: fixture.makeShared(), emit: &emit
        )

        #expect(emit.instructions.contains {
            if case let .call(symbol, _, _, _, _, _, _, _) = $0 { return symbol == method }
            return false
        })
        #expect(extractVirtualCallees(from: emit.instructions, interner: fixture.interner).isEmpty)
    }

    @Test(arguments: [false, true])
    func contextCancelRequiresApplicableDeclaration(hasDeclaration: Bool) throws {
        let declaration = hasDeclaration ? "fun CoroutineContext.cancel(cause: Int? = null): Int = if (cause == null) 13 else cause" : ""
        let arities = hasDeclaration ? [2, 3] : [0, 1, 2, 3]
        let functions = arities.map { arity in
            let args = Array(repeating: "null", count: arity).joined(separator: ", ")
            return "fun invalid\(arity)(ctx: CoroutineContext) { ctx.cancel(\(args)) }"
        }.joined(separator: "\n")
        let ctx = makeContextFromSource("import kotlin.coroutines.CoroutineContext\n\(declaration)\n\(functions)",
                                        includeStdlib: false, allowDefaultStdlibLibrary: false)
        try runSema(ctx)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.count == arities.count)
        var actualArities: [Int] = []
        for (index, expr) in ast.arena.exprs.enumerated() {
            guard case let .memberCall(_, callee, _, args, range) = expr,
                  ctx.interner.resolve(callee) == "cancel" else { continue }
            actualArities.append(args.count)
            let id = ExprID(rawValue: Int32(index))
            #expect(sema.bindings.callBinding(for: id) == nil)
            #expect(sema.bindings.identifierSymbol(for: id) == nil)
            let matches = errors.filter { $0.primaryRange == range }
            #expect(matches.count == 1)
            #expect(matches.first?.code == (hasDeclaration ? "KSWIFTK-SEMA-0002" : "KSWIFTK-SEMA-0024"))
        }
        #expect(actualArities.sorted() == arities)
    }

    @Test
    func contextCancelUsesSelectedReceiverAndCauseMask() throws {
        let ctx = try kirContext(from: """
        import kotlin.coroutines.CoroutineContext
        fun CoroutineContext.cancel(cause: Int? = null): Int = if (cause == null) 13 else cause
        fun ordinary(ctx: CoroutineContext): Int = ctx.cancel()
        fun explicit(ctx: CoroutineContext): Int = ctx.cancel(19)
        """, includeStdlib: false, allowDefaultStdlibLibrary: false)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let kir = try #require(ctx.kir)
        let selected = try #require(sema.symbols.lookupAll(fqName: [ctx.interner.intern("cancel")]).first)
        let signature = try #require(sema.symbols.functionSignature(for: selected))
        #expect(signature.receiverType != nil && signature.valueParameterHasDefaultValues == [true])
        var actualArities: [Int] = []
        for (index, expr) in ast.arena.exprs.enumerated() {
            guard case let .memberCall(_, callee, _, args, _) = expr,
                  ctx.interner.resolve(callee) == "cancel" else { continue }
            actualArities.append(args.count)
            #expect(sema.bindings.callBinding(for: ExprID(rawValue: Int32(index)))?.chosenCallee == selected)
        }
        #expect(actualArities.sorted() == [0, 1])
        for (name, expectedCallee, expectedArity) in [("ordinary", "cancel$default", 3), ("explicit", "cancel", 2)] {
            let function = try findKIRFunction(named: name, in: kir, interner: ctx.interner)
            let calls = function.body.compactMap { instruction -> [KIRExprID]? in
                guard case let .call(symbol, callee, arguments, _, false, nil, _, _) = instruction,
                      ctx.interner.resolve(callee) == expectedCallee,
                      symbol == (name == "explicit" ? selected : SyntheticSymbolScheme.defaultStubSymbol(for: selected)) else { return nil }
                return arguments
            }
            try #require(calls.count == 1)
            let arguments = calls[0]
            try #require(arguments.count == expectedArity)
            #expect(kir.arena.expr(arguments[0]) == .symbolRef(function.params[0].symbol))
            #expect(kir.arena.expr(arguments[1]) == .intLiteral(name == "explicit" ? 19 : 0))
            #expect(kir.arena.exprType(arguments[0]) == signature.receiverType)
            #expect(kir.arena.exprType(arguments[1]) == (name == "explicit" ? sema.types.intType : signature.parameterTypes[0]))
            if name == "ordinary" {
                #expect(kir.arena.expr(arguments[2]) == .intLiteral(1))
                #expect(kir.arena.exprType(arguments[2]) == sema.types.make(.primitive(.long, .nonNull)))
            }
            #expect(!extractCallees(from: function.body, interner: ctx.interner).contains { $0.hasPrefix("kk_context_cancel") })
        }
    }

    @Test func nominalCallsKeepVtableAndInterfaceCallsKeepDynamicItable() throws {
        let ctx = try kirContext(from: """
        open class Base {
            private fun hidden() = 1
            fun callHidden() = hidden()
            open fun member() = 2
        }

        class Derived : Base() {
            override fun member() = 3
        }

        interface Contract {
            fun member(): Int
        }

        fun throughBase(value: Base) = value.member()
        fun throughContract(value: Contract) = value.member()
        class MembershipBox(val mark: Int)
        operator fun MembershipBox.contains(value: Int): Boolean = mark == value
        fun membership(flag: Boolean): Boolean {
            var box = MembershipBox(10)
            return (if (flag) { box = MembershipBox(20); 10 } else 10) in box
        }
        """, includeStdlib: false)
        let module = try #require(ctx.kir)
        let classBody = try findKIRFunctionBody(named: "throughBase", in: module, interner: ctx.interner)
        let interfaceBody = try findKIRFunctionBody(named: "throughContract", in: module, interner: ctx.interner)
        let privateBody = try findKIRFunctionBody(named: "callHidden", in: module, interner: ctx.interner)

        #expect(classBody.contains {
            if case .virtualCall(_, _, _, _, _, _, _, .vtable) = $0 { return true }
            return false
        })
        #expect(interfaceBody.contains {
            if case .virtualCall(_, _, _, _, _, _, _, .itableDynamic) = $0 { return true }
            return false
        })
        #expect(extractCallees(from: privateBody, interner: ctx.interner).contains("hidden"))
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let membershipExpr = try #require(ast.arena.exprs.firstIndex { if case .inExpr = $0 { return true }; return false })
        let binding = try #require(sema.bindings.callBinding(for: ExprID(rawValue: Int32(membershipExpr))))
        #expect(sema.symbols.functionSignature(for: binding.chosenCallee)?.receiverType != nil)
        let membershipBody = try findKIRFunctionBody(named: "membership", in: module, interner: ctx.interner)
        let call = try #require(kirCalls(to: binding.chosenCallee, in: membershipBody).first)
        try #require(call.arguments.count == 2)
        let saved = call.arguments[0]
        let snapshot = try #require(membershipBody[..<call.index].lastIndex { if case let .copy(_, to) = $0 { return to == saved }; return false })
        guard case let .copy(storage, _) = membershipBody[snapshot] else { Issue.record("Expected saved container"); return }
        #expect(storage != saved)
        #expect(module.arena.exprType(storage) == module.arena.exprType(saved))
        #expect(membershipBody[(snapshot + 1)..<call.index].contains { if case let .copy(_, to) = $0 { return to == storage }; return false })
        #expect(extractVirtualCallees(from: privateBody, interner: ctx.interner).isEmpty)
    }
}
#endif
