import Foundation

/// Indices (`Int32` fields named `*Index` or inside list values) refer to
/// the *file-local* tables — `types`, `signatures`, `strings`, `bodies`,
/// `fileEntries` — resolved through ``KlibIrModule``. Every symbol `Int64`
/// is a `BinarySymbolData` code: `(signatureIndex << 8) | kind`.

package enum KlibSymbolKind: Int, Sendable, CustomStringConvertible {
    case function = 0
    case constructor = 1
    case enumEntry = 2
    case field = 3
    case valueParameter = 4
    case returnableBlock = 5
    case `class` = 6
    case typeParameter = 7
    case variable = 8
    case anonymousInit = 9
    case standaloneField = 10
    case receiverParameter = 11
    case property = 12
    case localDelegatedProperty = 13
    case typeAlias = 14
    case file = 15

    package var description: String {
        switch self {
        case .function: "function"
        case .constructor: "constructor"
        case .enumEntry: "enumEntry"
        case .field: "field"
        case .valueParameter: "valueParameter"
        case .returnableBlock: "returnableBlock"
        case .class: "class"
        case .typeParameter: "typeParameter"
        case .variable: "variable"
        case .anonymousInit: "anonymousInit"
        case .standaloneField: "standaloneField"
        case .receiverParameter: "receiverParameter"
        case .property: "property"
        case .localDelegatedProperty: "localDelegatedProperty"
        case .typeAlias: "typeAlias"
        case .file: "file"
        }
    }
}

package struct KlibSignatureKey: Hashable, Sendable {
    package let fileIndex: Int
    package let signatureIndex: Int

    package init(fileIndex: Int, signatureIndex: Int) {
        self.fileIndex = fileIndex
        self.signatureIndex = signatureIndex
    }
}

package struct KlibSymbolRef: Equatable, Sendable {
    package let signatureIndex: Int
    package let kind: KlibSymbolKind

    package init?(_ code: Int64) {
        guard let kind = KlibSymbolKind(rawValue: Int(code & 0xFF)) else { return nil }
        self.signatureIndex = Int(UInt64(bitPattern: code) >> 8)
        self.kind = kind
    }
}

package struct KlibCoordinates: Equatable, Sendable {
    package let start: Int32
    package let end: Int32
}

package enum KlibBinaryEncoding {
    package static func decodeLattice(_ code: Int64) -> (first: Int32, second: Int32) {
        let decoded = leanDecode(code, usesZigZag: false)
        return (
            Int32(bitPattern: UInt32(truncatingIfNeeded: decoded.first)),
            Int32(bitPattern: UInt32(truncatingIfNeeded: decoded.second))
        )
    }

    package static func decodeNameAndType(_ code: Int64) -> (nameIndex: Int32, typeIndex: Int32) {
        let pair = decodeLattice(code)
        return (nameIndex: pair.first, typeIndex: pair.second)
    }

    /// `BinaryCoordinatesEncoding`: lattice of `(start, end - start)`;
    /// local coordinates zigzag-encode the signed `start`.
    package static func decodeCoordinates(_ code: Int64, usesZigZag: Bool) -> KlibCoordinates {
        let decoded = leanDecode(code, usesZigZag: usesZigZag)
        return KlibCoordinates(
            start: Int32(bitPattern: UInt32(truncatingIfNeeded: decoded.start)),
            end: Int32(bitPattern: UInt32(truncatingIfNeeded: decoded.finish))
        )
    }

    /// `BinaryTypeProjection`: `0` = `*`, otherwise
    /// `(typeIndex << 2) | (varianceOrdinal + 1)`.
    package static func decodeTypeProjection(_ code: Int64) -> KlibTypeArgument {
        let decoded = leanDecode(code, usesZigZag: false)
        guard decoded.projectionIsStar == 0 else { return .star }
        let variance = KlibVariance(rawValue: Int(decoded.projectionOrdinal)) ?? .invariant
        return .type(
            index: Int32(bitPattern: UInt32(truncatingIfNeeded: decoded.projectionTypeIndex)),
            variance: variance
        )
    }

    private static func leanDecode(_ code: Int64, usesZigZag: Bool) -> KlibBinaryEncodingResult {
        guard let decoded = LeanParser.klibBinaryEncoding(code: code, usesZigZag: usesZigZag) else {
            preconditionFailure("Lean KLIB binary encoding is unavailable")
        }
        return decoded
    }
}

