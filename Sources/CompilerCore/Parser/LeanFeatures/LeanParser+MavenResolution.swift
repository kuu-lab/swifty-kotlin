import Foundation

extension LeanParser {
    static func splitMavenCoordinate(_ text: String) -> (group: Substring, artifact: Substring, version: Substring)? {
        // A colon joined to a combining mark is a different Swift Character.
        let characters: [UInt8] = text.map { $0 == ":" ? 0x3A : 0 }
        guard let result = runScan(MavenCoordinateInput(characters: characters)) else {
            preconditionFailure("Lean Maven coordinate parser is unavailable")
        }
        guard result.valid else { return nil }

        let firstColon = text.index(text.startIndex, offsetBy: Int(result.firstColon))
        let secondColon = text.index(firstColon, offsetBy: Int(result.secondColon - result.firstColon))
        return (
            text[..<firstColon],
            text[text.index(after: firstColon)..<secondColon],
            text[text.index(after: secondColon)...]
        )
    }
}

extension LeanParser {
    private typealias MavenTraversalReadEdge = @convention(c) (
        UnsafeMutableRawPointer, Int, UnsafeMutablePointer<UInt64>, UnsafeMutablePointer<UInt64>
    ) -> UInt8
    private typealias MavenTraversalLoadDescriptor = @convention(c) (
        UnsafeMutableRawPointer, UInt64, UnsafeMutablePointer<UInt>
    ) -> UInt
    private typealias MavenTraversalEmitRequest = @convention(c) (UnsafeMutableRawPointer, UInt64, UInt8) -> Void
    private typealias MavenTraversalFinishModule = @convention(c) (UnsafeMutableRawPointer, UInt64) -> Void
    private typealias MavenTraversalEntry = @convention(c) (
        UnsafeMutableRawPointer, Int, UnsafePointer<UInt64>?, Int,
        MavenTraversalReadEdge, MavenTraversalLoadDescriptor, MavenTraversalEmitRequest, MavenTraversalFinishModule
    ) -> Int32

    private static let mavenTraversalEntry = featureSymbol(
        "kswiftk_lean_parser_maven_dependency_traversal", as: MavenTraversalEntry.self
    )

    typealias MavenTraversalDescriptor = (
        constraints: [MavenDependencyResolver.Dependency], dependencies: [MavenDependencyResolver.Dependency]
    )

    private final class MavenTraversalIO {
        struct EncodedEdge {
            let module: UInt64
            let version: UInt64
            let strict: Bool
        }

        let load: (MavenModuleID, MavenDependencyResolver.Requests) -> MavenTraversalDescriptor?
        private var moduleIDs: [MavenModuleID: UInt64] = [:]
        var modules: [MavenModuleID] = []
        var versions: [String] = []
        var edges: [EncodedEdge] = []
        var entries: [MavenDependencyResolver.VersionRequest] = []
        var order: [MavenModuleID] = []
        var requests: [MavenModuleID: MavenDependencyResolver.Requests] = [:]

        init(load: @escaping (MavenModuleID, MavenDependencyResolver.Requests) -> MavenTraversalDescriptor?) {
            self.load = load
        }

        func moduleID(_ module: MavenModuleID) -> UInt64 {
            if let id = moduleIDs[module] { return id }
            let id = UInt64(modules.count)
            modules.append(module)
            moduleIDs[module] = id
            return id
        }

        func encode(_ edges: [MavenDependencyResolver.Dependency]) -> [EncodedEdge] {
            edges.map { edge in
                let version = UInt64(versions.count)
                versions.append(edge.version)
                return EncodedEdge(module: moduleID(edge.module), version: version, strict: edge.strict)
            }
        }

        func takeRequests() -> MavenDependencyResolver.Requests {
            defer { entries = [] }
            return MavenDependencyResolver.Requests(entries: entries)
        }

        static func from(_ pointer: UnsafeMutableRawPointer) -> MavenTraversalIO {
            Unmanaged<MavenTraversalIO>.fromOpaque(pointer).takeUnretainedValue()
        }
    }

