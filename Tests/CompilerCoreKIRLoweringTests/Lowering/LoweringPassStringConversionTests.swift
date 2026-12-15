#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

// A class value stringified through the Any-erased `+`/string-template funnel
// (CallLowerer.emitAnyToStringWithNullGuard) must call its own overridden
// toString(), not fall through to the generic kk_any_to_string conversion --
// which has no notion of a user-defined override and renders the raw object
// handle ("<object 0x...>"). BUG-204 taught this funnel about enum classes
// only (their bare-ordinal KIR representation); a class's override needs the
// same treatment, and additionally must dispatch virtually when the static
// receiver type is an open class with subtypes, mirroring what direct
// `.toString()` calls and ConsolePrintLoweringPass's println/print rewrite
// already do for a polymorphic receiver.
extension LoweringPassRegressionTests {
    @Test
    func testClassInterpolationCallsOverriddenToString() throws {
        let source = """
        class Foo(val x: Int) {
            override fun toString(): String = "Foo(" + x + ")"
        }
        fun render(f: Foo): String {
            return "value=$f"
        }
        fun main() {
            println(render(Foo(1)))
        }
        """
        let ctx = try loweringContext(from: source, moduleName: "ClassInterpolation", emit: .kirDump, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "render", in: module, interner: ctx.interner)
        let callees = extractCallees(from: body, interner: ctx.interner)

        #expect(callees.contains("toString"),
                "the interpolated class value must call its own toString() override; callees: \(callees)")
        #expect(!callees.contains(RuntimeCall.anyToString.name)
                && !callees.contains(RuntimeCall.anyToStringThrowing.name),
                "the class value must not reach the generic Any conversion; callees: \(callees)")
    }

    @Test
    func testClassConcatenationCallsOverriddenToString() throws {
        let source = """
        class Foo(val x: Int) {
            override fun toString(): String = "Foo(" + x + ")"
        }
        fun render(f: Foo): String {
            return "value=" + f
        }
        fun main() {
            println(render(Foo(1)))
        }
        """
        let ctx = try loweringContext(from: source, moduleName: "ClassConcatenation", emit: .kirDump, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "render", in: module, interner: ctx.interner)
        let callees = extractCallees(from: body, interner: ctx.interner)

        #expect(callees.contains("toString"),
                "the `+`-concatenated class value must call its own toString() override; callees: \(callees)")
        #expect(!callees.contains(RuntimeCall.anyToString.name)
                && !callees.contains(RuntimeCall.anyToStringThrowing.name),
                "the class value must not reach the generic Any conversion; callees: \(callees)")
    }

    // A nullable class-typed value must still print "null" for an actual null
    // (kk_any_to_string's runtime sentinel check, which the direct-call rewrite
    // above bypasses entirely) -- so the rewrite must guard the call behind an
    // explicit null check rather than calling toString() unconditionally on
    // the raw static type. See BundledStdlibExecutionTests+ClassToStringOverride
    // (CompilerBackendTests) for the compiled-and-run counterpart of this case.
    @Test
    func testNullableClassConcatenationGuardsNullBeforeCallingToString() throws {
        let source = """
        class Foo(val x: Int) {
            override fun toString(): String = "Foo(" + x + ")"
        }
        fun render(f: Foo?): String {
            return "value=" + f
        }
        fun main() {
            println(render(Foo(1)))
        }
        """
        let ctx = try loweringContext(from: source, moduleName: "NullableClassConcatenation", emit: .kirDump, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "render", in: module, interner: ctx.interner)
        let callees = extractCallees(from: body, interner: ctx.interner)

        #expect(callees.contains("toString"),
                "a nullable class value must still call its own toString() override on the non-null path; callees: \(callees)")
        #expect(body.contains(where: { if case .jumpIfNotNull = $0 { true } else { false } }),
                "the non-null path must be guarded by an explicit null check, not an unconditional call")
    }

    // A base-typed receiver holding a derived instance must call the runtime
    // type's override (virtual dispatch), not the statically-declared class's
    // own toString -- the same requirement `.toString()` calls already meet.
    @Test
    func testPolymorphicClassConcatenationUsesVirtualDispatch() throws {
        let source = """
        open class Animal {
            override fun toString(): String = "Animal"
        }
        class Dog : Animal() {
            override fun toString(): String = "Dog"
        }
        fun render(a: Animal): String {
            return "poly=" + a
        }
        fun main() {
            println(render(Dog()))
        }
        """
        let ctx = try loweringContext(from: source, moduleName: "ClassPolyConcatenation", emit: .kirDump, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "render", in: module, interner: ctx.interner)
        let callees = extractCallees(from: body, interner: ctx.interner)
        let virtualCallees = extractVirtualCallees(from: body, interner: ctx.interner)

        #expect(virtualCallees.contains("toString"),
                "an open-class receiver must dispatch toString() virtually; virtualCallees: \(virtualCallees)")
        #expect(!callees.contains("toString"),
                "toString() must not also be emitted as a direct call; callees: \(callees)")
        #expect(!callees.contains(RuntimeCall.anyToString.name)
                && !callees.contains(RuntimeCall.anyToStringThrowing.name),
                "the class value must not reach the generic Any conversion; callees: \(callees)")
    }

    // A derived class that does not redeclare toString() must resolve the
    // inherited implementation before selecting the virtual dispatch path.
    @Test
    func testInheritedClassConcatenationResolvesSuperclassToString() throws {
        let source = """
        open class Base {
            override fun toString(): String = "Base!"
        }
        class Derived : Base()
        fun render(d: Derived): String {
            return "derived=" + d
        }
        fun main() {
            println(render(Derived()))
        }
        """
        let ctx = try loweringContext(from: source, moduleName: "InheritedClassConcatenation", emit: .kirDump, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "render", in: module, interner: ctx.interner)
        let callees = extractCallees(from: body, interner: ctx.interner)
        let virtualCallees = extractVirtualCallees(from: body, interner: ctx.interner)

        #expect(virtualCallees.contains("toString"),
                "an inherited open-class toString() must use virtual dispatch; virtualCallees: \(virtualCallees)")
        #expect(!callees.contains(RuntimeCall.anyToString.name)
                && !callees.contains(RuntimeCall.anyToStringThrowing.name),
                "an inherited class value must not reach the generic Any conversion; callees: \(callees)")
    }

    // A data class's toString() is synthesized (by DataEnumSealedSynthesisPass,
    // a later lowering pass) rather than source-declared, but Sema registers
    // its signature at header-collection time -- well before this BuildKIR-time
    // funnel runs -- and DataEnumSealedSynthesisPass reliably gives it a body
    // before codegen ever needs one, the same guarantee `println`/`print`
    // (ConsolePrintLoweringPass) already rely on for a data class argument.
    // classToStringCallee's synthetic-symbol filter must accept it, not just a
    // source-declared override.
    @Test
    func testDataClassInterpolationCallsSynthesizedToString() throws {
        let source = """
        data class Point(val x: Int, val y: Int)
        fun render(p: Point): String {
            return "p=$p"
        }
        fun main() {
            println(render(Point(1, 2)))
        }
        """
        let ctx = try loweringContext(from: source, moduleName: "DataClassInterpolation", emit: .kirDump, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "render", in: module, interner: ctx.interner)
        let callees = extractCallees(from: body, interner: ctx.interner)

        #expect(callees.contains("toString"),
                "the interpolated data class value must call its synthesized toString(); callees: \(callees)")
        #expect(!callees.contains(RuntimeCall.anyToString.name)
                && !callees.contains(RuntimeCall.anyToStringThrowing.name),
                "the data class value must not reach the generic Any conversion; callees: \(callees)")
    }
}

