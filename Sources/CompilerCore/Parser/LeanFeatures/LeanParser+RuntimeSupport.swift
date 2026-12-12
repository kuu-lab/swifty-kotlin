import Foundation

extension LeanParser {
    struct RuntimeArrayComponentPlan {
        fileprivate(set) var reifiedParameter: SymbolID?
        fileprivate(set) var classifiers: [TypeID] = []
    }

    private typealias ComponentQuery = @convention(c) (UnsafeMutableRawPointer, UInt8, UInt32) -> UInt64
    private typealias EmitComponent = @convention(c) (UnsafeMutableRawPointer, UInt8, UInt32) -> Void
    private typealias PlanArrayComponent = @convention(c) (
        UnsafeMutableRawPointer, UInt32, UInt32, UInt8, ComponentQuery, EmitComponent
    ) -> Int32
    private typealias ProjectArrayComponent = @convention(c) (UInt64, UInt32) -> UInt64

    private static let arrayComponentPlanEntry = featureSymbol(
        "kswiftk_lean_parser_array_component_plan", as: PlanArrayComponent.self
    )
    private static let arrayComponentProjectionEntry = featureSymbol(
        "kswiftk_lean_parser_array_component_project", as: ProjectArrayComponent.self
    )

    private struct ArrayComponentIO {
        let sema: SemaModule
        let interner: StringInterner
        var plan = RuntimeArrayComponentPlan()

        func query(_ operation: UInt8, _ id: UInt32) -> UInt64 {
            let rawID = Int32(bitPattern: id)
            let type = TypeID(rawValue: rawID)
            let symbol = SymbolID(rawValue: rawID)
            switch operation {
            case 0:
                return UInt64(UInt32(bitPattern: sema.types.makeNonNullable(type).rawValue))
            case 1:
                guard case let .typeParam(parameter) = sema.types.kind(of: type) else { return 0 }
                return (1 << 32) | UInt64(UInt32(bitPattern: parameter.symbol.rawValue))
            case 2:
                return sema.symbols.symbol(symbol)?.flags.contains(.reifiedTypeParameter) == true ? 1 : 0
            case 3:
                guard let firstBound = sema.symbols.typeParameterUpperBound(for: symbol) else { return 0 }
                return (1 << 32) | UInt64(UInt32(bitPattern: firstBound.rawValue))
            case 4:
                return LeanParser.encodeArrayProjection(referenceArrayComponentProjection(type, sema: sema, interner: interner))
            default:
                preconditionFailure("Unknown Lean array component query")
            }
        }
    }

    private static func encodeArrayProjection(_ projection: TypeArg?) -> UInt64 {
        switch projection {
        case .none: return 0
        case let .invariant(type): return (1 << 32) | UInt64(UInt32(bitPattern: type.rawValue))
        case let .out(type): return (2 << 32) | UInt64(UInt32(bitPattern: type.rawValue))
        case .in: return 3 << 32
        case .star: return 4 << 32
        }
    }

    static func runtimeArrayProjectedElement(_ projection: TypeArg, anyType: TypeID) -> TypeID {
        guard let project = arrayComponentProjectionEntry else {
            preconditionFailure("Lean array component projection is unavailable")
        }
        let result = project(encodeArrayProjection(projection), UInt32(bitPattern: anyType.rawValue))
        precondition(result >> 32 == 1, "Lean array component projection failed")
        return TypeID(rawValue: Int32(truncatingIfNeeded: result))
    }

    static func runtimeArrayComponentPlan(
        for type: TypeID, useReifiedToken: Bool, sema: SemaModule, interner: StringInterner
    ) -> RuntimeArrayComponentPlan {
        guard let compute = arrayComponentPlanEntry else {
            preconditionFailure("Lean array component planning is unavailable")
        }
        var io = ArrayComponentIO(sema: sema, interner: interner)
        let success = withUnsafeMutablePointer(to: &io) { context in
            compute(
                UnsafeMutableRawPointer(context), UInt32(bitPattern: type.rawValue),
                UInt32(bitPattern: sema.types.anyType.rawValue), useReifiedToken ? 1 : 0,
                { context, operation, id in
                    context.assumingMemoryBound(to: ArrayComponentIO.self).pointee.query(operation, id)
                },
                { context, reified, id in
                    let state = context.assumingMemoryBound(to: ArrayComponentIO.self)
                    if reified != 0 {
                        state.pointee.plan.reifiedParameter = SymbolID(rawValue: Int32(bitPattern: id))
                    } else {
                        state.pointee.plan.classifiers.append(TypeID(rawValue: Int32(bitPattern: id)))
                    }
                }
            )
        }
        precondition(success == 1, "Lean array component planning failed")
        return io.plan
    }
}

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