package enum KlibIdSignature: Equatable {
    case common(packageFqName: [Int32], declarationFqName: [Int32], memberId: Int64?, flags: Int64, debugInfo: Int32?)
    case accessor(propertySignature: Int32, name: Int32, hashId: Int64, flags: Int64, debugInfo: Int32?)
    case fileLocal(container: Int32, localId: Int64)
    case scopedLocal(Int32)
    case composite(container: Int32, inner: Int32)
    case local(fqName: [Int32], hash: Int64?)
    case file
}

package indirect enum KlibPublicSignature: Hashable {
    case common(packageName: [String], declarationName: [String], memberId: Int64?, flags: Int64)
    case accessor(property: KlibPublicSignature, name: String, hashId: Int64, flags: Int64)
    case composite(container: KlibPublicSignature, inner: KlibPublicSignature)
}

package enum KlibVisibility: Int { case `internal` = 0, `private` = 1, protected = 2, `public` = 3, privateToThis = 4, local = 5 }
package enum KlibModality: Int { case final = 0, open = 1, abstract = 2, sealed = 3 }
package enum KlibMemberKind: Int { case declaration = 0, fakeOverride = 1, delegation = 2, synthesized = 3 }
package enum KlibClassKind: Int { case `class` = 0, interface = 1, enumClass = 2, enumEntry = 3, annotationClass = 4, object = 5, companionObject = 6 }
package enum KlibVariance: Int { case `in` = 0, out = 1, invariant = 2 }

/// `IrFlags` bit layout (extends metadata `Flags`): bit 0
/// `hasAnnotations`, bits 1–3 `visibility`, bits 4–5 `modality`; the rest
/// is declaration-specific.
package struct KlibIrFlags {
    package let raw: UInt64
    private let decoded: KlibIrFlagsResult

    package init(raw: UInt64) {
        self.raw = raw
        self.decoded = requireLeanResult(LeanParser.klibIrFlags(raw: raw))
    }

    package var visibility: KlibVisibility { KlibVisibility(rawValue: Int(decoded.visibility)) ?? .public }
    package var modality: KlibModality { KlibModality(rawValue: Int(decoded.modality)) ?? .final }

    package var classKind: KlibClassKind { KlibClassKind(rawValue: Int(decoded.classKind)) ?? .class }
    package var isData: Bool { decoded.isData }
    package var isExpectClass: Bool { decoded.isExpectClass }
    package var isValueClass: Bool { decoded.isValueClass }
    package var isFunInterface: Bool { decoded.isFunInterface }

    package var memberKind: KlibMemberKind { KlibMemberKind(rawValue: Int(decoded.memberKind)) ?? .declaration }
    package var isOperator: Bool { decoded.isOperator }
    package var isInfix: Bool { decoded.isInfix }
    package var isInline: Bool { decoded.isInline }
    package var isTailrec: Bool { decoded.isTailrec }
    package var isExternalFunction: Bool { decoded.isExternalFunction }
    package var isSuspend: Bool { decoded.isSuspend }
    package var isExpectFunction: Bool { decoded.isExpectFunction }
    package var hasNonStableParameterNames: Bool { decoded.hasNonStableParameterNames }
    /// `IrFlags.IS_PRIMARY` for constructors (aliases the function's
    /// non-stable-names bit).
    package var isPrimaryConstructor: Bool { decoded.isPrimaryConstructor }
    package var isVar: Bool { decoded.isVar }
    package var isConst: Bool { decoded.isConst }
    package var isExpectProperty: Bool { decoded.isExpectProperty }
    package var isInlineAccessor: Bool { decoded.isInlineAccessor }

    package var typeParameterVariance: KlibVariance { KlibVariance(rawValue: Int(decoded.typeParameterVariance)) ?? .invariant }
    package var isReified: Bool { decoded.isReified }

    package var isActual: Bool { decoded.isActual }

    package var isFinalField: Bool { decoded.isFinalField }
    package var isStaticField: Bool { decoded.isStaticField }
    package var isFakeOverrideField: Bool { decoded.isFakeOverrideField }

    package var isLocalVar: Bool { decoded.isLocalVar }
}