// A statically class-typed or value-class-typed value is represented at
// runtime as a heap pointer or (for a non-nullable value class) its raw
// unboxed underlying primitive. Neither representation carries enough
// information for the generic Any-fallback conversion (kk_any_to_string; for
// object-typed values the funnel emits its thrown-channel variant
// __kk_any_to_string_throwing so a throwing toString override can propagate)
// to recover on its own -- it either prints "<object 0x...>" for the pointer
// case or the raw primitive as a plain number for the value-class case.
//
// String template interpolation, `+` concatenation, and `+=` compound
// assignment all funnel through CallLowerer.emitAnyToStringWithNullGuard (the
// same funnel BUG-204 taught to special-case enums); DataEnumSealedSynthesisPass's
// data class toString() synthesis renders each property with independent,
// duplicated tag logic that never went through that funnel. Both now resolve
// and call the value's own (user-defined or synthesized) toString() via the
// shared resolveClassOwnToStringCallee helper before falling back to the
// generic tag path.
extension LoweringPassRegressionTests {
    @Test
    func testDataClassInterpolationCallsOwnToString() throws {
        let source = """
        data class Box(val n: Int)
        fun render(b: Box): String {
            return "box=$b"
        }
        fun main() {
            println(render(Box(1)))
        }
        """
        let ctx = try loweringContext(from: source, moduleName: "ClassInterpolation", emit: .kirDump, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)

        let sema = try #require(ctx.sema)
        let boxSymbol = try #require(ctx.symbol("Box"))
        let boxType = sema.types.make(.classType(ClassType(classSymbol: boxSymbol, args: [], nullability: .nonNull)))
        let ownToString = try #require(
            resolveClassOwnToStringCallee(for: boxType, sema: sema, interner: ctx.interner),
            "Box's synthesized toString() must be resolvable"
        )

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "render", in: module, interner: ctx.interner)

        let callsOwnToString = body.contains { instruction in
            guard case let .call(symbol, _, _, _, _, _, _, _) = instruction else { return false }
            return symbol == ownToString.symbol
        }
        #expect(callsOwnToString, "the interpolated data class must call its own toString(); body: \(body)")

        let callees = extractCallees(from: body, interner: ctx.interner)
        #expect(!callees.contains(RuntimeCall.anyToString.name)
                && !callees.contains(RuntimeCall.anyToStringThrowing.name),
                "a class-typed value must not reach the generic Any conversion; callees: \(callees)")
    }

    @Test
    func testValueClassConcatenationCallsOwnToString() throws {
        let source = """
        @JvmInline
        value class Meters(val raw: Int) {
            override fun toString(): String = "${raw}m"
        }
        fun render(m: Meters): String {
            return "" + m
        }
        fun main() {
            println(render(Meters(5)))
        }
        """
        let ctx = try loweringContext(from: source, moduleName: "ValueClassConcat", emit: .kirDump, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)

        let sema = try #require(ctx.sema)
        let metersSymbol = try #require(ctx.symbol("Meters"))
        let metersType = sema.types.make(.classType(ClassType(classSymbol: metersSymbol, args: [], nullability: .nonNull)))
        let ownToString = try #require(
            resolveClassOwnToStringCallee(for: metersType, sema: sema, interner: ctx.interner),
            "Meters's user-defined toString() must be resolvable"
        )

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "render", in: module, interner: ctx.interner)

        let callsOwnToString = body.contains { instruction in
            guard case let .call(symbol, _, _, _, _, _, _, _) = instruction else { return false }
            return symbol == ownToString.symbol
        }
        #expect(callsOwnToString, "the concatenated value class must call its own toString(); body: \(body)")

        let callees = extractCallees(from: body, interner: ctx.interner)
        #expect(!callees.contains(RuntimeCall.anyToString.name)
                && !callees.contains(RuntimeCall.anyToStringThrowing.name),
                "a value class's raw primitive must not reach the generic Any conversion; callees: \(callees)")
    }

    // A data class property that is itself class-typed or value-class-typed must
    // be rendered by the synthesized toString() via the property type's own
    // toString(), not the raw pointer/primitive tag path -- the field-rendering
    // counterpart to the two call-site tests above.
    @Test
    func testDataClassToStringSynthesisCallsFieldOwnToString() throws {
        let source = """
        @JvmInline
        value class Meters(val raw: Int) {
            override fun toString(): String = "${raw}m"
        }
        data class Distance(val amount: Meters)
        fun main() {
            println(Distance(Meters(5)))
        }
        """
        let ctx = try loweringContext(from: source, moduleName: "DataClassFieldToString", emit: .kirDump, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)

        let sema = try #require(ctx.sema)
        let metersSymbol = try #require(ctx.symbol("Meters"))
        let metersType = sema.types.make(.classType(ClassType(classSymbol: metersSymbol, args: [], nullability: .nonNull)))
        let ownToString = try #require(
            resolveClassOwnToStringCallee(for: metersType, sema: sema, interner: ctx.interner),
            "Meters's user-defined toString() must be resolvable"
        )
        let distanceSymbol = try #require(ctx.symbol("Distance"))
        let distanceToStringSymbol = try #require(
            sema.symbols.lookupAll(fqName: [ctx.interner.intern("Distance"), ctx.interner.intern("toString")]).first
        )
        _ = distanceSymbol

        let module = try #require(ctx.kir)
        let synthesizedToString = try #require(
            findAllKIRFunctions(in: module).first { $0.symbol == distanceToStringSymbol },
            "Distance's synthesized toString() KIR function must exist"
        )

        let callsFieldOwnToString = synthesizedToString.body.contains { instruction in
            guard case let .call(symbol, _, _, _, _, _, _, _) = instruction else { return false }
            return symbol == ownToString.symbol
        }
        #expect(callsFieldOwnToString,
                "the synthesized toString() must render a value-class field via its own toString(); body: \(synthesizedToString.body)")

        let callees = extractCallees(from: synthesizedToString.body, interner: ctx.interner)
        #expect(!callees.contains(RuntimeCall.anyToString.name)
                && !callees.contains(RuntimeCall.anyToStringThrowing.name),
                "a value-class field must not be rendered via the generic Any conversion; callees: \(callees)")
    }

    // A class receiver with no toString of its own (only the inherited
    // kotlin.Any.toString placeholder) has nothing to resolve to and must keep
    // using the generic conversion -- the rewrite is keyed on whether the class
    // actually has its own toString, not on the receiver being class-typed.
    @Test
    func testClassWithoutOwnToStringKeepsGenericAnyConversion() throws {
        let source = """
        class Holder(val code: Int)
        fun render(h: Holder): String {
            return "h=$h"
        }
        fun main() {
            println(render(Holder(1)))
        }
        """
        let ctx = try loweringContext(from: source, moduleName: "ClassNoOwnToString", emit: .kirDump, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)

        let sema = try #require(ctx.sema)
        let holderSymbol = try #require(ctx.symbol("Holder"))
        let holderType = sema.types.make(.classType(ClassType(classSymbol: holderSymbol, args: [], nullability: .nonNull)))
        #expect(resolveClassOwnToStringCallee(for: holderType, sema: sema, interner: ctx.interner) == nil,
                "Holder has no toString of its own, only the inherited kotlin.Any placeholder")

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "render", in: module, interner: ctx.interner)
        let callees = extractCallees(from: body, interner: ctx.interner)
        // Object-typed conversions go through the throwing variant so a
        // throwing toString can propagate; both are the generic Any path.
        #expect(callees.contains(RuntimeCall.anyToString.name)
                || callees.contains(RuntimeCall.anyToStringThrowing.name),
                "a class with no toString of its own must keep the generic Any conversion; callees: \(callees)")
    }
}

