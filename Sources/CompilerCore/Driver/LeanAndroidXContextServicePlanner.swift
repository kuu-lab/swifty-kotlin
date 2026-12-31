import Foundation

/// Typed Swift façade for the Lean AndroidX Context service classpath plan. Scan bytes are little-endian and mirror the runtime parser:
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

    static func classpathPlan(
        facade: JVMClassInfo?,
        contextPresent: Bool,
        compat: JVMClassInfo?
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
