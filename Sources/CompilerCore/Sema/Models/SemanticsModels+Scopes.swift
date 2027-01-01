import Foundation

public protocol Scope: AnyObject {
    func lookup(_ name: InternedString) -> [SymbolID]
    /// Stops at the innermost scope containing matching bindings, so declarations
    /// in a different namespace do not shadow the requested candidates.
    func lookup(_ name: InternedString, matching predicate: (SymbolID) -> Bool) -> [SymbolID]
    func lookupMergingChain(_ name: InternedString) -> [SymbolID]
    /// Classifier-namespace lookup with Kotlin's import tier order. The
    /// physical chain places a file's package scope above its explicit-import
    /// scope. For the classifier namespace Kotlin instead ranks an explicit
    /// single-type or alias import above same-package declarations, while
    /// wildcard and default imports still rank below them, so this promotes
    /// the explicit-import tier ahead of the file/package tiers. Scopes
    /// nested inside the file scope (locals, member and type-parameter
    /// scopes) keep innermost priority. Returns the matching bindings of the
    /// winning tier only, like `lookup(_:matching:)`.
    func lookupClassifier(_ name: InternedString, matching predicate: (SymbolID) -> Bool) -> [SymbolID]
    func insert(_ sym: SymbolID)
}

open class BaseScope: Scope {
    public let parent: Scope?
    fileprivate let symbols: SymbolTable
    private var locals: [InternedString: [SymbolID]] = [:]
    // Raw local name lookups can be memoized only while this binding list
    // remains unchanged. The parent chain is stamped separately by the caller.
    private(set) var localLookupVersion: UInt64 = 0
    private var localValueOrClassifierDeclarations: [InternedString: Set<ExprID>] = [:]
    private var localTypeParameterSymbols: Set<SymbolID> = []

    public init(parent: Scope?, symbols: SymbolTable) {
        self.parent = parent
        self.symbols = symbols
    }

    /// Additional same-tier bindings supplied lazily by subclasses. Imported
    /// package members register on demand, so a package scope resolves its
    /// members from the symbol table instead of a pre-collected mapping.
    /// Inserted bindings keep priority so source declarations still precede
    /// imported ones in the merged candidate order.
    open func deferredCandidates(for name: InternedString) -> [SymbolID] {
        []
    }

    func declaresLocalValueOrClassifier(named name: InternedString) -> Bool {
        localValueOrClassifierDeclarations[name]?.isEmpty == false
    }

    func candidates(for name: InternedString) -> [SymbolID] {
        let bound = locals[name] ?? []
        let deferred = deferredCandidates(for: name)
        guard !deferred.isEmpty else { return bound }
        guard !bound.isEmpty else { return deferred }
        var merged = bound
        var seen = Set(bound)
        for symbol in deferred where seen.insert(symbol).inserted {
            merged.append(symbol)
        }
        return merged
    }

    /// The local-only lookup prefix of a known scope class. Deferred package
    /// and member scopes already validate their own dependency versions;
    /// an outer memo must not bypass those checks. Unknown subclasses may
    /// override lookup or supply additional candidates, so decline caching.
    func cacheableLocalCandidates(for name: InternedString) -> [SymbolID]? {
        guard type(of: self) == BaseScope.self || type(of: self) == ImportScope.self
            || self is FileScope || self is PackageScope || self is ExplicitImportScope
            || self is FunctionScope || self is BlockScope
        else { return nil }
        return locals[name] ?? []
    }

    open func lookup(_ name: InternedString) -> [SymbolID] {
        symbols.attribution?.increment(.scopeLookupVisits)
        return withAttributionTiming(.scopeLookup, attribution: symbols.attribution) {
            let local = candidates(for: name)
            if !local.isEmpty {
                return local
            }
            return parent?.lookup(name) ?? []
        }
    }

    open func lookup(_ name: InternedString, matching predicate: (SymbolID) -> Bool) -> [SymbolID] {
        symbols.attribution?.increment(.scopeLookupVisits)
        return withAttributionTiming(.scopeLookup, attribution: symbols.attribution) {
            let local = candidates(for: name).filter(predicate)
            if !local.isEmpty {
                return local
            }
            return parent?.lookup(name, matching: predicate) ?? []
        }
    }

    open func lookupMergingChain(_ name: InternedString) -> [SymbolID] {
        symbols.attribution?.increment(.scopeLookupVisits)
        return withAttributionTiming(.scopeLookup, attribution: symbols.attribution) {
            var result: [SymbolID] = []
            var seen: Set<SymbolID> = []
            var current: Scope? = self
            while let scope = current as? BaseScope {
                for sym in scope.candidates(for: name) where seen.insert(sym).inserted {
                    result.append(sym)
                }
                current = scope.parent
            }
            return result
        }
    }

