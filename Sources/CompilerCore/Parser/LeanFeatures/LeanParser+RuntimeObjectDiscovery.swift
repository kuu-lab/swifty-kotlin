import Foundation

package struct LeanRuntimeObjectNamedPath: Equatable {
    package let name: String
    package let path: String

    package init(name: String, path: String) {
        self.name = name
        self.path = path
    }
}

package struct LeanRuntimeObjectABIEvidence: Equatable {
    package let primaryBuildObjects: [String]
    package let secondaryBuildObjects: [String]
    package let flatObjects: [LeanRuntimeObjectNamedPath]

    package init(
        primaryBuildObjects: [String],
        secondaryBuildObjects: [String],
        flatObjects: [LeanRuntimeObjectNamedPath]
    ) {
        self.primaryBuildObjects = primaryBuildObjects
        self.secondaryBuildObjects = secondaryBuildObjects
        self.flatObjects = flatObjects
    }
}

package struct LeanRuntimeObjectProductDirectoryEvidence: Equatable {
    package let name: String
    package let objects: [String]
    package let abi: LeanRuntimeObjectABIEvidence

    package init(name: String, objects: [String], abi: LeanRuntimeObjectABIEvidence) {
        self.name = name
        self.objects = objects
        self.abi = abi
    }
}

package struct LeanRuntimeObjectSearchRootEvidence: Equatable {
    package let directObjects: [String]
    package let directABI: LeanRuntimeObjectABIEvidence
    package let productDirectories: [LeanRuntimeObjectProductDirectoryEvidence]

    package init(
        directObjects: [String],
        directABI: LeanRuntimeObjectABIEvidence,
        productDirectories: [LeanRuntimeObjectProductDirectoryEvidence]
    ) {
        self.directObjects = directObjects
        self.directABI = directABI
        self.productDirectories = productDirectories
    }
}

package struct LeanRuntimeObjectWholeModuleEvidence: Equatable {
    package let objects: [LeanRuntimeObjectNamedPath]
    package let abi: LeanRuntimeObjectABIEvidence

    package init(objects: [LeanRuntimeObjectNamedPath], abi: LeanRuntimeObjectABIEvidence) {
        self.objects = objects
        self.abi = abi
    }
}

package func discoverRuntimeObjectPathsWithLean(
    roots: [LeanRuntimeObjectSearchRootEvidence],
    wholeModule: LeanRuntimeObjectWholeModuleEvidence?
) -> [String] {
    requireLeanResult(LeanParser.runtimeObjectDiscovery(roots: roots, wholeModule: wholeModule))
}

extension LeanParser {
    private static let runtimeObjectDiscoveryEntry = featureSymbol(
        "kswiftk_lean_parser_runtime_object_discovery", as: WordPlan.self
    )

    static func runtimeObjectDiscovery(
        roots: [LeanRuntimeObjectSearchRootEvidence],
        wholeModule: LeanRuntimeObjectWholeModuleEvidence?
    ) -> [String]? {
        guard let entry = runtimeObjectDiscoveryEntry else { return nil }
        var input: [UInt64] = [UInt64(roots.count)]

        func appendPath(_ path: String, to words: inout [UInt64]) {
            let bytes = Array(path.utf8)
            words.append(UInt64(bytes.count))
            words.append(contentsOf: bytes.map(UInt64.init))
        }

        func appendPaths(_ paths: [String], to words: inout [UInt64]) {
            words.append(UInt64(paths.count))
            for path in paths {
                appendPath(path, to: &words)
            }
        }

        func appendNamedPaths(_ paths: [LeanRuntimeObjectNamedPath], to words: inout [UInt64]) {
            words.append(UInt64(paths.count))
            for candidate in paths {
                appendPath(candidate.name, to: &words)
                appendPath(candidate.path, to: &words)
            }
        }

        func appendABI(_ abi: LeanRuntimeObjectABIEvidence, to words: inout [UInt64]) {
            appendPaths(abi.primaryBuildObjects, to: &words)
            appendPaths(abi.secondaryBuildObjects, to: &words)
            appendNamedPaths(abi.flatObjects, to: &words)
        }

        for root in roots {
            appendPaths(root.directObjects, to: &input)
            appendABI(root.directABI, to: &input)
            input.append(UInt64(root.productDirectories.count))
            for directory in root.productDirectories {
                appendPath(directory.name, to: &input)
                appendPaths(directory.objects, to: &input)
                appendABI(directory.abi, to: &input)
            }
        }

        if let wholeModule {
            input.append(1)
            appendNamedPaths(wholeModule.objects, to: &input)
            appendABI(wholeModule.abi, to: &input)
        } else {
            input.append(0)
        }

        var output = [UInt64](repeating: 0, count: input.count + 8)
        let written = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                guard let inputBase = inputBuffer.baseAddress, let outputBase = outputBuffer.baseAddress else {
                    return UInt64.max
                }
                return entry(inputBase, inputBuffer.count, outputBase, outputBuffer.count)
            }
        }
        guard written != UInt64.max, written >= 1, written <= UInt64(output.count) else { return nil }
        let count = Int(written)
        guard output[0] <= UInt64(Int.max) else { return nil }
        let pathCount = Int(output[0])
        var offset = 1
        var paths: [String] = []
        paths.reserveCapacity(pathCount)
        for _ in 0 ..< pathCount {
            guard offset < count,
                  output[offset] <= UInt64(Int.max)
            else { return nil }
            let byteCount = Int(output[offset])
            offset += 1
            guard byteCount <= count - offset else { return nil }
            var bytes: [UInt8] = []
            bytes.reserveCapacity(byteCount)
            for index in offset ..< offset + byteCount {
                guard output[index] <= 255 else { return nil }
                bytes.append(UInt8(output[index]))
            }
            paths.append(String(decoding: bytes, as: UTF8.self))
            offset += byteCount
        }
        guard offset == count else { return nil }
        return paths
    }
}