    static func mavenDependencyTraversal(
        roots: [MavenCoordinate], excluded: Set<MavenModuleID>,
        load: (MavenModuleID, MavenDependencyResolver.Requests) -> MavenTraversalDescriptor?
    ) -> (order: [MavenModuleID], requests: [MavenModuleID: MavenDependencyResolver.Requests])? {
        guard let entry = mavenTraversalEntry else { return nil }
        return withoutActuallyEscaping(load) { load in
            let state = MavenTraversalIO(load: load)
            let excludedIDs = excluded.map(state.moduleID)
            state.edges = state.encode(roots.map { .init(module: $0.module, version: $0.version, strict: false) })
            let status = excludedIDs.withUnsafeBufferPointer { buffer in
                entry(
                    Unmanaged.passUnretained(state).toOpaque(), roots.count, buffer.baseAddress, buffer.count,
                    { context, index, module, version in
                        let edge = MavenTraversalIO.from(context).edges[index]
                        module.pointee = edge.module
                        version.pointee = edge.version
                        return edge.strict ? 1 : 0
                    },
                    { context, moduleID, constraintCount in
                        let state = MavenTraversalIO.from(context)
                        let module = state.modules[Int(moduleID)]
                        guard let descriptor = state.load(module, state.takeRequests()) else { return UInt.max }
                        constraintCount.pointee = UInt(descriptor.constraints.count)
                        state.edges = state.encode(descriptor.constraints) + state.encode(descriptor.dependencies)
                        return UInt(state.edges.count)
                    },
                    { context, version, strict in
                        let state = MavenTraversalIO.from(context)
                        let entry = MavenDependencyResolver.VersionRequest(
                            version: state.versions[Int(version)], strict: strict != 0
                        )
                        state.entries.append(entry)
                    },
                    { context, moduleID in
                        let state = MavenTraversalIO.from(context)
                        let module = state.modules[Int(moduleID)]
                        state.order.append(module)
                        state.requests[module] = state.takeRequests()
                    }
                )
            }
            guard status == 1 else { return nil }
            return (state.order, state.requests)
        }
    }
}

package struct LeanMavenManagedVersionEntry: Equatable {
    package let group: String
    package let artifact: String
    package let version: String

    package init(group: String, artifact: String, version: String) {
        self.group = group
        self.artifact = artifact
        self.version = version
    }
}

package func mergeMavenManagedVersionsWithLean(
    inherited: [LeanMavenManagedVersionEntry],
    explicit: [LeanMavenManagedVersionEntry],
    boms: [[LeanMavenManagedVersionEntry]]
) -> [LeanMavenManagedVersionEntry]? {
    LeanParser.mavenManagedVersions(inherited: inherited, explicit: explicit, boms: boms)
}

extension LeanParser {
    static func mavenManagedVersions(
        inherited: [LeanMavenManagedVersionEntry],
        explicit: [LeanMavenManagedVersionEntry],
        boms: [[LeanMavenManagedVersionEntry]]
    ) -> [LeanMavenManagedVersionEntry]? {
        var input: [UInt64] = []
        func appendString(_ string: String) {
            let bytes = Array(string.utf8)
            input.append(UInt64(bytes.count))
            input.append(contentsOf: bytes.map(UInt64.init))
        }
        func appendEntry(_ entry: LeanMavenManagedVersionEntry) {
            appendString(entry.group)
            appendString(entry.artifact)
            appendString(entry.version)
        }
        func appendEntries(_ entries: [LeanMavenManagedVersionEntry]) {
            input.append(UInt64(entries.count))
            for entry in entries { appendEntry(entry) }
        }

        appendEntries(inherited)
        appendEntries(explicit)
        input.append(UInt64(boms.count))
        for bom in boms { appendEntries(bom) }

        guard let scanResult = runScan(
            MavenManagedVersionsInput(words: input),
            capacityBoost: input.count + 4
        ), scanResult.valid != 0, scanResult.output.count >= 1 else { return nil }
        let outputWords = scanResult.output
        let writtenCount = outputWords.count
        var offset = 0

        func readCount() -> Int? {
            guard offset < writtenCount, outputWords[offset] <= UInt64(Int.max) else { return nil }
            let count = Int(outputWords[offset])
            offset += 1
            return count
        }
        func readString() -> String? {
            guard let length = readCount(), length <= writtenCount - offset else { return nil }
            var bytes: [UInt8] = []
            bytes.reserveCapacity(length)
            for word in outputWords[offset ..< offset + length] {
                guard word <= 255 else { return nil }
                bytes.append(UInt8(word))
            }
            offset += length
            return String(decoding: bytes, as: UTF8.self)
        }
        func readEntry() -> LeanMavenManagedVersionEntry? {
            guard let group = readString(), let artifact = readString(), let version = readString() else { return nil }
            return LeanMavenManagedVersionEntry(group: group, artifact: artifact, version: version)
        }

        guard let count = readCount(), count <= writtenCount - offset else { return nil }
        var entries: [LeanMavenManagedVersionEntry] = []
        entries.reserveCapacity(count)
        for _ in 0 ..< count {
            guard let entry = readEntry() else { return nil }
            entries.append(entry)
        }
        guard offset == writtenCount else { return nil }
        return entries
    }
}

