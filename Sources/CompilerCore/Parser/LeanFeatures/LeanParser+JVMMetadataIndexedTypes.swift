extension LeanParser {
    private typealias LoadMetadataType = @convention(c) (UnsafeMutableRawPointer, UInt64) -> UInt64
    private typealias ReadMetadataTypeChild = @convention(c) (UnsafeMutableRawPointer, Int) -> UInt64
    private typealias FinishMetadataType = @convention(c) (UnsafeMutableRawPointer, UInt64, UInt8) -> UInt8
    private typealias ExpandMetadataType = @convention(c) (
        UInt64, Int, Int, UnsafeMutableRawPointer, LoadMetadataType, ReadMetadataTypeChild, FinishMetadataType
    ) -> Int32

    private static let expandMetadataTypeEntry = featureSymbol(
        "kswiftk_lean_parser_expand_jvm_metadata_type", as: ExpandMetadataType.self
    )

    private final class MetadataTypeCallbacks {
        let load: (UInt64) -> (nullable: Bool, children: [UInt64])?
        let finish: (UInt64, Bool) -> Bool
        var children: [UInt64] = []

        init(load: @escaping (UInt64) -> (nullable: Bool, children: [UInt64])?, finish: @escaping (UInt64, Bool) -> Bool) {
            self.load = load
            self.finish = finish
        }
    }

    static func expandJVMMetadataType(
        root: UInt64, tableSize: Int, firstNullable: Int,
        load: @escaping (UInt64) -> (nullable: Bool, children: [UInt64])?,
        finish: @escaping (UInt64, Bool) -> Bool
    ) -> Bool {
        guard let expand = expandMetadataTypeEntry else { return false }
        let callbacks = MetadataTypeCallbacks(load: load, finish: finish)
        return withExtendedLifetime(callbacks) {
            expand(root, tableSize, firstNullable, Unmanaged.passUnretained(callbacks).toOpaque(), { state, reference in
                let callbacks = Unmanaged<MetadataTypeCallbacks>.fromOpaque(state).takeUnretainedValue()
                guard let shape = callbacks.load(reference) else { return UInt64.max }
                callbacks.children = shape.children
                return (UInt64(shape.children.count) << 1) | (shape.nullable ? 1 : 0)
            }, { state, index in
                Unmanaged<MetadataTypeCallbacks>.fromOpaque(state).takeUnretainedValue().children[index]
            }, { state, reference, nullable in
                let callbacks = Unmanaged<MetadataTypeCallbacks>.fromOpaque(state).takeUnretainedValue()
                return callbacks.finish(reference, nullable != 0) ? 1 : 0
            }) == 1
        }
    }
}
