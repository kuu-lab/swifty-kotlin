import Foundation

extension LeanParser {
    static func klibBinaryEncoding(code: Int64, usesZigZag: Bool) -> KlibBinaryEncodingResult? {
        runWordBatch([KlibBinaryEncodingInput(
            code: UInt64(bitPattern: code),
            usesZigZag: usesZigZag ? 1 : 0
        )])?.first
    }
}

extension LeanParser {
    private typealias KlibCallableWriteText = @convention(c) (
        UnsafeMutableRawPointer?, UnsafePointer<UInt8>?, Int
    ) -> Void

    private typealias KlibCallableResolveType = @convention(c) (
        UnsafeMutableRawPointer?, UInt64, UnsafeMutableRawPointer?, KlibCallableWriteText
    ) -> Void

    private typealias KlibCallableSignatureFn = @convention(c) (
        UnsafePointer<UInt64>?, Int, UInt8, Int, UnsafeMutableRawPointer?,
        KlibCallableResolveType, KlibCallableWriteText
    ) -> Int32

    private struct KlibCallableSignatureState {
        let resolve: (UInt64) -> String?
        var signature: String?
    }

    private static let klibCallableSignatureEntry = featureSymbol(
        "kswiftk_lean_klib_callable_signature", as: KlibCallableSignatureFn.self
    )

    static func klibCallableSignature(
        _ base: KlibFunctionBase,
        isConstructor: Bool,
        ownerSelfType: String?,
        encodeType: (Int32) -> String?
    ) -> String? {
        guard let entry = klibCallableSignatureEntry else {
            preconditionFailure("Lean KLIB callable signature materialization is unavailable")
        }

        func typeWord(_ index: Int32?) -> UInt64 {
            index.map { UInt64(UInt32(bitPattern: $0)) } ?? UInt64.max
        }

        var input = [typeWord(base.extensionReceiver?.nameType.typeIndex), typeWord(base.nameType.typeIndex)]
        input.reserveCapacity(2 + base.contextParameters.count + 2 * base.regularParameters.count)
        for parameter in base.contextParameters {
            input.append(typeWord(parameter.nameType.typeIndex))
        }
        for parameter in base.regularParameters {
            input.append(typeWord(parameter.nameType.typeIndex))
            input.append(typeWord(parameter.varargElementType))
        }
        let flags: UInt8 = (isConstructor ? 1 : 0)
            | (base.dispatchReceiver != nil ? 2 : 0)
            | (base.base.flags.isSuspend ? 4 : 0)

        return withoutActuallyEscaping(encodeType) { encode in
            var state = KlibCallableSignatureState(resolve: { word in
                if word == UInt64.max - 1 { return ownerSelfType }
                return encode(Int32(bitPattern: UInt32(word)))
            })
            let status = input.withUnsafeBufferPointer { words in
                withUnsafeMutablePointer(to: &state) { pointer in
                    entry(words.baseAddress, words.count, flags, base.contextParameters.count, pointer, {
                        state, index, slot, setText in
                        let state = state!.assumingMemoryBound(to: KlibCallableSignatureState.self)
                        guard var signature = state.pointee.resolve(index) else { return }
                        signature.withUTF8 { setText(slot, $0.baseAddress, $0.count) }
                    }, { state, bytes, count in
                        let state = state!.assumingMemoryBound(to: KlibCallableSignatureState.self)
                        state.pointee.signature = String(
                            decoding: UnsafeBufferPointer(start: bytes, count: count), as: UTF8.self
                        )
                    })
                }
            }
            switch (status, state.signature) {
            case (0, nil): return nil
            case (1, .some(let signature)): return signature
            default: preconditionFailure("Lean returned an invalid KLIB callable signature result")
            }
        }
    }
}


extension LeanParser {
    private static let klibManifestVersionEntry = featureSymbol(
        "kswiftk_lean_parser_klib_manifest_version", as: WordPlan.self
    )