extension LeanParser {
    static func mavenPOMExpansion(_ text: String, properties: [String: String]) -> String? {
        let textBytes = Array(text.utf8)
        var input: [UInt64] = [UInt64(textBytes.count), UInt64(properties.count)]
        input.append(contentsOf: textBytes.map(UInt64.init))
        for (key, value) in properties {
            let keyBytes = Array(key.utf8)
            let valueBytes = Array(value.utf8)
            input.append(UInt64(keyBytes.count))
            input.append(UInt64(valueBytes.count))
            input.append(contentsOf: keyBytes.map(UInt64.init))
            input.append(contentsOf: valueBytes.map(UInt64.init))
        }

        // At most eight replacements are performed and every replacement value is
        // present in the input stream, so this generous input-proportional buffer
        // is sufficient; the C word-plan layer rejects undersized writes.
        guard let scanResult = runScan(
            MavenPOMExpansionInput(words: input),
            capacityBoost: input.count * 10 + 16
        ), scanResult.valid != 0, scanResult.output.count >= 1,
           scanResult.output[0] <= UInt64(Int.max),
           scanResult.output.count == Int(scanResult.output[0]) + 1
        else { return nil }
        let output = scanResult.output
        let byteCount = Int(output[0])
        var bytes: [UInt8] = []
        bytes.reserveCapacity(byteCount)
        if byteCount > 0 {
            for index in 1 ... byteCount {
                guard output[index] <= 255 else { return nil }
                bytes.append(UInt8(output[index]))
            }
        }
        return String(decoding: bytes, as: UTF8.self)
    }
}

extension LeanParser {
    enum MavenRepositoryCacheDecision: UInt64 {
        case returnCached = 0
        case returnMissing = 1
        case rejectOffline = 2
        case searchRepositories = 3
    }

    enum MavenRepositorySearchDecision: UInt64 {
        case tryRepository = 0
        case storeArtifact = 1
        case markMissing = 2
        case returnMissing = 3
    }

    private typealias MavenRepositoryCache = @convention(c) (UInt8, UInt8, UInt8) -> UInt64
    private typealias MavenRepositorySearch = @convention(c) (UInt8, UInt8, UnsafePointer<UInt8>?, Int) -> UInt64

    private static let mavenRepositoryCacheEntry = featureSymbol(
        "kswiftk_lean_maven_repository_cache", as: MavenRepositoryCache.self
    )
    private static let mavenRepositorySearchEntry = featureSymbol(
        "kswiftk_lean_maven_repository_search", as: MavenRepositorySearch.self
    )

    static func mavenRepositoryCache(
        hasArtifact: Bool, hasMarker: Bool, offline: Bool
    ) -> MavenRepositoryCacheDecision? {
        guard let decide = mavenRepositoryCacheEntry else { return nil }
        return MavenRepositoryCacheDecision(rawValue: decide(hasArtifact ? 1 : 0, hasMarker ? 1 : 0, offline ? 1 : 0))
    }

    static func mavenRepositorySearch(
        found: Bool, hasNext: Bool, suffix: [UInt8]
    ) -> MavenRepositorySearchDecision? {
        guard let decide = mavenRepositorySearchEntry else { return nil }
        return suffix.withUnsafeBufferPointer { bytes in
            MavenRepositorySearchDecision(rawValue: decide(
                found ? 1 : 0, hasNext ? 1 : 0, bytes.baseAddress, bytes.count
            ))
        }
    }
}

extension LeanParser {
    static func mavenRequestSelection(_ input: [UInt64]) -> Int? {
        guard !input.isEmpty else { return nil }
        guard let result = runScan(
            MavenRequestsInput(words: input),
            capacityBoost: 8
        ), result.valid != 0, result.position <= UInt64(Int.max) else { return nil }
        return Int(result.position)
    }
}

extension LeanParser {
    static func encodeMavenVersion(_ version: String) -> [UInt64] {
        let bytes = [UInt8](version.utf8)
        guard let result = runScan(
            MavenVersionScanInput(bytes: bytes),
            capacityBoost: bytes.count * 2 + 64
        ) else {
            preconditionFailure("Lean Maven version encoding is unavailable")
        }
        return result.words
    }

    static func compareMavenVersions(_ left: [UInt64], _ right: [UInt64]) -> ComparisonResult {
        var input: [UInt64] = [UInt64(left.count)]
        input.append(contentsOf: left)
        input.append(UInt64(right.count))
        input.append(contentsOf: right)
        guard let scanResult = runScan(
            MavenVersionInput(words: input),
            capacityBoost: 8
        ), scanResult.valid != 0 else {
            preconditionFailure("Lean Maven version comparison is unavailable")
        }
        let result = scanResult.comparison
        switch result {
        case 0: return .orderedAscending
        case 1: return .orderedSame
        case 2: return .orderedDescending
        default: preconditionFailure("Lean returned an invalid Maven version comparison")
        }
    }
}
