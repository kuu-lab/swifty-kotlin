import Foundation

/// Typed Swift façade for the Lean AndroidX Context service classpath and
/// lowering plans. Scan bytes are little-endian and mirror the runtime parser:
/// schema, facade class input, Context presence, then the ContextCompat class
/// input. Strings are UInt64 byte lengths followed by UTF-8 bytes.
enum LeanAndroidXContextServicePlanner {
    enum Rejection: UInt64 {
        case none = 0
        case incompleteFacade = 1
        case missingEntry = 2
        case missingContext = 3
        case missingCompatClass = 4
        case missingCompatMethod = 5
    }

    enum ReceiverSource: UInt64 {
        case none = 0
        case providedValue = 1
        case expression = 2
        case implicitExtension = 3
    }

    enum CallError: UInt64 {
        case none = 0
        case missingReceiver = 1
        case missingReifiedType = 2
    }

    struct EntryIdentity: Equatable {
        let entryShape: Bool
        let staticEntry: Bool
    }

    struct ClasspathPlan: Equatable {
        let compatible: Bool
        let rejection: Rejection
        let entryIndex: Int?
        let methodIndex: Int?
        let observations: UInt64
    }

    struct CallPlan: Equatable {
        let apply: Bool
        let error: CallError
        let receiverSource: ReceiverSource
        let argumentCount: UInt64
        let receiverFirst: Bool
        let classTokenSecond: Bool
        let usesExpressionType: Bool
    }

    private static func appendU64(_ bytes: inout [UInt8], _ value: UInt64) {
        for shift in stride(from: 0, through: 56, by: 8) {
            bytes.append(UInt8(truncatingIfNeeded: value >> UInt64(shift)))
        }
    }

    private static func appendString(_ bytes: inout [UInt8], _ string: String) {
        let stringBytes = [UInt8](string.utf8)
        appendU64(&bytes, UInt64(stringBytes.count))
        bytes.append(contentsOf: stringBytes)
    }

    private static func appendMethod(_ bytes: inout [UInt8], _ method: JVMForeignMethod) {
        appendString(&bytes, method.name)
        appendString(&bytes, method.descriptor)
        var flags: UInt64 = 0
        if method.isStatic { flags |= 1 }
        if method.isProtected { flags |= 2 }
        if method.isPackagePrivate { flags |= 4 }
        appendU64(&bytes, flags)
    }

    private static func facadeStatus(_ info: JVMClassInfo?) -> UInt64 {
        guard let info else { return 0 }
        guard let fileFacade = info.isKotlinFileFacade else { return 1 }
        return fileFacade ? 3 : 2
    }

    private static func appendClassInput(
        _ bytes: inout [UInt8],
        expectedOwner: String,
        info: JVMClassInfo?
    ) {
        appendU64(&bytes, info == nil ? 0 : 1)
        appendU64(&bytes, facadeStatus(info))
        appendString(&bytes, info?.name ?? expectedOwner)
        let methods = info?.methods ?? []
        appendU64(&bytes, UInt64(methods.count))
        for method in methods {
            appendMethod(&bytes, method)
        }
    }

    private static func decodeIndex(_ plusOne: UInt64) -> Int? {
        guard plusOne != 0, plusOne <= UInt64(Int.max) else { return nil }
        return Int(plusOne) - 1
    }

    static func entryIdentity(owner: String, name: String, descriptor: String, isStatic: Bool) -> EntryIdentity {
        var bytes: [UInt8] = []
        appendU64(&bytes, 1)
        appendString(&bytes, owner)
        appendString(&bytes, name)
        appendString(&bytes, descriptor)
        appendU64(&bytes, isStatic ? 1 : 0)
        let result = requireLeanResult(LeanParser.runScan(AndroidXContextServiceMethodIdentityInput(bytes: bytes)))
        precondition(result.wellFormed == 1, "Lean rejected a well-formed AndroidX Context service identity scan")
        return EntryIdentity(entryShape: result.entryShape != 0, staticEntry: result.staticEntry != 0)
    }

    static func classpathPlan(
        facade: JVMClassInfo?,
        contextPresent: Bool,
        compat: JVMClassInfo?
    ) -> ClasspathPlan {
        var bytes: [UInt8] = []
        appendU64(&bytes, 1)
        appendClassInput(&bytes, expectedOwner: JVMAndroidXContextService.facade, info: facade)
        appendU64(&bytes, contextPresent ? 1 : 0)
        appendClassInput(&bytes, expectedOwner: JVMAndroidXContextService.compat, info: compat)
        let result = requireLeanResult(LeanParser.runScan(AndroidXContextServiceClasspathInput(bytes: bytes)))
        precondition(result.wellFormed == 1, "Lean rejected a well-formed AndroidX Context service classpath scan")
        guard let rejection = Rejection(rawValue: result.rejection) else {
            preconditionFailure("Lean returned an unknown AndroidX Context service rejection")
        }
        return ClasspathPlan(
            compatible: result.compatible != 0,
            rejection: rejection,
            entryIndex: decodeIndex(result.entryPlusOne),
            methodIndex: decodeIndex(result.methodPlusOne),
            observations: result.observations
        )
    }

    static func callPlan(
        hasProvidedValue: Bool,
        hasReceiverExpression: Bool,
        hasImplicitExtension: Bool,
        hasReifiedType: Bool
    ) -> CallPlan {
        let result = requireLeanResult(LeanParser.runWordBatch([AndroidXContextServiceCallPlanInput(
            hasProvidedValue: hasProvidedValue ? 1 : 0,
            hasReceiverExpression: hasReceiverExpression ? 1 : 0,
            hasImplicitExtension: hasImplicitExtension ? 1 : 0,
            hasReifiedType: hasReifiedType ? 1 : 0
        )])?.first)
        guard let error = CallError(rawValue: result.error),
              let receiverSource = ReceiverSource(rawValue: result.receiverSource)
        else {
            preconditionFailure("Lean returned an unknown AndroidX Context service call plan")
        }
        return CallPlan(
            apply: result.apply != 0,
            error: error,
            receiverSource: receiverSource,
            argumentCount: result.argumentCount,
            receiverFirst: result.receiverFirst != 0,
            classTokenSecond: result.classTokenSecond != 0,
            usesExpressionType: result.usesExpressionType != 0
        )
    }
}
