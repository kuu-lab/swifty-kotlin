#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
import RuntimeABI
@testable import CompilerTestSupport

@Suite
struct KIRFunctionFingerprintTests {
    private final class RawIDs: @unchecked Sendable {
        var byName: [String: Int32] = [:]
    }

    private let rawIDs = RawIDs()

    private func fingerprints(_ source: String) throws -> [String: KIRFunctionFingerprint] {
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(UUID().uuidString).kt").path
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        try runToKIR(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics.map(\.message))")
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        rawIDs.byName = [:]
        for case let .function(function) in module.arena.declarations {
            rawIDs.byName[ctx.interner.resolve(function.name)] = function.symbol.rawValue
        }
        return module.functionFingerprints(interner: ctx.interner, symbols: sema.symbols, types: sema.types)
    }

    private func hash(_ prints: [String: KIRFunctionFingerprint], _ name: String) throws -> String {
        let matches = prints.values.filter { $0.key.hasSuffix("|\(name)") || $0.key.contains("|\(name)(") }
        let match = try #require(matches.first, "no fingerprint for \(name) in \(prints.keys.sorted())")
        #expect(matches.count == 1, "ambiguous \(name): \(matches.map(\.key))")
        return match.hash
    }

    private let base = """
    fun helper(x: Int): Int = x + 1
    fun a(): Int = helper(10) * 2
    fun b(s: String): String = s
    """

    @Test
    func identicalSourceGivesIdenticalFingerprints() throws {
        let first = try fingerprints(base)
        let second = try fingerprints(base)
        #expect(first == second)
        #expect(!first.isEmpty)
    }

    @Test
    func insertingUnrelatedDeclarationsDoesNotChangeExistingFingerprints() throws {
        let before = try fingerprints(base)
        let rawBefore = rawIDs.byName
        let shifted = try fingerprints("""
        class Box<T>(val value: T) { fun get(): T = value }
        fun unrelated(f: (Int) -> String, n: Int): String = f(n)
        fun another(): Int = 1 + 2 + 3
        \(base)
        """)
        for name in ["helper", "a", "b"] {
            #expect(rawBefore[name] != rawIDs.byName[name], "\(name): raw SymbolID should have shifted")
            #expect(try hash(before, name) == hash(shifted, name), "\(name) must not depend on declaration order")
        }
        #expect(shifted.count > before.count)
    }

    @Test
    func genericClassMembersAreStableUnderUnrelatedInsertions() throws {
        let box = "class Box<T>(val value: T) { fun get(): T = value }\nfun use(b: Box<Int>): Int = b.get()"
        let before = try fingerprints(box)
        let after = try fingerprints("class Pair2<A, B>(val a: A, val b: B)\nfun noise(): Int = 1\n\(box)")
        for needle in [".get(", "|use"] {
            let lhs = try #require(before.values.first { $0.key.contains(needle) })
            let rhs = try #require(after.values.first { $0.key.contains(needle) })
            #expect(lhs.hash == rhs.hash, "\(needle) must not depend on declaration order")
            #expect(lhs.key == rhs.key)
        }
    }

    @Test
    func bodyEditChangesOnlyTheEditedFunction() throws {
        let before = try fingerprints(base)
        let after = try fingerprints(base.replacingOccurrences(of: "x + 1", with: "x + 2"))
        #expect(try hash(before, "helper") != hash(after, "helper"))
        #expect(try hash(before, "a") == hash(after, "a"))
        #expect(try hash(before, "b") == hash(after, "b"))
    }

    @Test
    func changingACalleeOrLiteralChangesTheCaller() throws {
        let before = try fingerprints(base)
        let literal = try fingerprints(base.replacingOccurrences(of: "helper(10)", with: "helper(11)"))
        #expect(try hash(before, "a") != hash(literal, "a"))

        let otherCallee = try fingerprints("""
        fun helper(x: Int): Int = x + 1
        fun helper2(x: Int): Int = x + 1
        fun a(): Int = helper2(10) * 2
        fun b(s: String): String = s
        """)
        #expect(try hash(before, "a") != hash(otherCallee, "a"))
    }

    @Test
    func recordsReferencesAndExcludesOwnParameters() throws {
        let prints = try fingerprints(base)
        let a = try #require(prints.values.first { $0.key.contains("|a") })
        #expect(a.references.contains { $0.contains("helper") })
        let helper = try #require(prints.values.first { $0.key.contains("|helper") })
        #expect(!helper.references.contains { $0.contains("|x") }, "parameter symbols are positional, not references")
    }

    @Test
    func overloadsWithTheSameNameGetDistinctKeys() throws {
        let prints = try fingerprints("""
        fun f(x: Int): Int = x
        fun f(x: String): String = x
        """)
        let keys = prints.values.map(\.key).filter { $0.contains("|f") }
        #expect(keys.count == 2)
        #expect(Set(keys).count == 2)
    }