package enum KlibTypeNullability: Int {
    case markedNullable = 0
    case notSpecified = 1
    case definitelyNotNull = 2
}

package enum KlibTypeArgument: Equatable {
    case star
    case type(index: Int32, variance: KlibVariance)
}

package struct KlibAnnotation {
    package var symbol: KlibSymbolRef
    package var arguments: [KlibIrExpression]
    package var localCoordinates: KlibCoordinates?
}

package enum KlibIrType {
    case simple(classifier: KlibSymbolRef, nullability: KlibTypeNullability, arguments: [KlibTypeArgument], annotations: [KlibAnnotation])
    case legacySimple(classifier: KlibSymbolRef, hasQuestionMark: Bool, arguments: [KlibTypeArgument], annotations: [KlibAnnotation])
    case dynamic(annotations: [KlibAnnotation])
    case error(annotations: [KlibAnnotation])
    case definitelyNotNull(types: [Int32])
}

package struct KlibDeclBase {
    package var symbol: KlibSymbolRef
    package var flags: KlibIrFlags
    package var annotations: [KlibAnnotation]
}

package struct KlibNameAndType: Equatable {
    package var nameIndex: Int32
    package var typeIndex: Int32
}

package struct KlibAnonymousInit {
    package var bodyIndex: Int32
}

package struct KlibClass {
    package var base: KlibDeclBase
    package var nameIndex: Int32
    package var typeParameters: [KlibTypeParameter]
    package var declarations: [KlibIrDeclaration]
    package var superTypes: [Int32]
    package var inlineClassRepresentation: KlibInlineClassRepresentation?
    package var sealedSubclasses: [KlibSymbolRef]
}

package struct KlibInlineClassRepresentation {
    package var underlyingPropertyType: Int32
}

package struct KlibConstructor {
    package var base: KlibFunctionBase
}

package struct KlibEnumEntry {
    package var base: KlibDeclBase
    package var nameIndex: Int32
}

package struct KlibField {
    package var base: KlibDeclBase
    package var nameType: KlibNameAndType
    package var initializerIndex: Int32?
}

package struct KlibFunctionBase {
    package var base: KlibDeclBase
    package var nameType: KlibNameAndType
    package var typeParameters: [KlibTypeParameter]
    package var dispatchReceiver: KlibValueParameter?
    package var contextParameters: [KlibValueParameter]
    package var extensionReceiver: KlibValueParameter?
    package var regularParameters: [KlibValueParameter]
    package var bodyIndex: Int32?
}

package struct KlibFunction {
    package var base: KlibFunctionBase
    package var overridden: [KlibSymbolRef]
}

package struct KlibLocalDelegatedProperty {
    package var nameType: KlibNameAndType
    package var delegate: KlibVariable?
    package var getter: KlibFunction?
    package var setter: KlibFunction?
}

package struct KlibProperty {
    package var base: KlibDeclBase
    package var nameIndex: Int32
    package var backingField: KlibField?
    package var getter: KlibFunction?
    package var setter: KlibFunction?
}

package struct KlibVariable {
    package var base: KlibDeclBase
    package var nameType: KlibNameAndType
    package var initializer: KlibIrExpression?
}

package struct KlibValueParameter {
    package var base: KlibDeclBase
    package var nameType: KlibNameAndType
    package var varargElementType: Int32?
    package var defaultValueIndex: Int32?
}

package struct KlibTypeParameter {
    package var base: KlibDeclBase
    package var nameIndex: Int32
    package var superTypes: [Int32]
}

package struct KlibTypeAlias {
    package var base: KlibDeclBase
    package var nameType: KlibNameAndType
}