    open func lookupClassifier(_ name: InternedString, matching predicate: (SymbolID) -> Bool) -> [SymbolID] {
        symbols.attribution?.increment(.scopeLookupVisits)
        return withAttributionTiming(.scopeLookup, attribution: symbols.attribution) {
            var nextScope: BaseScope? = self
            var currentDefaultScope: DefaultImportScope?
            var matches: [SymbolID] = []
            var fileLevelMatches: [SymbolID] = []
            var builtinMatches: [SymbolID] = []
            var defaultImportMatches: [SymbolID] = []
            var starImportMatches: [SymbolID] = []
            let winner = requireLeanResult(LeanParser.classifierLookup { query in
                switch query {
                case .next:
                    guard let scope = nextScope else { return 0 }
                    matches = scope.candidates(for: name).filter(predicate)
                    nextScope = scope.parent as? BaseScope
                    let kind: LeanParser.ClassifierScopeKind
                    switch scope {
                    case is FileScope: kind = .file
                    case is ExplicitImportScope: kind = .explicitImport
                    case let defaults as DefaultImportScope:
                        currentDefaultScope = defaults
                        kind = .defaultImport
                    case is WildcardImportScope: kind = .starImport
                    default: kind = .ordinary
                    }
                    return kind.encode(hasMatches: !matches.isEmpty)
                case .saveFile:
                    fileLevelMatches = matches
                    return 0
                case .saveStar:
                    starImportMatches = matches
                    return 0
                case .splitDefaults:
                    let defaults = currentDefaultScope!
                    for match in matches {
                        if defaults.isKotlinBuiltinClassifier(match) {
                            builtinMatches.append(match)
                        } else {
                            defaultImportMatches.append(match)
                        }
                    }
                    return builtinMatches.isEmpty ? 0 : 1
                }
            })
            switch winner {
            case .none: return []
            case .current: return matches
            case .file: return fileLevelMatches
            case .builtin: return builtinMatches
            case .starImport: return starImportMatches
            case .defaultImport: return defaultImportMatches
            }
        }
    }

    /// Include shadowed outer parameters: they remain rigid in nested bodies.
    func lexicalTypeParameterSymbols() -> Set<SymbolID> {
        var result: Set<SymbolID> = []
        var current: Scope? = self
        while let scope = current as? BaseScope {
            result.formUnion(scope.localTypeParameterSymbols)
            current = scope.parent
        }
        return result
    }

    open func insert(_ sym: SymbolID) {
        guard let symbol = symbols.symbol(sym) else {
            return
        }
        var bucket = locals[symbol.name, default: []]
        if !bucket.contains(sym) {
            bucket.append(sym)
            locals[symbol.name] = bucket
            localLookupVersion &+= 1
        }
        if symbol.kind == .typeParameter {
            localTypeParameterSymbols.insert(sym)
        }
    }

    func registerLocalValueOrClassifierDeclaration(
        named name: InternedString,
        expression: ExprID
    ) -> Bool {
        let isRedeclaration = localValueOrClassifierDeclarations[name] != nil
        return localValueOrClassifierDeclarations[name, default: []].insert(expression).inserted && isRedeclaration
    }

    open func insertWithAlias(_ sym: SymbolID, asName: InternedString) {
        var bucket = locals[asName, default: []]
        if !bucket.contains(sym) {
            bucket.append(sym)
            locals[asName] = bucket
            localLookupVersion &+= 1
        }
        if symbols.symbol(sym)?.kind == .typeParameter {
            localTypeParameterSymbols.insert(sym)
        }
    }
}

final class FileScope: BaseScope {}
final class PackageScope: BaseScope {}
class ImportScope: BaseScope {}

class PackageMembersScope: BaseScope {
    private var memberSources: [(path: [InternedString], include: (SymbolID) -> Bool)] = []
    private let sourceCandidates: (InternedString) -> [SymbolID]

    /// One memoized `deferredCandidates` answer: the binding-list version of
    /// every source FQ name read while producing it, plus the filtered and
    /// deduplicated result. A pending-index claim, `define`, or record
    /// mutation under a listed name bumps its version, so a match proves the
    /// memo still reflects the symbol table (KUU-4021).
    private struct DeferredResult {
        let versions: [(fqName: [InternedString], version: Int)]
        let validatedVersion: UInt64
        let candidates: [SymbolID]
    }

    /// `name` → memoized deferred candidates. Guards with
    /// `deferredCacheLock`: the shared default-import scope is reached from
    /// per-file scope chains, which `sema-parallel` workers may traverse
    /// concurrently.
    private var deferredResults: [InternedString: DeferredResult] = [:]
    private let deferredCacheLock = NSLock()