    @Test
    func expressionAndLabelNormalizationUsesIndependentFirstAppearanceSeries() throws {
        func rendered(expressionOffset: Int32, labelOffset: Int32) throws -> (text: String, hash: String) {
            let (sema, symbols, types, interner) = makeSemaModule()
            let arena = KIRArena()
            if expressionOffset > 0 {
                for _ in 0 ..< expressionOffset {
                    _ = arena.appendExpr(.unit, type: types.unitType)
                }
            }
            let first = arena.appendExpr(.intLiteral(41), type: types.intType)
            let second = arena.appendExpr(.intLiteral(41), type: types.intType)
            let directArg = arena.appendTemporary(type: types.unitType)
            let directResult = arena.appendTemporary(type: types.unitType)
            let directThrown = arena.appendTemporary(type: types.unitType)
            let receiver = arena.appendTemporary(type: types.unitType)
            let virtualArg = arena.appendTemporary(type: types.unitType)
            let virtualResult = arena.appendTemporary(type: types.unitType)
            let virtualThrown = arena.appendTemporary(type: types.unitType)
            let directName = interner.intern("direct")
            let virtualName = interner.intern("virtual")
            let functionName = interner.intern("normalized")
            let functionSymbol = symbols.define(
                kind: .function,
                name: functionName,
                fqName: [functionName],
                declSite: nil,
                visibility: .public
            )
            let label = labelOffset
            let function = KIRFunction(
                symbol: functionSymbol,
                name: functionName,
                params: [],
                returnType: types.unitType,
                body: [
                    .jumpIfEqual(lhs: first, rhs: first, target: label),
                    .label(label),
                    .constValue(result: second, value: .intLiteral(41)),
                    .copy(from: first, to: .invalid),
                    .call(
                        callee: directName, arguments: [directArg, first, directArg],
                        result: directResult, canThrow: true, thrownResult: directThrown
                    ),
                    .virtualCall(
                        callee: virtualName, receiver: receiver, arguments: [virtualArg, directArg],
                        result: virtualResult, canThrow: true, thrownResult: virtualThrown,
                        dispatch: .vtable(slot: 3)
                    ),
                    .call(callee: directName, arguments: [], result: nil, canThrow: false),
                    .nonLocalReturn(nil, target: nil),
                    .returnValue(first),
                ],
                isSuspend: false,
                isInline: false
            )
            let canonicalizer = KIRCanonicalizer(arena: arena, interner: interner, symbols: symbols, types: types)
            var renderer = KIRCanonicalizer.FunctionRenderer(canonicalizer: canonicalizer, function: function)
            return (renderer.render(), canonicalizer.fingerprint(of: function).hash)
        }

        let original = try rendered(expressionOffset: 0, labelOffset: 0)
        let shifted = try rendered(expressionOffset: 1, labelOffset: 7)
        #expect(original.text == shifted.text)
        #expect(original.hash == shifted.hash)
        #expect(original.text.contains("jumpIfEqual r0,r0 -> L0"))
        #expect(original.text.contains("label L0"))
        #expect(original.text.contains("copy r0 -> r!"))
        #expect(original.text.contains("call direct sym=_ args=[r2:Unit,r0,r2] ret=r3:Unit canThrow=true thrown=r4:Unit super=false qsuper=_"))
        #expect(original.text.contains("virtualCall virtual sym=_ recv=r8:Unit args=[r5:Unit,r2] ret=r6:Unit canThrow=true thrown=r7:Unit dispatch=vtable[3]"))
        #expect(original.text.contains("call direct sym=_ args=[] ret=_ canThrow=false thrown=_ super=false qsuper=_"))
        #expect(original.text.contains("nonLocalReturn _ target=_"))
        #expect(original.text.contains("return r0"))
    }

    @Test
    func parameterAndReturnTypesAreIncluded() throws {
        let intVersion = try fingerprints("fun f(x: Int): Int = x")
        let longVersion = try fingerprints("fun f(x: Long): Long = x")
        #expect(try hash(intVersion, "f") != hash(longVersion, "f"))
    }
}

