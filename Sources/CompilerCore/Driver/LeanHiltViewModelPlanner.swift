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

    static func classifyReified(owner: String, name: String, descriptor: String) -> Version {
        var bytes: [UInt8] = []
        JVMClasspathScanEncoding.appendU64(&bytes, 1)
        JVMClasspathScanEncoding.appendString(&bytes, owner)
        JVMClasspathScanEncoding.appendString(&bytes, name)
        JVMClasspathScanEncoding.appendString(&bytes, descriptor)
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
        JVMClasspathScanEncoding.appendU64(&bytes, 1)
        JVMClasspathScanEncoding.appendU64(&bytes, hasComposeRuntime ? 1 : 0)
        JVMClasspathScanEncoding.appendClassInput(&bytes, expectedOwner: JVMClasspathIndex.hiltFacade, info: hiltFacade)
        JVMClasspathScanEncoding.appendClassInput(&bytes, expectedOwner: JVMClasspathIndex.localOwner, info: localOwner)
        JVMClasspathScanEncoding.appendClassInput(&bytes, expectedOwner: JVMClasspathIndex.viewModelFacade, info: viewModelFacade)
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
            reifiedIndex: JVMClasspathScanEncoding.decodeIndex(result.reifiedPlusOne),
            ownerIndex: JVMClasspathScanEncoding.decodeIndex(result.ownerPlusOne),
            factoryIndex: JVMClasspathScanEncoding.decodeIndex(result.factoryPlusOne),
            modelIndex: JVMClasspathScanEncoding.decodeIndex(result.modelPlusOne),
            observations: result.observations
        )
    }
}