    init(
        parent: Scope?,
        symbols: SymbolTable,
        packages: [(path: [InternedString], include: (SymbolID) -> Bool)] = [],
        sourceCandidates: @escaping (InternedString) -> [SymbolID] = { _ in [] }
    ) {
        self.sourceCandidates = sourceCandidates
        super.init(parent: parent, symbols: symbols)
        memberSources = packages
    }

    func addPackage(_ path: [InternedString], include: @escaping (SymbolID) -> Bool) {
        deferredCacheLock.lock()
        memberSources.append((path: path, include: include))
        deferredResults.removeAll(keepingCapacity: true)
        deferredCacheLock.unlock()
    }

    override func deferredCandidates(for name: InternedString) -> [SymbolID] {
        symbols.attribution?.increment(.packageScopeQueries)
        return withAttributionTiming(.deferredScopeCandidates, attribution: symbols.attribution) {
            deferredCacheLock.lock()
            let cached = deferredResults[name]
            let sourceCount = memberSources.count
            deferredCacheLock.unlock()
            if let cached,
               cached.versions.count == sourceCount,
               let validated = symbols.validatedFQNameListVersion(
                   cached.versions, unchangedSince: cached.validatedVersion
               )
            {
                if validated != cached.validatedVersion {
                    deferredCacheLock.lock()
                    // Do not overwrite a newer memo or an appended source list.
                    if memberSources.count == sourceCount,
                       deferredResults[name]?.validatedVersion == cached.validatedVersion
                    {
                        deferredResults[name] = DeferredResult(
                            versions: cached.versions, validatedVersion: validated,
                            candidates: cached.candidates
                        )
                    }
                    deferredCacheLock.unlock()
                }
                return cached.candidates
            }

            deferredCacheLock.lock()
            let sources = memberSources
            deferredCacheLock.unlock()
            var versions: [(fqName: [InternedString], version: Int)] = []
            versions.reserveCapacity(sources.count)
            var firstReadVersion: UInt64?
            // Keep the source declaration order ahead of symbol-table
            // candidates, as when source members were inserted into the scope.
            var result = sourceCandidates(name)
            var seen = Set(result)
            for source in sources {
                let fqName = source.path + [name]
                let read = symbols.lookupAllWithVersion(fqName: fqName)
                // After sourceCandidates and the first name's lazy drain, no
                // earlier vector entry exists. A later epoch change must
                // revalidate the whole vector (not just the last read).
                if firstReadVersion == nil { firstReadVersion = read.mutationVersion }
                versions.append((fqName: fqName, version: read.version))
                for symbol in read.symbols
                where symbols.symbol(symbol)?.kind != .package
                    && source.include(symbol) && seen.insert(symbol).inserted {
                    result.append(symbol)
                }
            }
            // If no binding changed since the first atomic read, all entries
            // are current without another hash pass. Lazy loads or filters
            // that mutate a binding force the precise whole-vector check.
            if let validated = symbols.validatedFQNameListVersion(
                versions, unchangedSince: firstReadVersion
            ) {
                deferredCacheLock.lock()
                // A source appended mid-computation is picked up by the next query —
                // count mismatches are never stored.
                if memberSources.count == sources.count {
                    deferredResults[name] = DeferredResult(
                        versions: versions, validatedVersion: validated, candidates: result
                    )
                }
                deferredCacheLock.unlock()
            }
            return result
        }
    }
}

final class DefaultImportScope: PackageMembersScope {
    var isKotlinBuiltinClassifier: (SymbolID) -> Bool = { _ in false }
}

final class WildcardImportScope: PackageMembersScope {}

final class ExplicitImportScope: ImportScope {}

final class ClassMemberScope: BaseScope {
    private let ownerSymbol: SymbolID
    private let thisType: TypeID?
    private var memberLookupSymbols: SymbolTable { symbols }

    /// One memoized `deferredCandidates` answer (KUU-4574): the dependency
    /// versions of every supertype-chain parent the walk visited, sampled
    /// after the walk, plus the filtered candidates. A child reparenting,
    /// supertype-edge, or visibility mutation under a visited parent bumps
    /// its version, so a match proves the memo still reflects the symbol
    /// table. The walk's own lazy drains and metadata loads all complete
    /// inside the walk, before the snapshot is taken; a walk whose own
    /// loads still move a visited parent's version is never stored.
    private struct DeferredResult {
        let dependencies: [(parent: SymbolID, version: Int)]
        let candidates: [SymbolID]
    }

