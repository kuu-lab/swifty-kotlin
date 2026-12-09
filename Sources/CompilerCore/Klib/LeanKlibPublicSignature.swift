enum LeanKlibPublicSignature {
    private typealias Read = @convention(c) (
        UnsafeMutableRawPointer, UInt64, UInt64, UnsafeMutablePointer<UInt64>, UnsafeMutablePointer<UInt64>
    ) -> UInt8
    private typealias Assemble = @convention(c) (UnsafeMutableRawPointer, UInt64) -> UInt8
    private typealias Resolve = @convention(c) (UnsafeMutableRawPointer, Read, Assemble, UInt64) -> UInt64

    private static let entry = LeanParser.featureSymbol("kswiftk_lean_parser_klib_public_signature", as: Resolve.self)

    private enum Tag: UInt8 {
        case common = 0
        case accessor = 1
        case composite = 2
        case fileLocal = 3
        case scopedLocal = 4
        case local = 5
        case file = 6
        case decodingFailure = 7
    }

    private final class State {
        let module: KlibIrModule
        let fileIndex: Int
        private var pending: [UInt64: KlibIdSignature] = [:]
        private var assembled: [KlibPublicSignature] = []
        var error: (any Error)?

        init(module: KlibIrModule, fileIndex: Int) {
            self.module = module
            self.fileIndex = fileIndex
        }

        func read(
            frame: UInt64, index: Int, first: UnsafeMutablePointer<UInt64>, second: UnsafeMutablePointer<UInt64>
        ) throws -> Tag {
            let node = try module.signature(index, fileIndex: fileIndex)
            switch node {
            case .fileLocal: return .fileLocal
            case .scopedLocal: return .scopedLocal
            case .local: return .local
            case .file: return .file
            case .common:
                pending[frame] = node
                return .common
            case .accessor(let property, _, _, _, _):
                pending[frame] = node
                first.pointee = UInt64(bitPattern: Int64(property))
                return .accessor
            case .composite(let container, let inner):
                pending[frame] = node
                first.pointee = UInt64(bitPattern: Int64(container))
                second.pointee = UInt64(bitPattern: Int64(inner))
                return .composite
            }
        }

        func assemble(frame: UInt64) throws {
            switch pending.removeValue(forKey: frame) {
            case .common(let packageName, let declarationName, let memberId, let flags, _):
                assembled.append(try .common(
                    packageName: packageName.map { try module.string($0, fileIndex: fileIndex) },
                    declarationName: declarationName.map { try module.string($0, fileIndex: fileIndex) },
                    memberId: memberId, flags: flags
                ))
            case .accessor(_, let index, let hash, let flags, _):
                let property = assembled.removeLast()
                let name = try module.string(index, fileIndex: fileIndex)
                assembled.append(.accessor(property: property, name: name, hashId: hash, flags: flags))
            case .composite:
                let inner = assembled.removeLast()
                let container = assembled.removeLast()
                assembled.append(.composite(container: container, inner: inner))
            default:
                preconditionFailure("Lean KLIB resolver assembled a frame without a public signature")
            }
        }

        func result() -> KlibPublicSignature {
            precondition(pending.isEmpty && assembled.count == 1)
            return assembled[0]
        }
    }

    private static let read: Read = { opaque, frame, index, first, second in
        let state = Unmanaged<State>.fromOpaque(opaque).takeUnretainedValue()
        do {
            return try state.read(frame: frame, index: Int(truncatingIfNeeded: index), first: first, second: second).rawValue
        } catch {
            state.error = error
            return Tag.decodingFailure.rawValue
        }
    }

    private static let assemble: Assemble = { opaque, frame in
        let state = Unmanaged<State>.fromOpaque(opaque).takeUnretainedValue()
        do {
            try state.assemble(frame: frame)
            return 1
        } catch {
            state.error = error
            return 0
        }
    }

    static func resolve(_ index: Int, fileIndex: Int, in module: KlibIrModule) throws -> KlibPublicSignature? {
        guard let entry else { preconditionFailure("Lean KLIB public signature resolver is unavailable") }
        let state = State(module: module, fileIndex: fileIndex)
        let status = withExtendedLifetime(state) {
            entry(Unmanaged.passUnretained(state).toOpaque(), read, assemble, UInt64(bitPattern: Int64(index)))
        }
        switch status {
        case 0:
            return nil
        case 1:
            return state.result()
        case 2:
            throw KlibFormatError.corruptProto("recursive IR signature")
        case 3:
            guard let error = state.error else {
                preconditionFailure("Lean KLIB resolver reported a decoding failure without an error")
            }
            throw error
        default:
            preconditionFailure("Lean KLIB public signature resolver returned an invalid status")
        }
    }
}
