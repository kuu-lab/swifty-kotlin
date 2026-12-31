import CompilerJVMABI

/// Typed Swift façade for the Lean AndroidX Context service classpath plan. Scan bytes are little-endian and mirror the runtime parser:
/// schema, facade class input, Context presence, then the ContextCompat class
/// input. Strings are UInt64 byte lengths followed by UTF-8 bytes.
package enum LeanAndroidXContextServicePlanner {
    package enum Rejection: Hashable {
        case none, incompleteFacade, missingEntry, missingContext, missingCompatClass, missingCompatMethod

        fileprivate init?(rawValue: UInt64) {
            switch rawValue {
            case 0: self = .none
            case 1: self = .incompleteFacade
            case 2: self = .missingEntry
            case 3: self = .missingContext
            case 4: self = .missingCompatClass
            case 5: self = .missingCompatMethod
            default: return nil
            }
        }
    }

    struct EntryIdentity: Equatable {
        let entryShape: Bool
        let staticEntry: Bool
    }

    package struct ClasspathPlan: Equatable {
        package let compatible: Bool
        package let rejection: Rejection
        package let entryIndex: Int?
        package let methodIndex: Int?
        let observations: UInt64
    }

    static func entryIdentity(owner: String, name: String, descriptor: String, isStatic: Bool) -> EntryIdentity {
        var bytes: [UInt8] = []
        JVMClasspathScanEncoding.appendU64(&bytes, 1)
        JVMClasspathScanEncoding.appendString(&bytes, owner)
        JVMClasspathScanEncoding.appendString(&bytes, name)
        JVMClasspathScanEncoding.appendString(&bytes, descriptor)
        JVMClasspathScanEncoding.appendU64(&bytes, isStatic ? 1 : 0)
        let result = requireLeanResult(LeanParser.runScan(AndroidXContextServiceMethodIdentityInput(bytes: bytes)))
        precondition(result.wellFormed == 1, "Lean rejected a well-formed AndroidX Context service identity scan")
        return EntryIdentity(entryShape: result.entryShape != 0, staticEntry: result.staticEntry != 0)
    }

    package static func classpathPlan(
        facade: CompilerJVMABI.JVMClassInfo?,
        contextPresent: Bool,
        compat: CompilerJVMABI.JVMClassInfo?
    ) -> ClasspathPlan {
        var bytes: [UInt8] = []
        JVMClasspathScanEncoding.appendU64(&bytes, 1)
        JVMClasspathScanEncoding.appendClassInput(&bytes, expectedOwner: JVMAndroidXContextService.facade, info: facade)
        JVMClasspathScanEncoding.appendU64(&bytes, contextPresent ? 1 : 0)
        JVMClasspathScanEncoding.appendClassInput(&bytes, expectedOwner: JVMAndroidXContextService.compat, info: compat)
        let result = requireLeanResult(LeanParser.runScan(AndroidXContextServiceClasspathInput(bytes: bytes)))
        precondition(result.wellFormed == 1, "Lean rejected a well-formed AndroidX Context service classpath scan")
        guard let rejection = Rejection(rawValue: result.rejection) else {
            preconditionFailure("Lean returned an unknown AndroidX Context service rejection")
        }
        return ClasspathPlan(
            compatible: result.compatible != 0,
            rejection: rejection,
            entryIndex: JVMClasspathScanEncoding.decodeIndex(result.entryPlusOne),
            methodIndex: JVMClasspathScanEncoding.decodeIndex(result.methodPlusOne),
            observations: result.observations
        )
    }
}

package enum JVMAndroidXContextService {
    package static let facade = "androidx/core/content/ContextKt"
    package static let compat = "androidx/core/content/ContextCompat"
    static let name = "getSystemService"

    package static func isEntry(owner: String, name: String, descriptor: String) -> Bool {
        LeanAndroidXContextServicePlanner.entryIdentity(
            owner: owner, name: name, descriptor: descriptor, isStatic: false
        ).entryShape
    }

    package static func isEntry(_ method: JVMForeignMethod) -> Bool {
        LeanAndroidXContextServicePlanner.entryIdentity(
            owner: method.owner, name: method.name, descriptor: method.descriptor, isStatic: method.isStatic
        ).staticEntry
    }
}