    static func klibManifestVersion(
        _ string: String,
        allowsSuffix: Bool
    ) -> (major: Int, minor: Int, patch: Int)? {
        guard let plan = klibManifestVersionEntry else {
            preconditionFailure("Lean Klib manifest version parsing is unavailable")
        }

        // Digits, separators and signs only count as standalone extended grapheme clusters.
        var input: [UInt64] = [allowsSuffix ? 1 : 0]
        for character in string {
            input.append(UInt64(character.asciiValue ?? 0))
        }
        var output = [UInt64](repeating: 0, count: 3)
        let written = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                plan(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        if written == 0 { return nil }
        guard written == 3,
              let major = Int(exactly: output[0]),
              let minor = Int(exactly: output[1]),
              let patch = Int(exactly: output[2])
        else {
            preconditionFailure("Lean Klib manifest version parsing returned an invalid result")
        }
        return (major, minor, patch)
    }

    enum KlibCompatibilityDecision {
        case supported
        case missingAbi
        case invalidAbi
        case unsupportedAbi
        case unsupportedSignatures
    }

    static func klibCompatibility(abiVersion: String?, irSignatureVersions: String?) -> KlibCompatibilityDecision {
        var input: [UInt64] = []
        appendManifestString(abiVersion, to: &input)
        appendManifestString(irSignatureVersions, to: &input)
        guard let result = runScan(KlibCompatibilityInput(words: input)) else {
            preconditionFailure("Lean Klib compatibility evaluation is unavailable")
        }
        switch (result.status, result.reason) {
        case (0, _): return .supported
        case (1, 1): return .missingAbi
        case (1, 2): return .invalidAbi
        case (1, 3): return .unsupportedAbi
        case (1, 4): return .unsupportedSignatures
        default:
            preconditionFailure("Lean Klib compatibility evaluation returned an invalid decision")
        }
    }

    private static func appendManifestString(_ string: String?, to input: inout [UInt64]) {
        guard let string else {
            input.append(0)
            input.append(0)
            return
        }
        let units = string.utf16.map(UInt64.init)
        input.append(1)
        input.append(UInt64(units.count))
        input.append(contentsOf: units)
    }
}

extension LeanParser {
    struct KlibDefaultNode {
        let arity: Int?
        let flagCount: Int
        let hasDefault: Bool
        let knownOwner: Int?
        let bases: [Int]
    }

    private static let klibDefaultInheritance = featureSymbol(
        "kswiftk_lean_batch_klib_default_inheritance", as: LeanBatchCall.EntryPoint.self
    )

    static func klibDefaultOwners(nodes: [KlibDefaultNode], roots: [Int]) -> [Int?] {
        var input: [UInt64] = [UInt64(nodes.count), UInt64(roots.count)]
        input.append(contentsOf: roots.map(UInt64.init))
        for node in nodes {
            input.append(node.arity.map(UInt64.init) ?? .max)
            input.append(UInt64(node.flagCount))
            input.append(node.hasDefault ? 1 : 0)
            input.append(node.knownOwner.map(UInt64.init) ?? .max)
            input.append(UInt64(node.bases.count))
            input.append(contentsOf: node.bases.map(UInt64.init))
        }
        let output = requireLeanResult(try? LeanBatchCall.invoke(
            klibDefaultInheritance, input: input, outputCapacity: roots.count
        ).get())
        precondition(output.count == roots.count)
        return output.map { word in
            guard word != .max else { return nil }
            precondition(word < UInt64(nodes.count))
            return Int(word)
        }
    }
}

extension LeanParser {
    private typealias ComputeKlibDependencyOrder = @convention(c) (
        UnsafePointer<UInt>, Int, UInt, UInt, UInt8, UnsafeMutablePointer<UInt>, Int
    ) -> Int

    private static let klibDependencyOrderEntry = featureSymbol(
        "kswiftk_lean_parser_klib_dependency_order", as: ComputeKlibDependencyOrder.self
    )

    static func klibDependencyOrder(
        _ modules: [DataFlowSemaPhase.KlibModule],
        stdlibPresent: Bool,
        reportMissing: (String, String) -> Void
    ) -> [DataFlowSemaPhase.KlibModule]? {
        guard !modules.isEmpty else { return [] }
        guard let compute = klibDependencyOrderEntry else { return nil }

        var nameIDs: [String: UInt] = [:]
        func nameID(_ name: String) -> UInt {
            if let id = nameIDs[name] { return id }
            let id = UInt(nameIDs.count)
            nameIDs[name] = id
            return id
        }

        let empty = nameID("")
        let stdlib = nameID("stdlib")
        var words: [UInt] = []
        var edges: [(module: Int, name: String)] = []
        for (index, module) in modules.enumerated() {
            words.append(nameID(module.uniqueName))
            words.append(UInt(module.manifest.depends.count))
            for dependency in module.manifest.depends {
                words.append(nameID(dependency))
                edges.append((index, dependency))
            }
        }

        var result = [UInt](repeating: 0, count: modules.count + edges.count)
        let written = words.withUnsafeBufferPointer { input in
            result.withUnsafeMutableBufferPointer { output in
                compute(input.baseAddress!, input.count, empty, stdlib, stdlibPresent ? 1 : 0,
                        output.baseAddress!, output.count)
            }
        }
        guard written > 0, written <= result.count else { return nil }

        var ordered: [DataFlowSemaPhase.KlibModule] = []
        let moduleCount = UInt(modules.count)
        for node in result.prefix(written) {
            if node < moduleCount {
                ordered.append(modules[Int(node)])
            } else {
                let index = node - moduleCount
                guard index < UInt(edges.count) else { return nil }
                let edge = edges[Int(index)]
                reportMissing(modules[edge.module].uniqueName, edge.name)
            }
        }
        return ordered
    }
}


extension LeanParser {
    enum KlibDynamicCodeLengthExpansion: Equatable {
        case success([Int])
        case repeatWithNoPreviousLength
        case repeatOverflow
        case zeroOverflow
        case invalidSymbol(Int)
    }