@Suite struct KIRBoundIdentityTests {
    @Test func itableAndVtableChooseTheMatchingBound() throws {
        let ctx = makeBoundIdentityContext("""
        interface Bounded {
            fun <T : CharSequence> echo(value: T): T
            fun <T : Number> echo(value: T): T
        }
        open class Base : Bounded {
            override fun <T : CharSequence> echo(value: T): T = value
            override fun <T : Number> echo(value: T): T = value
        }
        class Child : Base() {
            override fun <E : Number> echo(value: E): E = value
        }
        class Wrapped(base: Bounded) : Bounded by base
        """)
        try runToKIR(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        func owner(_ name: String) throws -> SymbolID {
            try #require(sema.symbols.lookup(fqName: [ctx.interner.intern(name)]))
        }
        func methods(_ name: String) -> [SymbolID] {
            sema.symbols.lookupAll(fqName: [name, "echo"].map(ctx.interner.intern))
        }
        let base = try owner("Base")
        let child = try owner("Child")
        let childMethod = try #require(methods("Child").first)
        let childSignature = try #require(sema.symbols.functionSignature(for: childMethod))
        let childLayout = try #require(sema.symbols.nominalLayout(for: child))
        for method in methods("Bounded") {
            let signature = try #require(sema.symbols.functionSignature(for: method))
            let target = try #require(kirFindOverrideMethod(for: method, in: base, sema: sema, interner: ctx.interner))
            let targetSignature = try #require(sema.symbols.functionSignature(for: target))
            #expect(methodUpperBoundsMatch(source: signature, target: targetSignature,
                                          sourceOwner: try owner("Bounded"), targetOwner: base, types: sema.types))
            let numberBound = methodUpperBoundsMatch(source: signature, target: childSignature,
                                                    sourceOwner: try owner("Bounded"), targetOwner: child, types: sema.types)
            #expect(kirFindOverrideMethod(for: method, in: child, sema: sema, interner: ctx.interner) == (numberBound ? childMethod : target))
            #expect((childLayout.vtableSlots[target] == childLayout.vtableSlots[childMethod]) == numberBound)
        }
        let wrapped = try owner("Wrapped")
        for forwarder in sema.symbols.classDelegationForwardingMethodSymbols(forClass: wrapped) {
            let info = try #require(sema.symbols.classDelegationForwardingMethodInfo(for: forwarder))
            let signature = try #require(sema.symbols.functionSignature(for: info.interfaceMethodSymbol))
            let function = try #require(findAllKIRFunctions(in: module).first { $0.symbol == forwarder })
            let targets = kirCalls(in: function.body).compactMap(\.symbol).filter {
                sema.symbols.symbol($0)?.name == ctx.interner.intern("echo") && $0 != forwarder
            }
            #expect(!targets.isEmpty)
            for target in targets {
                let targetOwner = try #require(sema.symbols.parentSymbol(for: target))
                guard sema.symbols.classDelegationForwardingMethodInfo(for: target) == nil else { continue }
                let targetSignature = try #require(sema.symbols.functionSignature(for: target))
                #expect(methodUpperBoundsMatch(source: signature, target: targetSignature,
                                              sourceOwner: try owner("Bounded"), targetOwner: targetOwner, types: sema.types))
            }
        }
    }

    @Test func inheritedImplementationUsesTheConcreteInterfaceArguments() throws {
        let ctx = makeBoundIdentityContext("""
        interface Generic<A> { fun <T : A> echo(value: T): T }
        open class Base<B> { open fun <T : B> echo(value: T): T = value }
        class Child : Base<Number>(), Generic<Number>
        class Wrapped(base: Generic<Number>) : Generic<Number> by base
        """)
        try runToKIR(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let method = try #require(ctx.symbol("Generic.echo"))
        let implementation = try #require(ctx.symbol("Base.echo"))
        let child = try #require(ctx.symbol("Child"))
        #expect(kirFindOverrideMethod(for: method, in: child, sema: sema, interner: ctx.interner) == implementation)
        let wrapped = try #require(ctx.symbol("Wrapped"))
        let forwarder = try #require(sema.symbols.classDelegationForwardingMethodSymbols(forClass: wrapped).first)
        let module = try #require(ctx.kir)
        let function = try #require(findAllKIRFunctions(in: module).first { $0.symbol == forwarder })
        #expect(kirCalls(in: function.body).contains { $0.symbol == implementation },
                "Expected \(implementation), got: \(kirCalls(in: function.body).compactMap(\.symbol)); body: \(function.body)")
    }

    @Test func methodBindersDoNotMatchDifferentParameterShapes() throws {
        let ctx = makeBoundIdentityContext("""
        class Box<T>
        interface Input {
            fun <T : Number> echo(value: T): T
            fun <T : Number> echo(value: Box<T>): Box<T>
            fun <T : CharSequence> echo(value: T): T
        }
        open class Base : Input {
            override fun <T : Number> echo(value: T): T = value
            override fun <T : Number> echo(value: Box<T>): Box<T> = value
            override fun <T : CharSequence> echo(value: T): T = value
        }
        class Child : Base() {
            override fun <E : Number> echo(value: Box<E>): Box<E> = value
        }
        """)
        try runToKIR(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let child = try #require(ctx.symbol("Child"))
        let override = try #require(ctx.symbol("Child.echo"))
        let layout = try #require(sema.symbols.nominalLayout(for: child))
        let baseMethods = sema.symbols.lookupAll(fqName: ["Base", "echo"].map(ctx.interner.intern))
        for base in baseMethods {
            let signature = try #require(sema.symbols.functionSignature(for: base))
            let isBox: Bool = if case .classType = sema.types.kind(of: signature.parameterTypes[0]) { true } else { false }
            #expect((layout.vtableSlots[base] == layout.vtableSlots[override]) == isBox)
        }
        for method in sema.symbols.lookupAll(fqName: ["Input", "echo"].map(ctx.interner.intern)) {
            let signature = try #require(sema.symbols.functionSignature(for: method))
            let isBox: Bool = if case .classType = sema.types.kind(of: signature.parameterTypes[0]) { true } else { false }
            let target = try #require(kirFindOverrideMethod(for: method, in: child, sema: sema, interner: ctx.interner))
            #expect((target == override) == isBox)
        }
    }

    @Test func methodBinderAlignmentPreservesDeclarationVariance() throws {
        let ctx = makeBoundIdentityContext("""
        class Payload<out T>
        interface Variant { fun <T : Number> read(value: Payload<out T>): Int }
        open class Base : Variant {
            override fun <T : Number> read(value: Payload<out T>): Int = 1
        }
        class Child : Base() {
            override fun <E : Number> read(value: Payload<E>): Int = 2
        }
        """)
        try runToKIR(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let child = try #require(ctx.symbol("Child"))
        let baseMethod = try #require(ctx.symbol("Base.read"))
        let override = try #require(ctx.symbol("Child.read"))
        let interface = try #require(ctx.symbol("Variant.read"))
        let layout = try #require(sema.symbols.nominalLayout(for: child))
        #expect(layout.vtableSlots[baseMethod] == layout.vtableSlots[override])
        #expect(kirFindOverrideMethod(for: interface, in: child, sema: sema, interner: ctx.interner) == override)
    }

    @Test func upperBoundIdentityPreservesDeclarationVariance() throws {
        let ctx = makeBoundIdentityContext("""
        interface Payload<out A>
        interface Variant { fun <T : Payload<out Number>> echo(value: T): T }
        class Impl : Variant {
            override fun <E : Payload<Number>> echo(value: E): E = value
        }
        """)
        try runToKIR(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let impl = try #require(ctx.symbol("Impl"))
        let method = try #require(ctx.symbol("Variant.echo"))
        let override = try #require(ctx.symbol("Impl.echo"))
        #expect(kirFindOverrideMethod(for: method, in: impl, sema: sema, interner: ctx.interner) == override)
    }

    @Test func rigidTypeParameterDoesNotStealConcreteInterfaceSlot() throws {
        let ctx = makeBoundIdentityContext("""
        interface A<T> { fun foo(t: T): Int }
        interface B { fun foo(t: Int): Int = 2 }
        class C<T> : A<T>, B {
            override fun foo(t: T): Int = 1
        }
        """)
        try runToKIR(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let bFoo = try #require(ctx.symbol("B.foo"))
        let c = try #require(ctx.symbol("C"))
        let cFoo = try #require(ctx.symbol("C.foo"))
        #expect(kirFindOverrideMethod(for: bFoo, in: c, sema: sema, interner: ctx.interner) == bFoo)
        let aFoo = try #require(ctx.symbol("A.foo"))
        #expect(kirFindOverrideMethod(for: aFoo, in: c, sema: sema, interner: ctx.interner) == cFoo)
    }

    @Test func objectLiteralCapturedTypeParameterDoesNotStealInterfaceSlot() throws {
        let ctx = makeBoundIdentityContext("""
        interface A<T> { fun foo(t: T): Int }
        interface B { fun foo(t: Int): Int = 2 }
        inline fun <reified T> makeB(): B = object : A<T>, B {
            override fun foo(t: T): Int = 1
        }
        """)
        try runToKIR(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let objectSymbol = try #require(sema.symbols.allSymbols().first {
            $0.kind == .class && $0.flags.contains(.objectLiteralSynthetic)
        }?.id)
        let objectFoo = try #require(sema.symbols.allSymbols().first {
            $0.kind == .function
                && $0.name == ctx.interner.intern("foo")
                && sema.symbols.parentSymbol(for: $0.id) == objectSymbol
        }?.id)
        let aFoo = try #require(ctx.symbol("A.foo"))
        let bFoo = try #require(ctx.symbol("B.foo"))
        #expect(kirFindOverrideMethod(for: aFoo, in: objectSymbol, sema: sema, interner: ctx.interner) == objectFoo)
        #expect(kirFindOverrideMethod(for: bFoo, in: objectSymbol, sema: sema, interner: ctx.interner) == bFoo)
    }

}
#endif
