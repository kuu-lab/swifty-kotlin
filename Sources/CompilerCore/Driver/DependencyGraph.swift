import Foundation

public final class DependencyGraph: Codable {

    private var providedSymbols: [String: Set<String>] = [:]

    private var dependedSymbols: [String: Set<String>] = [:]

    private var providedPackages: [String: String] = [:]

    private var wildcardImportedPackages: [String: Set<String>] = [:]

    public var declarationGraph: DeclarationDependencyGraph?

    public init() {}

    private enum CodingKeys: String, CodingKey {
        case providedSymbols
        case dependedSymbols
        case providedPackages
        case wildcardImportedPackages
        case declarationGraph
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        providedSymbols = try container.decodeIfPresent([String: Set<String>].self, forKey: .providedSymbols) ?? [:]
        dependedSymbols = try container.decodeIfPresent([String: Set<String>].self, forKey: .dependedSymbols) ?? [:]
        providedPackages = try container.decodeIfPresent([String: String].self, forKey: .providedPackages) ?? [:]
        wildcardImportedPackages = try container.decodeIfPresent([String: Set<String>].self, forKey: .wildcardImportedPackages) ?? [:]
        declarationGraph = try container.decodeIfPresent(DeclarationDependencyGraph.self, forKey: .declarationGraph)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(providedSymbols, forKey: .providedSymbols)
        try container.encode(dependedSymbols, forKey: .dependedSymbols)
        try container.encode(providedPackages, forKey: .providedPackages)
        try container.encode(wildcardImportedPackages, forKey: .wildcardImportedPackages)
        try container.encodeIfPresent(declarationGraph, forKey: .declarationGraph)
    }

    public func recordProvided(filePath: String, symbols: Set<String>) {
        providedSymbols[filePath] = symbols
    }

    public func recordProvided(filePath: String, symbols: Set<String>, package: String) {
        recordProvided(filePath: filePath, symbols: symbols)
        providedPackages[filePath] = package
    }

    public func recordDepended(filePath: String, symbols: Set<String>) {
        dependedSymbols[filePath] = symbols
    }

    public func recordWildcardImport(filePath: String, package: String) {
        wildcardImportedPackages[filePath, default: []].insert(package)
    }

    public func recompilationSet(changedFiles: Set<String>, allFiles: [String]) -> [String] {
        if changedFiles.isEmpty {
            return []
        }
        return requireLeanResult(leanRecompilationSet(changedFiles: changedFiles, allFiles: allFiles))
    }

    private func leanRecompilationSet(changedFiles: Set<String>, allFiles: [String]) -> [String]? {
        var unionFiles = allFiles
        var fileIndices: [String: Int] = [:]
        for (index, filePath) in allFiles.enumerated() where fileIndices[filePath] == nil {
            fileIndices[filePath] = index
        }
        for filePath in changedFiles.sorted() where fileIndices[filePath] == nil {
            fileIndices[filePath] = unionFiles.count
            unionFiles.append(filePath)
        }

        var symbolIDs: [String: Int] = [:]
        var packageIDs: [String: Int] = ["": 0]
        func internSymbol(_ symbol: String) -> Int {
            if let id = symbolIDs[symbol] { return id }
            let id = symbolIDs.count
            symbolIDs[symbol] = id
            return id
        }
        func internPackage(_ package: String) -> Int {
            if let id = packageIDs[package] { return id }
            let id = packageIDs.count
            packageIDs[package] = id
            return id
        }

        let changed = changedFiles.sorted().compactMap { fileIndices[$0] }
        guard changed.count == changedFiles.count else { return nil }

        var input: [UInt64] = [
            UInt64(unionFiles.count), 0, 0,
            UInt64(changed.count), UInt64(allFiles.count),
        ]
        input.append(contentsOf: changed.map { UInt64($0) })
        input.append(contentsOf: allFiles.compactMap { fileIndices[$0] }.map { UInt64($0) })
        guard input.count == 5 + changed.count + allFiles.count else { return nil }

        // Reserve the symbol/package counts in the header until all rows have
        // been encoded. Intern in the same sorted order, but only once.
        func appendIDs(_ names: Set<String>, intern: (String) -> Int) {
            input.append(UInt64(names.count))
            for name in names.sorted() {
                input.append(UInt64(intern(name)))
            }
        }
        for filePath in unionFiles {
            appendIDs(providedSymbols[filePath] ?? [], intern: internSymbol)
            appendIDs(dependedSymbols[filePath] ?? [], intern: internSymbol)
            if let package = providedPackages[filePath] {
                input.append(1)
                input.append(UInt64(internPackage(package)))
            } else {
                input.append(0)
            }
            appendIDs(wildcardImportedPackages[filePath] ?? [], intern: internPackage)
        }

        input[1] = UInt64(symbolIDs.count)
        input[2] = UInt64(packageIDs.count)

        guard let positions = LeanParser.dependencyRecompilation(input, outputCapacity: allFiles.count) else {
            return nil
        }
        var result: [String] = []
        result.reserveCapacity(positions.count)
        for position in positions {
            guard allFiles.indices.contains(position) else { return nil }
            result.append(allFiles[position])
        }
        return result
    }

    public var trackedFiles: [String] {
        let allKeys = Set(providedSymbols.keys)
            .union(dependedSymbols.keys)
            .union(wildcardImportedPackages.keys)
        return allKeys.sorted()
    }

    public func provided(by filePath: String) -> Set<String> {
        providedSymbols[filePath] ?? []
    }

    public func depended(by filePath: String) -> Set<String> {
        dependedSymbols[filePath] ?? []
    }

    public func wildcardImportedPackages(by filePath: String) -> Set<String> {
        wildcardImportedPackages[filePath] ?? []
    }

    public func serialize() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(self)
    }

    public static func deserialize(from data: Data) throws -> DependencyGraph {
        let decoder = JSONDecoder()
        return try decoder.decode(DependencyGraph.self, from: data)
    }
}