package enum KlibIrDeclaration {
    case anonymousInit(KlibAnonymousInit)
    case `class`(KlibClass)
    case constructor(KlibConstructor)
    case enumEntry(KlibEnumEntry)
    case field(KlibField)
    case function(KlibFunction)
    case property(KlibProperty)
    case typeParameter(KlibTypeParameter)
    case variable(KlibVariable)
    case valueParameter(KlibValueParameter)
    case localDelegatedProperty(KlibLocalDelegatedProperty)
    case typeAlias(KlibTypeAlias)
}

/// `MemberAccessCommonPre_2_4_0` merged with the post-2.4 call-site fields.
package struct KlibMemberAccess {
    /// Pre-2.4 field 1.
    package var dispatchReceiver: KlibIrExpression?
    /// Pre-2.4 field 2.
    package var extensionReceiver: KlibIrExpression?
    /// Pre-2.4 field 3 (`NullableIrExpression` list).
    package var regularArguments: [KlibIrExpression?]
    /// Pre-2.4 field 6 (`argument_pre_2_4_0`).
    package var argumentsPre240: [KlibIrExpression?]
    /// 2.4+ `argument` list on the call message itself.
    package var arguments: [KlibIrExpression]
}

package struct KlibFieldAccess {
    package var symbol: KlibSymbolRef
    package var receiver: KlibIrExpression?
}

package struct KlibLoop {
    package var loopId: Int32
    package var condition: KlibIrExpression
    package var body: KlibIrExpression?
}

package enum KlibTypeOperator: Int {
    case cast = 1, implicitCast = 2, implicitNotNull = 3, implicitCoercionToUnit = 4
    case implicitIntegerCoercion = 5, safeCast = 6, `is` = 7, notIs = 8
    case samConversion = 9, implicitDynamicCast = 10, reinterpretCast = 11
}

package enum KlibDynamicOperator: Int {
    case unaryPlus = 1, unaryMinus = 2, excl = 3
    case prefixIncrement = 4, postfixIncrement = 5, prefixDecrement = 6, postfixDecrement = 7
    case binaryPlus = 8, binaryMinus = 9, mul = 10, div = 11, mod = 12
    case gt = 13, lt = 14, ge = 15, le = 16
    case eqeq = 17, exclEq = 18, eqeqeq = 19, exclEqEq = 20
    case andAnd = 21, orOr = 22
    case eq = 23, plusEq = 24, minusEq = 25, mulEq = 26, divEq = 27, modEq = 28
    case arrayAccess = 29, invoke = 30
}

package enum KlibVarargElement {
    case expression(KlibIrExpression)
    case spread(expression: KlibIrExpression, globalCoordinates: KlibCoordinates?, localCoordinates: KlibCoordinates?)
}

