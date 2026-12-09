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
