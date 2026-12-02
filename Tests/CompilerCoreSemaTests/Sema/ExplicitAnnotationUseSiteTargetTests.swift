@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ExplicitAnnotationUseSiteTargetTests {
    private static let declarations = """
    @Target(AnnotationTarget.PROPERTY) annotation class PropertyMark
    @Target(AnnotationTarget.FIELD) annotation class FieldMark
    @Target(AnnotationTarget.PROPERTY_GETTER) annotation class GetterMark
    @Target(AnnotationTarget.PROPERTY_SETTER) annotation class SetterMark
    @Target(AnnotationTarget.VALUE_PARAMETER) annotation class ReceiverMark
    class Delegate {
        operator fun getValue(thisRef: Any?, property: Any?): Int = 42
    }
    """

    @Test
    func preservesSymbolsTypesAndAnnotationMetadata() throws {
        let ctx = try semaContext(from: Self.declarations + "\n" + """
        @property:PropertyMark @field:FieldMark @get:GetterMark @set:SetterMark var stored: Int = 0
        @delegate:FieldMark val delegated: Int by Delegate()
        fun @receiver:ReceiverMark String.measured(): Int = 1
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let stored = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern("stored")]))
        let delegated = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern("delegated")]))
        let measured = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern("measured")]))

        #expect(sema.symbols.symbol(stored)?.kind == .property)
        #expect(sema.symbols.propertyType(for: stored) == sema.types.intType)
        #expect(sema.symbols.annotations(for: stored).compactMap(\.useSiteTarget) == ["property", "field", "get", "set"])
        #expect(sema.symbols.symbol(delegated)?.kind == .property)
        #expect(sema.symbols.propertyType(for: delegated) == sema.types.intType)
        #expect(sema.symbols.annotations(for: delegated).compactMap(\.useSiteTarget) == ["delegate"])
        #expect(sema.symbols.symbol(measured)?.kind == .function)
        let signature = try #require(sema.symbols.functionSignature(for: measured))
        #expect(signature.receiverType == sema.types.stringType)
        #expect(signature.returnType == sema.types.intType)
        #expect(sema.symbols.annotations(for: measured).compactMap(\.useSiteTarget) == ["receiver"])
    }

    @Test
    func preservesTargetAndStorageDiagnostics() throws {
        let code = "KSWIFTK-SEMA-ANNOTATION-TARGET"
        _ = try semaContext(from: Self.declarations + "\n" + """
        @property:FieldMark val property: Int = 1
        @field:FieldMark val backingField: Int by Delegate()
        @delegate:FieldMark val delegateField: Int = 2
        @get:SetterMark @set:GetterMark var accessors: Int = 3
        fun @receiver:PropertyMark String.badReceiver(): Int = 4
        """, expecting: [
            .error(code, containing: "Annotation 'FieldMark' is not applicable to a property."),
            .error(code, containing: "Annotation 'FieldMark' is not applicable to a backing field."),
            .error(code, containing: "Annotation 'FieldMark' is not applicable to a delegate storage field."),
            .error(code, containing: "Annotation 'SetterMark' is not applicable to a property getter."),
            .error(code, containing: "Annotation 'GetterMark' is not applicable to a property setter."),
            .error(code, containing: "Annotation 'PropertyMark' is not applicable to an extension receiver."),
        ], includeStdlib: false)
    }
}