extension LoweringPassRegressionTests {
    @Test
    func testDataClassInheritedFinalGeneratedMembersSuppressSynthesis() throws {
        let source = """
        abstract class FinalBase {
            final override fun toString(): String = "base"
            final override fun hashCode(): Int = 42
            final override fun equals(other: Any?): Boolean = false
        }
        abstract class FinalMiddle : FinalBase()
        data class FinalChild(val field: String) : FinalMiddle()

        abstract class FinalHashCodeBase {
            final override fun hashCode() = 7
        }
        data class PartialChild(val field: String) : FinalHashCodeBase()

        open class OpenBase {
            override fun toString(): String = "base"
        }
        data class OpenChild(val field: String) : OpenBase()

        abstract class PlainBase
        data class PlainChild(val field: String) : PlainBase()

        data class ExplicitChild(val field: String) : OpenBase() {
            override fun toString(): String = "own"
        }
        """
        let ctx = try loweringContext(from: source, moduleName: "DataClassInheritedFinalToString", emit: .kirDump, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError)

        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        let generatedMemberNames = ["equals", "hashCode", "toString"]

        func owner(named name: String) throws -> SemanticSymbol {
            try #require(sema.symbols.allSymbols().first {
                $0.kind == .class && $0.name == ctx.interner.intern(name)
            })
        }

        func members(of name: String, method: String) throws -> [SymbolID] {
            let owner = try owner(named: name)
            return sema.symbols.lookupAll(fqName: owner.fqName + [ctx.interner.intern(method)])
        }

        for method in generatedMemberNames {
            let finalBaseMembers = try members(of: "FinalBase", method: method)
            #expect(finalBaseMembers.contains {
                guard let symbol = sema.symbols.symbol($0) else { return false }
                return !symbol.flags.contains(.synthetic) && symbol.flags.contains(.finalMember)
            }, "FinalBase must declare a final (method)()")

            let finalChildMembers = try members(of: "FinalChild", method: method)
            #expect(!finalChildMembers.contains {
                sema.symbols.symbol($0)?.flags.contains(.synthetic) == true
            }, "a final inherited \(method)() must suppress the data-class synthetic member")

            let partialChildMembers = try members(of: "PartialChild", method: method)
            let expectedSynthetic = method != "hashCode"
            let partialSyntheticMembers = partialChildMembers.filter {
                sema.symbols.symbol($0)?.flags.contains(.synthetic) == true
            }
            #expect(partialSyntheticMembers.count == (expectedSynthetic ? 1 : 0))
        }

        for name in ["OpenChild", "PlainChild"] {
            for method in generatedMemberNames {
                let syntheticMembers = try members(of: name, method: method).filter {
                    sema.symbols.symbol($0)?.flags.contains(.synthetic) == true
                }
                #expect(syntheticMembers.count == 1, "\(name) must retain its data-class \(method)()")
                #expect(findAllKIRFunctions(in: module).contains {
                    $0.symbol == syntheticMembers.first
                }, "\(name)'s synthetic \(method)() must still have a KIR body")
            }
        }

        let explicitMembers = try members(of: "ExplicitChild", method: "toString")
        #expect(explicitMembers.count == 1)
        #expect(sema.symbols.symbol(explicitMembers[0])?.flags.contains(.synthetic) != true)
    }
}