    /// `name` → memoized deferred candidates. Guards with
    /// `deferredCacheLock`, mirroring `PackageMembersScope`: a scope chain
    /// can be traversed concurrently when parallel workers share a table.
    private var deferredResults: [InternedString: DeferredResult] = [:]
    private let deferredCacheLock = NSLock()

    init(parent: Scope?, symbols: SymbolTable, ownerSymbol: SymbolID, thisType: TypeID?) {
        self.ownerSymbol = ownerSymbol
        self.thisType = thisType
        super.init(parent: parent, symbols: symbols)
    }

    var receiverType: TypeID? {
        thisType
    }

    var owner: SymbolID {
        ownerSymbol
    }

    /// Classifiers declared on supertypes are visible by simple name inside
    /// the class body: `Sub.M` names `Outer.I` through `Sub`'s inherited
    /// member scope (KUU-3250). Only type-like kinds qualify so value
    /// lookups keep their existing candidate sets.
    ///
    /// Kotlin inherits nested classifiers through the superclass chain only:
    /// a nested classifier reachable solely via an interface supertype is
    /// unresolved by simple name (`Child : Contract` cannot name
    /// `Contract.Entry` as `Entry`), even when the interface sits behind a
    /// superclass in the chain. Interfaces therefore end the walk instead of
    /// being expanded (KUU-3637, KUU-3636).
    /// Repeat lookups dominated the type-check hot path: every name
    /// resolution reaching this scope re-walked the owner's supertype chain
    /// and sorted each visited parent's whole child set. Memoize the answer
    /// per name and revalidate the visited parents' dependency versions
    /// instead (KUU-4574).
    override func deferredCandidates(for name: InternedString) -> [SymbolID] {
        memberLookupSymbols.attribution?.increment(.memberScopeQueries)
        return withAttributionTiming(.deferredScopeCandidates, attribution: memberLookupSymbols.attribution) {
            deferredCacheLock.lock()
            let cached = deferredResults[name]
            deferredCacheLock.unlock()
            if let cached,
               memberLookupSymbols.memberScopeDependencyVersionsMatch(cached.dependencies)
            {
                return cached.candidates
            }

            var result: [SymbolID] = []
            var resultSeen = Set<SymbolID>()
            var seen: Set<SymbolID> = [ownerSymbol]
            var queue = [ownerSymbol]
            // Version of each visited parent sampled before its scan. The
            // walk's lazy child drains and supertype materialization can
            // still mutate an already-scanned parent later in the walk, so
            // the memo is stored only when every parent's version survives
            // the whole walk unchanged; a drifting walk simply recomputes on
            // the next query, exactly as before (KUU-4574).
            var preScanVersions: [Int] = []
            preScanVersions.reserveCapacity(4)
            var index = 0
            while index < queue.count {
                let current = queue[index]
                index += 1
                preScanVersions.append(
                    memberLookupSymbols.memberScopeDependencyVersion(of: current)
                )
                for child in memberLookupSymbols.children(of: current, named: name) {
                    guard let info = memberLookupSymbols.symbol(child) else { continue }
                    // Private members are not inherited: a `private` nested
                    // classifier declared on a supertype is not a member of this
                    // scope and must not shadow an accessible same-named
                    // declaration from an outer lexical scope (KUU-3798). The
                    // owner's own private members remain visible.
                    guard current == ownerSymbol || info.visibility != .private else { continue }
                    switch info.kind {
                    case .class, .interface, .object, .enumClass, .annotationClass, .typeAlias:
                        if resultSeen.insert(child).inserted {
                            result.append(child)
                        }
                    default:
                        break
                    }
                }
                for superSymbol in memberLookupSymbols.directSupertypes(for: current)
                    where seen.insert(superSymbol).inserted {
                    guard memberLookupSymbols.symbol(superSymbol)?.kind == .class else { continue }
                    queue.append(superSymbol)
                }
            }

            // Sample after the walk: the walk's own lazy loads have finished
            // by now, so the snapshot covers every mutation the result
            // depends on. Zip with the pre-scan samples in walk order —
            // `queue` visits each parent exactly once, so both lists align.
            let postWalkVersions = memberLookupSymbols.memberScopeDependencyVersions(of: queue)
            let walkWasStable = zip(preScanVersions, postWalkVersions)
                .allSatisfy { $0 == $1.version }
            if walkWasStable {
                deferredCacheLock.lock()
                deferredResults[name] = DeferredResult(
                    dependencies: postWalkVersions,
                    candidates: result
                )
                deferredCacheLock.unlock()
            }
            return result
        }
    }
}

final class FunctionScope: BaseScope {}
final class BlockScope: BaseScope {}
