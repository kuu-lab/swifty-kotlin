/// Physical default-call convention shared by classpath projection and JVM
/// call lowering. Source eligibility and marker policy remain plugin-owned.
package struct JVMImportedComposeCall {
    package enum Convention {
        case composable(changedMasks: Int)
        case kotlinDefault(extensionReceiver: Bool)
    }

    package let defaultMask: Int32
    package var contentParameter: Int? = nil
    package var convention: Convention = .composable(changedMasks: 1)

    package init(defaultMask: Int32, contentParameter: Int? = nil,
                 convention: Convention = .composable(changedMasks: 1)) {
        self.defaultMask = defaultMask
        self.contentParameter = contentParameter
        self.convention = convention
    }

    package func usesDefault(at index: Int) -> Bool {
        UInt32(bitPattern: defaultMask) & (1 << index) != 0
    }

    package var hasExtensionReceiver: Bool {
        if case .kotlinDefault(extensionReceiver: true) = convention { return true }
        return false
    }
}