    static func klibDynamicCodeLengthExpansion(
        targetCount: Int,
        position: Int,
        previousLength: Int,
        symbol: Int,
        extraBits: Int
    ) -> KlibDynamicCodeLengthExpansion? {
        guard let result = runScan(KlibDynamicCodeLengthsInput(
            target: UInt64(bitPattern: Int64(targetCount)),
            position: UInt64(bitPattern: Int64(position)),
            previous: UInt64(bitPattern: Int64(previousLength)),
            symbol: UInt64(bitPattern: Int64(symbol)),
            extra: UInt64(bitPattern: Int64(extraBits))
        ), capacityBoost: 140) else { return nil }
        let output = result.output
        guard !output.isEmpty else { return nil }
        func integer(at index: Int) -> Int? {
            guard output[index] <= UInt64(Int.max) else { return nil }
            return Int(output[index])
        }
        switch output[0] {
        case 0:
            guard output.count >= 2, let count = integer(at: 1), count + 2 == output.count else { return nil }
            var appended: [Int] = []
            appended.reserveCapacity(count)
            for index in 2 ..< output.count {
                guard let value = integer(at: index) else { return nil }
                appended.append(value)
            }
            return .success(appended)
        case 1 where output.count == 1:
            return .repeatWithNoPreviousLength
        case 2 where output.count == 1:
            return .repeatOverflow
        case 3 where output.count == 1:
            return .zeroOverflow
        case 4 where output.count == 2:
            guard let symbol = integer(at: 1) else { return nil }
            return .invalidSymbol(symbol)
        default:
            return nil
        }
    }
}

extension LeanParser {
    enum KlibConstructorArgumentStorage: UInt8 {
        case current = 0
        case pre240 = 1
        case regular = 2
    }

    enum KlibConstructorCompatibility: UInt8 {
        case unknown = 0
        case subtype = 1
        case mismatch = 2
    }

    private struct KlibConstructorFacts {
        let arity: (Int) -> Int?
        let compatibility: (Int, Int) -> KlibConstructorCompatibility
    }

    private typealias KlibConstructorStorageEntry = @convention(c) (UInt8, UInt8) -> UInt8
    private typealias KlibConstructorArity = @convention(c) (UnsafeRawPointer, UInt64) -> UInt64
    private typealias KlibConstructorMatch = @convention(c) (UnsafeRawPointer, UInt64, UInt64) -> UInt8
    private typealias KlibConstructorSelectionEntry = @convention(c) (
        UInt64, UInt64, UnsafeRawPointer, KlibConstructorArity, KlibConstructorMatch
    ) -> UInt64

    private static let klibConstructorStorageEntry = featureSymbol(
        "kswiftk_lean_parser_klib_external_constructor_argument_storage", as: KlibConstructorStorageEntry.self
    )
    private static let klibConstructorSelectionEntry = featureSymbol(
        "kswiftk_lean_parser_klib_external_constructor_select", as: KlibConstructorSelectionEntry.self
    )

    static func klibConstructorArgumentStorage(
        hasCurrent: Bool, hasPre240: Bool
    ) -> KlibConstructorArgumentStorage {
        guard let entry = klibConstructorStorageEntry,
              let storage = KlibConstructorArgumentStorage(rawValue: entry(hasCurrent ? 1 : 0, hasPre240 ? 1 : 0))
        else { preconditionFailure("Lean KLIB constructor argument selection is unavailable") }
        return storage
    }

