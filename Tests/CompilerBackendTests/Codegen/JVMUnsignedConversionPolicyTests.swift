@testable import CompilerCore
import Testing

@Suite
struct JVMUnsignedConversionPolicyTests {
    @Test func copyNeedsNullCheckOnlyForNullableUnsignedArrayConversions() {
        let nullableArray = JVMValueType.unsignedArray(.uint, nullable: true)
        let nullableObject = JVMValueType.reference("java/lang/Object", nullable: true)
        #expect(LeanJVMUnsignedConversionPolicy.needsNullCheck(from: nullableArray, to: nullableObject))
        #expect(!LeanJVMUnsignedConversionPolicy.needsNullCheck(
            from: .reference("kotlin/UIntArray", nullable: true), to: nullableObject
        ))
        #expect(!LeanJVMUnsignedConversionPolicy.needsNullCheck(from: nullableArray, to: nullableArray))
    }

    @Test func callKeepsItsDestinationOrUsesTheRequiredCarrier() {
        let nullableArray = JVMValueType.unsignedArray(.uint, nullable: true)
        let declared = JVMValueType.unsignedArray(.ubyte, nullable: true)
        let nullableObject = JVMValueType.reference("java/lang/Object", nullable: true)
        #expect(LeanJVMUnsignedConversionPolicy.temporaryType(
            for: .call(declaredResult: nullableArray, isSuspend: false),
            valueType: nullableArray, hasInlineContinuation: false
        ) == nil)
        #expect(LeanJVMUnsignedConversionPolicy.temporaryType(
            for: .call(declaredResult: declared, isSuspend: false),
            valueType: nullableArray, hasInlineContinuation: false
        ) == declared)
        #expect(LeanJVMUnsignedConversionPolicy.temporaryType(
            for: .call(declaredResult: declared, isSuspend: true),
            valueType: nullableArray, hasInlineContinuation: true
        ) == nullableObject)
    }

    @Test func arrayAndObjectBoundariesUseTheRequiredCarrier() {
        let nullableArray = JVMValueType.unsignedArray(.ulong, nullable: true)
        let boxedArray = JVMValueType.reference("kotlin/ULongArray", nullable: true)
        let nullableObject = JVMValueType.reference("java/lang/Object", nullable: true)
        let cases: [(LeanJVMUnsignedConversionPolicy.Use, Bool, JVMValueType?)] = [
            (.arrayLoad, false, boxedArray),
            (.arrayStore(arrayType: .reference("[Ljava/lang/Object;", nullable: false)), false, boxedArray),
            (.arrayStore(arrayType: .unsignedArray(.ulong, nullable: false)), false, nil),
            (.arrayStore(arrayType: boxedArray), false, nil),
            (.print, false, nullableObject),
            (.returnValue, false, nil),
            (.returnValue, true, nullableObject),
        ]
        for (use, inlineContinuation, expected) in cases {
            #expect(LeanJVMUnsignedConversionPolicy.temporaryType(
                for: use, valueType: nullableArray, hasInlineContinuation: inlineContinuation
            ) == expected)
            #expect(LeanJVMUnsignedConversionPolicy.temporaryType(
                for: use, valueType: boxedArray, hasInlineContinuation: inlineContinuation
            ) == nil)
        }
    }
}
