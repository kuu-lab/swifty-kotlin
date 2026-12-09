package enum InlineMetadataDependencyNode {
    case symbol(SymbolID)
    case type(TypeID)

    fileprivate init(word: UInt64) {
        let rawValue = Int32(bitPattern: UInt32(truncatingIfNeeded: word >> 1))
        self = word & 1 == 0 ? .symbol(SymbolID(rawValue: rawValue)) : .type(TypeID(rawValue: rawValue))
    }

    fileprivate var word: UInt64 {
        switch self {
        case let .symbol(symbol): UInt64(UInt32(bitPattern: symbol.rawValue)) << 1
        case let .type(type): (UInt64(UInt32(bitPattern: type.rawValue)) << 1) | 1
        }
    }
}

private final class InlineMetadataDependencyQuery {
    let dependencies: (InlineMetadataDependencyNode) -> [InlineMetadataDependencyNode]
    var row: [InlineMetadataDependencyNode] = []
    var required: Set<SymbolID> = []

    init(dependencies: @escaping (InlineMetadataDependencyNode) -> [InlineMetadataDependencyNode]) {
        self.dependencies = dependencies
    }
}

extension LeanParser {
    private typealias LoadRow = @convention(c) (UnsafeMutableRawPointer, UInt64) -> Int
    private typealias ReadEdge = @convention(c) (UnsafeMutableRawPointer, Int) -> UInt64
    private typealias EmitSymbol = @convention(c) (UnsafeMutableRawPointer, UInt32) -> Void
    private typealias InlineMetadataClosure = @convention(c) (
        UnsafePointer<UInt64>, Int, UnsafeMutableRawPointer, LoadRow, ReadEdge, EmitSymbol
    ) -> Int32

    private static let inlineMetadataClosureEntry = featureSymbol(
        "kswiftk_lean_inline_metadata_dependencies", as: InlineMetadataClosure.self
    )

    fileprivate static func inlineMetadataDependencies(
        roots: [SymbolID],
        dependencies: @escaping (InlineMetadataDependencyNode) -> [InlineMetadataDependencyNode]
    ) -> Set<SymbolID>? {
        guard !roots.isEmpty else { return [] }
        guard let entry = inlineMetadataClosureEntry else { return nil }
        let query = InlineMetadataDependencyQuery(dependencies: dependencies)
        let input = roots.map { InlineMetadataDependencyNode.symbol($0).word }
        let status = input.withUnsafeBufferPointer { buffer in
            entry(buffer.baseAddress!, buffer.count, Unmanaged.passUnretained(query).toOpaque(), { context, word in
                let query = Unmanaged<InlineMetadataDependencyQuery>.fromOpaque(context).takeUnretainedValue()
                query.row = query.dependencies(InlineMetadataDependencyNode(word: word))
                return query.row.count
            }, { context, index in
                let query = Unmanaged<InlineMetadataDependencyQuery>.fromOpaque(context).takeUnretainedValue()
                return query.row[index].word
            }, { context, symbol in
                let query = Unmanaged<InlineMetadataDependencyQuery>.fromOpaque(context).takeUnretainedValue()
                query.required.insert(SymbolID(rawValue: Int32(bitPattern: symbol)))
            })
        }
        return status == 1 ? query.required : nil
    }
}

package func collectInlineMetadataDependenciesWithLean(
    roots: [SymbolID],
    dependencies: @escaping (InlineMetadataDependencyNode) -> [InlineMetadataDependencyNode]
) -> Set<SymbolID> {
    requireLeanResult(LeanParser.inlineMetadataDependencies(roots: roots, dependencies: dependencies))
}
