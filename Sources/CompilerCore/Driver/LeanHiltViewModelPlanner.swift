import Foundation

/// Typed Swift façade for the Lean Hilt ViewModel classpath and call plans.
/// The scan byte format is little-endian and mirrors the runtime parser:
/// schema, Compose presence, then the Hilt facade, local-owner object, and
/// lifecycle ViewModel facade groups in that order.
enum LeanHiltViewModelPlanner {
    enum Version: UInt64 {
        case none = 0
        case legacy = 1
        case keyed = 2
    }

    enum Rejection: UInt64 {
        case none = 0
        case noComposeRuntime = 1
        case incompleteFacade = 2
        case reifiedWrongStaticness = 3
        case reifiedInaccessible = 4
        case unsupportedKeyedVersion = 5
        case missingReified = 6
        case missingOwnerAccessor = 7
        case missingFactory = 8
        case missingViewModel = 9
    }

    enum CallError: UInt64 {
        case none = 0
        case missingComposerOrType = 1
        case invalidDefaultMask = 2
    }

    enum OwnerSource: UInt64 {
        case none = 0
        case explicit = 1
        case local = 2
    }

    struct ClasspathPlan: Equatable {
        let compatible: Bool
        let version: Version
        let rejection: Rejection
        let reifiedIndex: Int?
        let ownerIndex: Int?
        let factoryIndex: Int?
        let modelIndex: Int?
        let observations: UInt64
    }

    struct CallPlan: Equatable {
        let apply: Bool
        let error: CallError
        let ownerSource: OwnerSource
        let useLocalNullCheck: Bool
        let keyIsNull: Bool
        let extrasAreNull: Bool
        let defaultMask: UInt64
        let defaultMaskWord: UInt64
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

    static func classifyReified(owner: String, name: String, descriptor: String) -> Version {
        var bytes: [UInt8] = []
        appendU64(&bytes, 1)
        appendString(&bytes, owner)
        appendString(&bytes, name)
        appendString(&bytes, descriptor)
        let result = requireLeanResult(LeanParser.runScan(HiltViewModelMethodIdentityInput(bytes: bytes)))
        precondition(result.wellFormed == 1, "Lean rejected a well-formed Hilt method identity scan")
        guard let version = Version(rawValue: result.version) else {
            preconditionFailure("Lean returned an unknown Hilt ViewModel version")
        }
        return version
    }

    static func classpathPlan(
        hasComposeRuntime: Bool,
        hiltFacade: JVMClassInfo?,
        localOwner: JVMClassInfo?,
        viewModelFacade: JVMClassInfo?
    ) -> ClasspathPlan {
        var bytes: [UInt8] = []
        appendU64(&bytes, 1)
        appendU64(&bytes, hasComposeRuntime ? 1 : 0)
        appendClassInput(&bytes, expectedOwner: JVMClasspathIndex.hiltFacade, info: hiltFacade)
        appendClassInput(&bytes, expectedOwner: JVMClasspathIndex.localOwner, info: localOwner)
        appendClassInput(&bytes, expectedOwner: JVMClasspathIndex.viewModelFacade, info: viewModelFacade)
        let result = requireLeanResult(LeanParser.runScan(HiltViewModelClasspathInput(bytes: bytes)))
        precondition(result.wellFormed == 1, "Lean rejected a well-formed Hilt classpath scan")
        guard let version = Version(rawValue: result.version),
              let rejection = Rejection(rawValue: result.rejection)
        else {
            preconditionFailure("Lean returned an unknown Hilt classpath decision")
        }
        return ClasspathPlan(
            compatible: result.compatible != 0,
            version: version,
            rejection: rejection,
            reifiedIndex: decodeIndex(result.reifiedPlusOne),
            ownerIndex: decodeIndex(result.ownerPlusOne),
            factoryIndex: decodeIndex(result.factoryPlusOne),
            modelIndex: decodeIndex(result.modelPlusOne),
            observations: result.observations
        )
    }

    static func callPlan(
        hasExplicitOwner: Bool,
        hasComposer: Bool,
        hasReifiedType: Bool,
        parameterCount: Int = 5,
        defaultIndex: Int = 4,
        maskBitWidth: Int = 32
    ) -> CallPlan {
        let result = requireLeanResult(LeanParser.runWordBatch([HiltViewModelCallPlanInput(
            hasExplicitOwner: hasExplicitOwner ? 1 : 0,
            hasComposer: hasComposer ? 1 : 0,
            hasReifiedType: hasReifiedType ? 1 : 0,
            parameterCount: UInt64(parameterCount),
            defaultIndex: UInt64(defaultIndex),
            maskBitWidth: UInt64(maskBitWidth)
        )])?.first)
        guard let error = CallError(rawValue: result.error),
              let ownerSource = OwnerSource(rawValue: result.ownerSource)
        else {
            preconditionFailure("Lean returned an unknown Hilt call plan")
        }
        return CallPlan(
            apply: result.apply != 0,
            error: error,
            ownerSource: ownerSource,
            useLocalNullCheck: result.useLocalNullCheck != 0,
            keyIsNull: result.keyIsNull != 0,
            extrasAreNull: result.extrasAreNull != 0,
            defaultMask: result.defaultMask,
            defaultMaskWord: result.defaultMaskWord
        )
    }
}
