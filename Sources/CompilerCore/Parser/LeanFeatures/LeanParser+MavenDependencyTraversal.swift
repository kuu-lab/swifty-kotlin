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