    static func klibExternalConstructorOverload(
        argumentCount: Int,
        candidateCount: Int,
        arity: (Int) -> Int?,
        compatibility: (Int, Int) -> KlibConstructorCompatibility
    ) -> Int? {
        guard let entry = klibConstructorSelectionEntry else {
            preconditionFailure("Lean KLIB constructor overload selection is unavailable")
        }
        return withoutActuallyEscaping(arity) { arity in
            withoutActuallyEscaping(compatibility) { compatibility in
                let facts = KlibConstructorFacts(arity: arity, compatibility: compatibility)
                let result = withUnsafePointer(to: facts) { pointer in
                    entry(UInt64(argumentCount), UInt64(candidateCount), pointer, { raw, candidate in
                        let facts = raw.assumingMemoryBound(to: KlibConstructorFacts.self).pointee
                        return facts.arity(Int(candidate)).map(UInt64.init) ?? .max
                    }, { raw, candidate, argument in
                        let facts = raw.assumingMemoryBound(to: KlibConstructorFacts.self).pointee
                        return facts.compatibility(Int(candidate), Int(argument)).rawValue
                    })
                }
                precondition(result <= UInt64(candidateCount), "Invalid Lean KLIB constructor selection")
                return result == 0 ? nil : Int(result - 1)
            }
        }
    }
}


extension LeanParser {
    static func klibFunctionTypeShape(_ classifierName: String) -> (arity: Int, isSuspend: Bool)? {
        let input = classifierName.utf16.map(UInt64.init)
        guard let result = runScan(KlibFunctionTypeShapeInput(units: input)) else {
            preconditionFailure("Lean Klib function type shape parsing is unavailable")
        }
        switch (result.status, result.isSuspend) {
        case (0, _):
            return nil
        case (1, 0):
            return (Int(result.arity), false)
        case (1, 1):
            return (Int(result.arity), true)
        default:
            preconditionFailure("Lean Klib function type shape parsing returned an invalid shape")
        }
    }
}

extension LeanParser {
    static func klibIrFlags(raw: UInt64) -> KlibIrFlagsResult? {
        runWordBatch([KlibIrFlagsInput(raw: raw)])?.first
    }
}


extension LeanParser {
    enum KlibIrIndexResult {
        case offsets([Int])
        case invalidSize(Int)
        case incompleteSizeHeader
        case truncatedPayload
    }

    static func klibIrIndexOffsets(sizes: [Int], chunkSize: Int, headerSize: Int?) -> KlibIrIndexResult? {
        var words = [UInt64(chunkSize), headerSize.map(UInt64.init) ?? .max]
        words.reserveCapacity(sizes.count + 2)
        for size in sizes { words.append(UInt64(bitPattern: Int64(size))) }
        guard let result = runScan(KlibIrIndexInput(words: words)),
              let status = result.output.first else { return nil }
        switch (status, result.output.count) {
        case (0, _): return .offsets(result.output.dropFirst().map(Int.init))
        case (1, 2): return .invalidSize(Int(Int64(bitPattern: result.output[1])))
        case (2, 1): return .incompleteSizeHeader
        case (3, 1): return .truncatedPayload
        default: return nil
        }
    }
}


extension LeanParser {
    static func klibLambdaCaptures(_ input: [UInt64], outputCapacity: Int) -> [Int]? {
        guard input.count >= 6, outputCapacity >= 0 else { return nil }
        guard let scanResult = runScan(
            KlibLambdaCapturesInput(words: input),
            capacityBoost: outputCapacity + 4
        ), scanResult.valid != 0, scanResult.captures.count <= outputCapacity else { return nil }
        var result: [Int] = []
        result.reserveCapacity(scanResult.captures.count)
        for word in scanResult.captures {
            guard let value = Int(exactly: word) else { return nil }
            result.append(value)
        }
        return result
    }
}


extension LeanParser {
    enum KlibOverlapCopyResult: Equatable, Error {
        case success([UInt8])
        case distanceExceedsOutput
        case outputLimitExceeded
    }