package indirect enum KlibIrExpressionKind {
    case constNull
    case constBool(Bool)
    case constChar(Int32)
    case constByte(Int32)
    case constShort(Int32)
    case constInt(Int32)
    case constLong(Int64)
    case constFloat(UInt32)
    case constDouble(UInt64)
    case constString(Int32)
    case getValue(symbol: KlibSymbolRef, originName: Int32?)
    case setValue(symbol: KlibSymbolRef, value: KlibIrExpression, originName: Int32?)
    case call(symbol: KlibSymbolRef, memberAccess: KlibMemberAccess, `super`: KlibSymbolRef?, originName: Int32?)
    case constructorCall(symbol: KlibSymbolRef, constructorTypeArgumentsCount: Int32, memberAccess: KlibMemberAccess, originName: Int32?)
    case block(statements: [KlibIrStatement], originName: Int32?)
    case returnableBlock(symbol: KlibSymbolRef, statements: [KlibIrStatement], originName: Int32?)
    case inlinedFunctionBlock(symbol: KlibSymbolRef?, fileEntry: KlibFileEntry?, fileEntryId: Int32?, statements: [KlibIrStatement], originName: Int32?, startOffset: Int32, endOffset: Int32)
    case `return`(target: KlibSymbolRef, value: KlibIrExpression)
    case when(branches: [KlibIrStatement], originName: Int32?)
    case typeOp(operator: KlibTypeOperator, operandType: Int32, argument: KlibIrExpression)
    case getField(access: KlibFieldAccess, originName: Int32?)
    case setField(access: KlibFieldAccess, value: KlibIrExpression, originName: Int32?)
    case getObject(symbol: KlibSymbolRef)
    case getClass(argument: KlibIrExpression)
    case classReference(classSymbol: KlibSymbolRef, classType: Int32)
    case getEnumValue(symbol: KlibSymbolRef)
    case composite(statements: [KlibIrStatement], originName: Int32?)
    case `break`(loopId: Int32, label: Int32?)
    case `continue`(loopId: Int32, label: Int32?)
    case `while`(loop: KlibLoop)
    case doWhile(loop: KlibLoop)
    case delegatingConstructorCall(symbol: KlibSymbolRef, memberAccess: KlibMemberAccess)
    case enumConstructorCall(symbol: KlibSymbolRef, memberAccess: KlibMemberAccess)
    case instanceInitializerCall(symbol: KlibSymbolRef)
    case stringConcat(arguments: [KlibIrExpression])
    case `throw`(value: KlibIrExpression)
    case `try`(result: KlibIrExpression, catches: [KlibIrStatement], finally: KlibIrExpression?)
    case vararg(elementType: Int32, elements: [KlibVarargElement])
    case dynamicMember(memberName: Int32, receiver: KlibIrExpression)
    case dynamicOperator(operator: KlibDynamicOperator, receiver: KlibIrExpression, arguments: [KlibIrExpression])
    case localDelegatedPropertyReference(delegate: KlibSymbolRef?, getter: KlibSymbolRef?, setter: KlibSymbolRef?, symbol: KlibSymbolRef, originName: Int32?)
    case functionExpression(function: KlibFunction, originName: Int32)
    case functionReference(symbol: KlibSymbolRef, memberAccess: KlibMemberAccess, reflectionTarget: KlibSymbolRef?, originName: Int32?)
    case propertyReference(field: KlibSymbolRef?, getter: KlibSymbolRef?, setter: KlibSymbolRef?, symbol: KlibSymbolRef, memberAccess: KlibMemberAccess, originName: Int32?)
    case richFunctionReference(boundValues: [KlibIrExpression], reflectionTarget: KlibSymbolRef?, overriddenFunction: KlibSymbolRef, invokeFunction: KlibFunction, flags: UInt64, originName: Int32?)
    case richPropertyReference(boundValues: [KlibIrExpression], reflectionTarget: KlibSymbolRef?, getterFunction: KlibFunction, setterFunction: KlibFunction?, originName: Int32?)
    case errorExpression(description: Int32)
    case errorCallExpression(description: Int32, receiver: KlibIrExpression?, valueArguments: [KlibIrExpression])
    case missingExpression
}

package struct KlibIrExpression {
    package var kind: KlibIrExpressionKind
    /// Index into `types`; `-1` marks the proto default.
    package var typeIndex: Int32
    package var globalCoordinates: KlibCoordinates?
    package var localCoordinates: KlibCoordinates?
}

package struct KlibIrCatch {
    package var parameter: KlibVariable
    package var result: KlibIrExpression
}

package enum KlibSyntheticBodyKind: Int {
    case enumValues = 1
    case enumValueOf = 2
    case enumEntries = 3
}

package enum KlibIrStatementKind {
    case declaration(KlibIrDeclaration)
    case expression(KlibIrExpression)
    case blockBody(statements: [KlibIrStatement])
    case branch(condition: KlibIrExpression, result: KlibIrExpression)
    case `catch`(KlibIrCatch)
    case syntheticBody(KlibSyntheticBodyKind)
}

package struct KlibIrStatement {
    package var kind: KlibIrStatementKind
}

package struct KlibFileEntry {
    /// `strings` index (2.3.0+); `nameOld` carries the inline string for
    /// older klibs.
    package var nameIndex: Int32?
    package var nameOld: String?
}

package struct KlibIrFile {
    package var declarationIds: [Int32]
    package var fileEntryId: Int32?
    package var fqName: [Int32]
}