extension LeanParser {
    private static let runtimePackageRootPlanEntry = featureSymbol(
        "kswiftk_lean_parser_runtime_package_root_plan",
        as: RuntimePackageRootPlan.self
    )

    private typealias RuntimePackageRootPlan = @convention(c) (
        UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int
    ) -> UInt64

    static func runtimePackageRootPlan(_ input: [UInt64], outputCapacity: Int) -> [UInt64]? {
        guard let entry = runtimePackageRootPlanEntry, !input.isEmpty, outputCapacity > 0 else { return nil }
        var output = [UInt64](repeating: UInt64.max, count: outputCapacity)
        let count = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                entry(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard count <= UInt64(output.count) else { return nil }
        return Array(output.prefix(Int(count)))
    }
}

struct RuntimeReflectionRecordPolicy: Sendable {
    enum RecordInputs: UInt64 {
        case none, nominal, function, constructor
    }

    enum SignatureLookup: UInt64 {
        case materialize, knownOnly
    }

    enum AritySource: UInt64 {
        case zero, signature, index
    }

    struct CallableProjection {
        let aritySource: AritySource
        let isSuspend: Bool
        let isInline: Bool
    }

    private let inputs: [RecordInputs]
    private let signatureLookups: [SignatureLookup]
    private let projections: [CallableProjection]

    fileprivate init(words: [UInt64], kindCount: Int) {
        let lookupCount = 2
        let projectionCount = 32
        precondition(words.count == kindCount + lookupCount + projectionCount)
        inputs = words.prefix(kindCount).map { RecordInputs(rawValue: $0)! }
        signatureLookups = words.dropFirst(kindCount).prefix(lookupCount).map { SignatureLookup(rawValue: $0)! }
        projections = words.suffix(projectionCount).map { word in
            CallableProjection(
                aritySource: AritySource(rawValue: word & 3)!,
                isSuspend: word & 4 != 0,
                isInline: word & 8 != 0
            )
        }
    }

    func recordInputs(for kind: SymbolKind) -> RecordInputs {
        inputs[Int(LeanParser.symbolKindTransportOrdinal(kind))]
    }

    func signatureLookup(hasIndex: Bool) -> SignatureLookup {
        signatureLookups[hasIndex ? 1 : 0]
    }

    func callableProjection(
        hasIndex: Bool,
        hasSignature: Bool,
        signatureSuspend: Bool,
        symbolSuspend: Bool,
        inlineSymbol: Bool
    ) -> CallableProjection {
        let row = (hasIndex ? 1 : 0)
            | (hasSignature ? 2 : 0)
            | (signatureSuspend ? 4 : 0)
            | (symbolSuspend ? 8 : 0)
            | (inlineSymbol ? 16 : 0)
        return projections[row]
    }
}

extension LeanParser {
    // The finite policy table avoids crossing the Lean bridge for every reflected symbol.
    static let runtimeReflectionRecordPolicy: RuntimeReflectionRecordPolicy = {
        let kindCount = Int(symbolKindTransportOrdinal(.label)) + 1
        guard let result = runScan(RuntimeReflectionRecordInput(kindCount: UInt64(kindCount))) else {
            preconditionFailure("Failed to load Lean runtime reflection record policy")
        }
        return RuntimeReflectionRecordPolicy(words: result.words, kindCount: kindCount)
    }()
}

extension LeanParser {
    static func runtimeVariantSelection(_ input: [UInt64]) -> (found: Bool, position: Int)? {
        guard input.count >= 1 else { return nil }
        guard let result = runScan(RuntimeVariantInput(words: Array(input.dropFirst()))) else { return nil }
        guard result.status <= 1, result.position <= UInt64(Int.max) else { return nil }
        return (result.status == 1, Int(result.position))
    }
}
