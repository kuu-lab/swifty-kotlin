enum TopLevelFunctionReachability {
    private struct Candidate {
        let declID: DeclID
        let name: String
        let range: SourceRange
    }

    private struct ReachabilityInput {
        var rootNames: Set<String> = []
        var candidates: [Candidate] = []
        var hasMain = false
    }

    static func unreachableFunctionDecls(
        ast: ASTModule,
        sourceManager: SourceManager,
        interner: StringInterner
    ) -> Set<DeclID> {
        let input = collectInput(ast: ast, sourceManager: sourceManager, interner: interner)
        guard input.hasMain else { return [] }
        if let leanResult = leanUnreachableFunctionDecls(input: input, sourceManager: sourceManager) {
            return leanResult
        }
        return legacyUnreachableFunctionDecls(input: input, sourceManager: sourceManager)
    }

    /// Legacy lazy worklist retained as a fallback and as a regression oracle for
    /// the Lean name-graph calculation.
    static func legacyUnreachableFunctionDecls(
        ast: ASTModule,
        sourceManager: SourceManager,
        interner: StringInterner
    ) -> Set<DeclID> {
        let input = collectInput(ast: ast, sourceManager: sourceManager, interner: interner)
        guard input.hasMain else { return [] }
        return legacyUnreachableFunctionDecls(input: input, sourceManager: sourceManager)
    }

    private static func collectInput(
        ast: ASTModule,
        sourceManager: SourceManager,
        interner: StringInterner
    ) -> ReachabilityInput {
        let userFiles = ast.sortedFiles.filter {
            sourceManager.origin(of: $0.fileID)?.isBundledStdlib != true
        }
        var input = ReachabilityInput()
        if userFiles.contains(where: { !$0.scriptBody.isEmpty }) {
            input.hasMain = false
            return input
        }

        for file in userFiles {
            for importDecl in file.imports {
                if let last = importDecl.path.last {
                    input.rootNames.insert(interner.resolve(last))
                }
            }
            for declID in file.topLevelDecls {
                guard let decl = ast.arena.decl(declID) else { continue }
                guard case let .funDecl(function) = decl else {
                    input.rootNames.formUnion(identifiers(in: sourceManager.slice(declRange(of: decl))))
                    continue
                }
                let name = interner.resolve(function.name)
                let isRoot = name == "main"
                    || function.isScriptEntryPoint
                    || !function.annotations.isEmpty
                    || !function.modifiers.isDisjoint(with: [.operator, .external, .expect, .actual])
                if name == "main" { input.hasMain = true }
                if isRoot {
                    input.rootNames.formUnion(identifiers(in: sourceManager.slice(function.range)))
                } else {
                    input.candidates.append(Candidate(declID: declID, name: name, range: function.range))
                }
            }
        }
        return input
    }

    private static func legacyUnreachableFunctionDecls(
        input: ReachabilityInput,
        sourceManager: SourceManager
    ) -> Set<DeclID> {
        var candidatesByName: [String: [Candidate]] = [:]
        for candidate in input.candidates {
            candidatesByName[candidate.name, default: []].append(candidate)
        }
        var worklist = Array(input.rootNames)
        var seenNames = input.rootNames

        func enqueue(text: Substring) {
            forEachIdentifier(in: text) { name in
                if seenNames.insert(name).inserted { worklist.append(name) }
            }
        }

        while let name = worklist.popLast() {
            guard let candidates = candidatesByName.removeValue(forKey: name) else { continue }
            for candidate in candidates {
                enqueue(text: sourceManager.slice(candidate.range))
            }
        }
        return Set(candidatesByName.values.flatMap { $0.map(\.declID) })
    }

    private static func leanUnreachableFunctionDecls(
        input: ReachabilityInput,
        sourceManager: SourceManager
    ) -> Set<DeclID>? {
        let occurrenceSets = input.candidates.map { identifiers(in: sourceManager.slice($0.range)) }
        var names = input.rootNames
        for (candidate, occurrences) in zip(input.candidates, occurrenceSets) {
            names.insert(candidate.name)
            names.formUnion(occurrences)
        }
        let orderedNames = names.sorted()
        var nameIDs: [String: Int] = [:]
        for (index, name) in orderedNames.enumerated() {
            nameIDs[name] = index
        }

        let rootIDs = input.rootNames.sorted().compactMap { nameIDs[$0] }
        guard rootIDs.count == input.rootNames.count else { return nil }
        var words: [UInt64] = [
            UInt64(orderedNames.count), UInt64(rootIDs.count), UInt64(input.candidates.count),
        ]
        words.append(contentsOf: rootIDs.map { UInt64($0) })

        for (candidate, occurrences) in zip(input.candidates, occurrenceSets) {
            guard let nameID = nameIDs[candidate.name] else { return nil }
            let occurrenceIDs = occurrences.sorted().compactMap { nameIDs[$0] }
            guard occurrenceIDs.count == occurrences.count else { return nil }
            words.append(UInt64(nameID))
            words.append(UInt64(occurrenceIDs.count))
            words.append(contentsOf: occurrenceIDs.map { UInt64($0) })
        }

        guard let omittedPositions = LeanParser.topLevelFunctionReachability(
            words, outputCapacity: input.candidates.count
        ) else {
            return nil
        }
        var result = Set<DeclID>()
        for position in omittedPositions {
            guard input.candidates.indices.contains(position) else { return nil }
            result.insert(input.candidates[position].declID)
        }
        return result
    }

    private static func identifiers(in text: Substring) -> Set<String> {
        var result = Set<String>()
        forEachIdentifier(in: text) { result.insert($0) }
        return result
    }

    private static func forEachIdentifier(in text: Substring, _ body: (String) -> Void) {
        var current: [UInt8] = []
        func flush() {
            if !current.isEmpty {
                body(String(decoding: current, as: UTF8.self))
                current.removeAll(keepingCapacity: true)
            }
        }
        for byte in text.utf8 {
            let isIdentifierByte = (byte >= 0x30 && byte <= 0x39)
                || (byte >= 0x41 && byte <= 0x5A)
                || (byte >= 0x61 && byte <= 0x7A)
                || byte == 0x5F
                || byte >= 0x80
            if isIdentifierByte { current.append(byte) } else { flush() }
        }
        flush()
    }

    private static func declRange(of decl: Decl) -> SourceRange {
        switch decl {
        case let .classDecl(decl): decl.range
        case let .interfaceDecl(decl): decl.range
        case let .funDecl(decl): decl.range
        case let .propertyDecl(decl): decl.range
        case let .typeAliasDecl(decl): decl.range
        case let .objectDecl(decl): decl.range
        case let .enumEntryDecl(decl): decl.range
        }
    }
}