    /// Plans one DEFLATE backward-reference copy through the bundled Lean implementation.
    static func klibOverlapCopy(
        length: Int,
        distance: Int,
        outputLimit: Int,
        output: [UInt8]
    ) -> KlibOverlapCopyResult {
        guard let result = runScan(
            KlibOverlapCopyInput(
                words: output.map(UInt64.init),
                length: UInt64(length),
                distance: UInt64(distance),
                outputLimit: UInt64(outputLimit)
            ),
            capacityBoost: length + 4
        ) else {
            preconditionFailure("Lean Klib overlap copy planning is unavailable")
        }
        let outputWords = result.output
        guard !outputWords.isEmpty else {
            preconditionFailure("Lean Klib overlap copy planning did not return a valid result")
        }
        switch outputWords[0] {
        case 0:
            guard outputWords.count >= 2, Int(outputWords[1]) + 2 == outputWords.count else {
                preconditionFailure("Lean Klib overlap copy planning returned a malformed success")
            }
            return .success((2 ..< outputWords.count).map { UInt8(outputWords[$0]) })
        case 1 where outputWords.count == 1:
            return .distanceExceedsOutput
        case 2 where outputWords.count == 1:
            return .outputLimitExceeded
        default:
            preconditionFailure("Lean Klib overlap copy planning returned an invalid result")
        }
    }
}

enum KlibPropertyOwnerKind: UInt8 {
    case unknown = 0
    case package = 1
    case member = 2
}

extension LeanParser {
    static func klibPropertyLink(
        ownerKind: KlibPropertyOwnerKind,
        hasOwner: Bool,
        hasBackingField: Bool,
        hasGetter: Bool,
        hasSetter: Bool,
        isExtension: Bool
    ) -> KlibPropertyLinkResult {
        guard let plan = bindings?.scalars.klibPropertyLink.call(KlibPropertyLinkInput(
            ownerKind: ownerKind.rawValue,
            hasOwner: hasOwner ? 1 : 0,
            hasBackingField: hasBackingField ? 1 : 0,
            hasGetter: hasGetter ? 1 : 0,
            hasSetter: hasSetter ? 1 : 0,
            isExtension: isExtension ? 1 : 0
        )) else {
            preconditionFailure("Lean KLIB property link planning is unavailable")
        }
        return plan
    }
}


extension LeanParser {
    static func klibStoredBlock(_ input: [UInt64], outputCapacity: Int = 6) -> [UInt64]? {
        guard input.count == 8, outputCapacity >= 0 else { return nil }
        guard let result = runWordBatch([KlibStoredBlockInput(
            bitCount: input[0],
            index: input[1],
            inputCount: input[2],
            outputRemaining: input[3],
            lenLo: input[4],
            lenHi: input[5],
            nlenLo: input[6],
            nlenHi: input[7]
        )])?.first else { return nil }
        if result.status == 0 {
            let values = [result.status, result.alignedPosition, result.length, result.copyStart, result.copyEnd, result.nextPosition]
            guard values.count <= outputCapacity else { return nil }
            return values
        }
        guard result.status <= 3, 1 <= outputCapacity else { return nil }
        return [result.status]
    }
}


extension LeanParser {
    enum KlibWobblyTF8DecodeResult {
        case success([UInt16])
        case invalidLeadingByte
        case truncated
        case invalidContinuationByte
        case invalidCodePoint
    }

    static func klibWobblyTF8Decode(_ bytes: ArraySlice<UInt8>) -> KlibWobblyTF8DecodeResult {
        let input = bytes.map(UInt64.init)
        guard let result = runScan(
            KlibWobblyTF8Input(bytes: input),
            capacityBoost: input.count + 2
        ) else {
            preconditionFailure("Lean Klib WobblyTF8 decoding is unavailable")
        }
        switch result.status {
        case 0:
            return .success(result.units.map { UInt16($0) })
        case 1:
            return .invalidLeadingByte
        case 2:
            return .truncated
        case 3:
            return .invalidContinuationByte
        case 4:
            return .invalidCodePoint
        default:
            preconditionFailure("Lean Klib WobblyTF8 decoding returned an invalid result")
        }
    }
}


extension LeanParser {
    static func kotlinMetadataD1Decode(units: [UInt16]) -> [UInt8]? {
        var input: [UInt8] = []
        func appendUInt64LE(_ value: UInt64) {
            for shift in stride(from: 0, through: 56, by: 8) {
                input.append(UInt8(truncatingIfNeeded: value >> UInt64(shift)))
            }
        }
        appendUInt64LE(UInt64(units.count))
        for unit in units { appendUInt64LE(UInt64(unit)) }

        guard let result = runScan(KotlinMetadataD1DecodeInput(bytes: input), capacityBoost: 16),
              let byteCountWord = result.words.first, byteCountWord <= UInt64(Int.max)
        else { return nil }
        let byteCount = Int(byteCountWord)
        guard result.words.count == 1 + (byteCount + 7) / 8 else { return nil }
        var output: [UInt8] = []
        output.reserveCapacity(byteCount)
        for index in 0..<byteCount {
            output.append(UInt8(truncatingIfNeeded: result.words[1 + index / 8] >> UInt64((index % 8) * 8)))
        }
        return output
    }
}