extension LoweringPassRegressionTests {
    @Test
    func testDataObjectHashCodeSynthesisIncludesNestedObjects() throws {
        let source = """
        data object DataObject {
            data object Inner
        }
        class Host {
            data object Inner
        }
        fun dataObjectHashCodes(): Int =
            DataObject.hashCode() + DataObject.Inner.hashCode() + Host.Inner.hashCode()
        """
        let ctx = try loweringContext(from: source, moduleName: "DataObjectHashCode", emit: .kirDump, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)

        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        let hashCodeName = ctx.interner.intern("hashCode")
        let objectNames = [
            [ctx.interner.intern("DataObject")],
            [ctx.interner.intern("DataObject"), ctx.interner.intern("Inner")],
            [ctx.interner.intern("Host"), ctx.interner.intern("Inner")],
        ]
        let hashCodeSymbols = try objectNames.map { objectFQName -> SymbolID in
            let symbol = try #require(
                sema.symbols.lookupAll(fqName: objectFQName + [hashCodeName]).first {
                    sema.symbols.symbol($0)?.flags.contains(.synthetic) == true
                },
                "a data object must have a synthetic hashCode() declaration"
            )
            let function = try #require(
                findAllKIRFunctions(in: module).first { $0.symbol == symbol },
                "the synthetic hashCode() declaration must have a KIR body"
            )
            let constants = function.body.compactMap { instruction -> Int64? in
                guard case let .constValue(_, .intLiteral(value)) = instruction else { return nil }
                return value
            }
            #expect(constants.contains(where: { $0 != 0 }), "hashCode() should return a non-zero name hash")
            return symbol
        }

        let callerBody = try findKIRFunctionBody(
            named: "dataObjectHashCodes", in: module, interner: ctx.interner
        )
        let calledSymbols = callerBody.compactMap { instruction -> SymbolID? in
            guard case let .call(symbol, _, _, _, _, _, _, _) = instruction else { return nil }
            return symbol
        }
        for hashCodeSymbol in hashCodeSymbols {
            #expect(calledSymbols.contains(hashCodeSymbol), "calls should resolve to each generated hashCode() body")
        }
    }

    @Test
    func testDataObjectToStringSatisfiesInheritedAbstractMember() throws {
        let source = """
        abstract class WithAbstractToString {
            abstract override fun toString(): String
        }
        data object InheritedFromAbstract : WithAbstractToString()
        fun renderDataObject(): String = InheritedFromAbstract.toString()
        """
        let ctx = try loweringContext(from: source, moduleName: "DataObjectAbstractToString", emit: .kirDump, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)

        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        let objectName = ctx.interner.intern("InheritedFromAbstract")
        let toStringName = ctx.interner.intern("toString")
        let toStringSymbol = try #require(
            sema.symbols.lookupAll(fqName: [objectName, toStringName]).first {
                sema.symbols.symbol($0)?.flags.contains(.synthetic) == true
            }
        )
        let function = try #require(findAllKIRFunctions(in: module).first { $0.symbol == toStringSymbol })
        let stringConstants = function.body.compactMap { instruction -> String? in
            guard case let .constValue(_, .stringLiteral(value)) = instruction else { return nil }
            return ctx.interner.resolve(value)
        }
        #expect(stringConstants.contains("InheritedFromAbstract"))
    }
}
#endif
