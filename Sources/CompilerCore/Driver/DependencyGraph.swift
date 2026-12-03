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
        if let leanResult = leanRecompilationSet(changedFiles: changedFiles, allFiles: allFiles) {
            return leanResult
        }
        return legacyRecompilationSet(changedFiles: changedFiles, allFiles: allFiles)
    }

    func legacyRecompilationSet(changedFiles: Set<String>, allFiles: [String]) -> [String] {
        if changedFiles.isEmpty {
            return []
        }

        var symbolDependents: [String: Set<String>] = [:]
        var packageDependents: [String: Set<String>] = [:]
        for filePath in allFiles {
            for symbol in dependedSymbols[filePath] ?? [] {
                symbolDependents[symbol, default: []].insert(filePath)
            }
            for package in wildcardImportedPackages[filePath] ?? [] {
                packageDependents[package, default: []].insert(filePath)
            }
        }

        var affected = changedFiles
        var seenSymbols = Set<String>()
        var seenPackages = Set<String>()
        var pendingSymbols: [String] = []
        var pendingPackages: [String] = []
        var pendingFiles: [String] = []

        for changed in changedFiles {
            for symbol in providedSymbols[changed] ?? [] where seenSymbols.insert(symbol).inserted {
                pendingSymbols.append(symbol)
            }
            if let package = providedPackages[changed], seenPackages.insert(package).inserted {
                pendingPackages.append(package)
            }
        }

        for filePath in packageDependents[""] ?? [] where !affected.contains(filePath) {
            pendingFiles.append(filePath)
        }

        while !pendingFiles.isEmpty || !pendingSymbols.isEmpty || !pendingPackages.isEmpty {
            if let filePath = pendingFiles.popLast() {
                guard affected.insert(filePath).inserted else { continue }
                for symbol in providedSymbols[filePath] ?? [] where seenSymbols.insert(symbol).inserted {
                    pendingSymbols.append(symbol)
                }
                if let package = providedPackages[filePath], seenPackages.insert(package).inserted {
                    pendingPackages.append(package)
                }
            } else if let symbol = pendingSymbols.popLast() {
                for filePath in symbolDependents[symbol] ?? [] where !affected.contains(filePath) {
                    pendingFiles.append(filePath)
                }
            } else if let package = pendingPackages.popLast() {
                for filePath in packageDependents[package] ?? [] where !affected.contains(filePath) {
                    pendingFiles.append(filePath)
                }
            }
        }

        return allFiles.filter { affected.contains($0) }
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

        for filePath in unionFiles {
            for symbol in (providedSymbols[filePath] ?? []).sorted() { _ = internSymbol(symbol) }
            for symbol in (dependedSymbols[filePath] ?? []).sorted() { _ = internSymbol(symbol) }
            if let package = providedPackages[filePath] { _ = internPackage(package) }
            for package in (wildcardImportedPackages[filePath] ?? []).sorted() { _ = internPackage(package) }
        }

        let fileCount = unionFiles.count
        let symbolCount = symbolIDs.count
        let packageCount = packageIDs.count
        let changed = changedFiles.sorted().compactMap { fileIndices[$0] }
        guard changed.count == changedFiles.count else { return nil }

        var input: [UInt64] = [
            UInt64(fileCount), UInt64(symbolCount), UInt64(packageCount),
            UInt64(changed.count), UInt64(allFiles.count),
        ]
        input.append(contentsOf: changed.map { UInt64($0) })
        input.append(contentsOf: allFiles.compactMap { fileIndices[$0] }.map { UInt64($0) })
        guard input.count == 5 + changed.count + allFiles.count else { return nil }

        func appendIDs(_ ids: [Int]) {
            input.append(UInt64(ids.count))
            input.append(contentsOf: ids.map { UInt64($0) })
        }
        for filePath in unionFiles {
            appendIDs((providedSymbols[filePath] ?? []).sorted().map(internSymbol))
            appendIDs((dependedSymbols[filePath] ?? []).sorted().map(internSymbol))
            if let package = providedPackages[filePath] {
                input.append(1)
                input.append(UInt64(internPackage(package)))
            } else {
                input.append(0)
            }
            appendIDs((wildcardImportedPackages[filePath] ?? []).sorted().map(internPackage))
        }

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
