package struct JVMBootstrapMethod: Hashable {
    let methodHandle: UInt16
    let arguments: [UInt16]

    package init(methodHandle: UInt16, arguments: [UInt16]) {
        self.methodHandle = methodHandle
        self.arguments = arguments
    }
}

package enum LeanJVMBootstrapMethods {
    package enum Failure: Error, Equatable {
        case tooManyMethods
        case tooManyArguments
        case unavailable
    }

    package static func encode(_ methods: [JVMBootstrapMethod]) throws -> [UInt8] {
        var entries: [UInt64] = []
        for method in methods {
            entries.append(UInt64(method.methodHandle))
            entries.append(UInt64(method.arguments.count))
            entries.append(contentsOf: method.arguments.map(UInt64.init))
        }
        let input = JVMBootstrapMethodsInput(entries: entries, methodCount: UInt64(methods.count))
        guard let result = LeanParser.runScan(input, capacityBoost: entries.count) else {
            throw Failure.unavailable
        }
        switch result.status {
        case .tooManyMethods: throw Failure.tooManyMethods
        case .tooManyArguments: throw Failure.tooManyArguments
        case .malformed: throw Failure.unavailable
        case .encoded:
            guard result.bytes.count == 2 + 2 * entries.count else { throw Failure.unavailable }
            return try result.bytes.map {
                guard let byte = UInt8(exactly: $0) else { throw Failure.unavailable }
                return byte
            }
        }
    }
}
