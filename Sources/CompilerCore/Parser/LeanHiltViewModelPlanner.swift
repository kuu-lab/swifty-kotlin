import CompilerJVMABI

/// Typed Swift façade for the Lean Hilt ViewModel classpath and call plans.
/// The scan byte format is little-endian and mirrors the runtime parser:
/// schema, Compose presence, then the Hilt facade, local-owner object, and
/// lifecycle ViewModel facade groups in that order.
package enum LeanHiltViewModelPlanner {
    package static let hiltFacade = "androidx/hilt/navigation/compose/HiltViewModelKt"
    package static let viewModelFacade = "androidx/lifecycle/viewmodel/compose/ViewModelKt"
    package static let localOwner = "androidx/lifecycle/viewmodel/compose/LocalViewModelStoreOwner"

    package enum Version: Hashable {
        case none, legacy, keyed

        fileprivate init?(rawValue: UInt64) {
            switch rawValue {
            case 0: self = .none
            case 1: self = .legacy
            case 2: self = .keyed
            default: return nil
            }
        }
    }

    package enum Rejection: Hashable {
        case none, noComposeRuntime, incompleteFacade, reifiedWrongStaticness, reifiedInaccessible, unsupportedKeyedVersion, missingReified, missingOwnerAccessor, missingFactory, missingViewModel

        fileprivate init?(rawValue: UInt64) {
            switch rawValue {
            case 0: self = .none
            case 1: self = .noComposeRuntime
            case 2: self = .incompleteFacade
            case 3: self = .reifiedWrongStaticness
            case 4: self = .reifiedInaccessible
            case 5: self = .unsupportedKeyedVersion
            case 6: self = .missingReified
            case 7: self = .missingOwnerAccessor
            case 8: self = .missingFactory
            case 9: self = .missingViewModel
            default: return nil
            }
        }
    }

    package struct ClasspathPlan: Equatable {
        package let compatible: Bool
        package let version: Version
        package let rejection: Rejection
        package let reifiedIndex: Int?
        package let ownerIndex: Int?
        package let factoryIndex: Int?
        package let modelIndex: Int?
        let observations: UInt64
    }

    package static func classifyReified(owner: String, name: String, descriptor: String) -> Version {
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

    package static func classpathPlan(
        hasComposeRuntime: Bool,
        hiltFacade: CompilerJVMABI.JVMClassInfo?,
        localOwner: CompilerJVMABI.JVMClassInfo?,
        viewModelFacade: CompilerJVMABI.JVMClassInfo?
    ) -> ClasspathPlan {
        var bytes: [UInt8] = []
        JVMClasspathScanEncoding.appendU64(&bytes, 1)
        JVMClasspathScanEncoding.appendU64(&bytes, hasComposeRuntime ? 1 : 0)
        JVMClasspathScanEncoding.appendClassInput(&bytes, expectedOwner: Self.hiltFacade, info: hiltFacade)
        JVMClasspathScanEncoding.appendClassInput(&bytes, expectedOwner: Self.localOwner, info: localOwner)
        JVMClasspathScanEncoding.appendClassInput(&bytes, expectedOwner: Self.viewModelFacade, info: viewModelFacade)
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
