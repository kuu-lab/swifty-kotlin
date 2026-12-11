enum LeanBundledPredeclareRowKind: UInt8 {
    case classOnly = 0
    case interfaceOnly = 1
    case classOrInterface = 2
    case any = 3
}

enum LeanBundledPredeclareDeclKind: UInt8 {
    case `class` = 0
    case interface = 1
    case object = 2
    case typeAlias = 3
}

enum LeanBundledPredeclareOwnerKind: UInt64 {
    case none = 0
    case skipFile = 1
    case basenameNominal = 2
}

struct LeanBundledPredeclareBasenameNominal: Equatable {
    let basename: String
    let nominal: String
}

struct LeanBundledPredeclareRowInput: Equatable {
    let packageFQName: [String]
    let kind: LeanBundledPredeclareRowKind
    let names: [String]
    let paths: [String]
    let basenameNominals: [LeanBundledPredeclareBasenameNominal]
    let bundledStdlibOnly: Bool
    let skipFileIfDefined: [String]
    let skipSweepIfDefined: [String]
    let shells: [String]
    let firstShellTypeParameter: String?
}

struct LeanBundledPredeclareDeclInput: Equatable {
    let kind: LeanBundledPredeclareDeclKind
    let name: String
}

struct LeanBundledPredeclareFileInput: Equatable {
    let packageFQName: [String]
    let path: String
    let isBundledStdlib: Bool
    let hasFileScope: Bool
    let decls: [LeanBundledPredeclareDeclInput]
}

struct LeanBundledPredeclareFileAction: Equatable {
    let fileIndex: Int
    let ownerKind: LeanBundledPredeclareOwnerKind
    let basenameNominalIndex: Int?
}

struct LeanBundledPredeclareBasenameNominalInternAction: Equatable {
    let fileIndex: Int
    let basenameNominalIndex: Int
}

struct LeanBundledPredeclareShellAction: Equatable {
    let shellIndex: Int
    let hasTypeParameter: Bool
}

struct LeanBundledPredeclareRowPlan: Equatable {
    let hasSkipSweepQuery: Bool
    let basenameNominalInternActions: [LeanBundledPredeclareBasenameNominalInternAction]
    let fileActions: [LeanBundledPredeclareFileAction]
    let shellActions: [LeanBundledPredeclareShellAction]
}

struct LeanBundledPredeclarePlan: Equatable {
    let rows: [LeanBundledPredeclareRowPlan]
}

extension LeanParser {
    private static func appendBundledPredeclareU32(_ bytes: inout [UInt8], _ value: Int) {
        precondition(value >= 0 && value <= UInt32.max)
        let value = UInt32(value)
        bytes.append(UInt8(value & 0xff))
        bytes.append(UInt8((value >> 8) & 0xff))
        bytes.append(UInt8((value >> 16) & 0xff))
        bytes.append(UInt8((value >> 24) & 0xff))
    }

    private static func appendBundledPredeclareText(_ bytes: inout [UInt8], _ text: String) {
        let utf8 = Array(text.utf8)
        appendBundledPredeclareU32(&bytes, utf8.count)
        bytes.append(contentsOf: utf8)
    }

    private static func appendBundledPredeclareTextList(_ bytes: inout [UInt8], _ texts: [String]) {
        appendBundledPredeclareU32(&bytes, texts.count)
        for text in texts {
            appendBundledPredeclareText(&bytes, text)
        }
    }

    private static func encodeBundledPredeclareInput(
        rows: [LeanBundledPredeclareRowInput],
        files: [LeanBundledPredeclareFileInput]
    ) -> [UInt8] {
        // Version 1 layout: row records in table order, then file records in sorted-file order.
        // Counts and string lengths are little-endian UInt32; strings are UTF-8 bytes.
        var bytes: [UInt8] = []
        appendBundledPredeclareU32(&bytes, 1)
        appendBundledPredeclareU32(&bytes, rows.count)
        for row in rows {
            appendBundledPredeclareTextList(&bytes, row.packageFQName)
            bytes.append(row.kind.rawValue)
            appendBundledPredeclareTextList(&bytes, row.names)
            appendBundledPredeclareTextList(&bytes, row.paths)
            appendBundledPredeclareU32(&bytes, row.basenameNominals.count)
            for entry in row.basenameNominals {
                appendBundledPredeclareText(&bytes, entry.basename)
                appendBundledPredeclareText(&bytes, entry.nominal)
            }
            bytes.append(row.bundledStdlibOnly ? 1 : 0)
            appendBundledPredeclareTextList(&bytes, row.skipFileIfDefined)
            appendBundledPredeclareTextList(&bytes, row.skipSweepIfDefined)
            appendBundledPredeclareTextList(&bytes, row.shells)
            if let firstShellTypeParameter = row.firstShellTypeParameter {
                bytes.append(1)
                appendBundledPredeclareText(&bytes, firstShellTypeParameter)
            } else {
                bytes.append(0)
            }
        }
        appendBundledPredeclareU32(&bytes, files.count)
        for file in files {
            appendBundledPredeclareTextList(&bytes, file.packageFQName)
            appendBundledPredeclareText(&bytes, file.path)
            bytes.append(file.isBundledStdlib ? 1 : 0)
            bytes.append(file.hasFileScope ? 1 : 0)
            appendBundledPredeclareU32(&bytes, file.decls.count)
            for decl in file.decls {
                bytes.append(decl.kind.rawValue)
                appendBundledPredeclareText(&bytes, decl.name)
            }
        }
        return bytes
    }

    private static func bundledPredeclareOutputWordLimit(
        rows: [LeanBundledPredeclareRowInput],
        files: [LeanBundledPredeclareFileInput]
    ) -> Int {
        2 + rows.reduce(0) { partial, row in
            partial + 4 + files.count * 5 + row.shells.count * 2
        }
    }

    private static func bundledPredeclareInt(_ word: UInt64) -> Int? {
        word <= UInt64(Int.max) ? Int(word) : nil
    }

    private static func decodeBundledPredeclarePlan(
        words: [UInt64],
        rows: [LeanBundledPredeclareRowInput],
        files: [LeanBundledPredeclareFileInput]
    ) -> LeanBundledPredeclarePlan? {
        guard words.count >= 2, words[0] == 1, words[1] == UInt64(rows.count) else { return nil }
        var cursor = 2
        var rowPlans: [LeanBundledPredeclareRowPlan] = []
        rowPlans.reserveCapacity(rows.count)
        for row in rows {
            guard cursor + 4 <= words.count else { return nil }
            let hasSkipSweepQuery = words[cursor]
            guard let fileActionCount = bundledPredeclareInt(words[cursor + 1]),
                  let shellActionCount = bundledPredeclareInt(words[cursor + 2]),
                  let basenameInternActionCount = bundledPredeclareInt(words[cursor + 3]),
                  hasSkipSweepQuery <= 1,
                  (hasSkipSweepQuery == 1) == !row.skipSweepIfDefined.isEmpty
            else { return nil }
            cursor += 4

            var basenameNominalInternActions: [LeanBundledPredeclareBasenameNominalInternAction] = []
            basenameNominalInternActions.reserveCapacity(basenameInternActionCount)
            var previousInternFileIndex = -1
            for _ in 0 ..< basenameInternActionCount {
                guard cursor + 2 <= words.count,
                      let fileIndex = bundledPredeclareInt(words[cursor]),
                      let basenameIndexPlusOne = bundledPredeclareInt(words[cursor + 1]),
                      fileIndex >= 0, fileIndex < files.count, fileIndex > previousInternFileIndex,
                      basenameIndexPlusOne > 0, basenameIndexPlusOne <= row.basenameNominals.count
                else { return nil }
                cursor += 2
                previousInternFileIndex = fileIndex
                basenameNominalInternActions.append(LeanBundledPredeclareBasenameNominalInternAction(
                    fileIndex: fileIndex,
                    basenameNominalIndex: basenameIndexPlusOne - 1
                ))
            }

            var fileActions: [LeanBundledPredeclareFileAction] = []
            fileActions.reserveCapacity(fileActionCount)
            var previousFileIndex = -1
            for _ in 0 ..< fileActionCount {
                guard cursor + 3 <= words.count,
                      let fileIndex = bundledPredeclareInt(words[cursor]),
                      let ownerKind = LeanBundledPredeclareOwnerKind(rawValue: words[cursor + 1]),
                      let basenameIndexPlusOne = bundledPredeclareInt(words[cursor + 2]),
                      fileIndex >= 0, fileIndex < files.count, fileIndex > previousFileIndex
                else { return nil }
                cursor += 3
                previousFileIndex = fileIndex

                let basenameNominalIndex: Int?
                switch ownerKind {
                case .basenameNominal:
                    guard basenameIndexPlusOne > 0, basenameIndexPlusOne <= row.basenameNominals.count else { return nil }
                    basenameNominalIndex = basenameIndexPlusOne - 1
                case .none, .skipFile:
                    guard basenameIndexPlusOne == 0 else { return nil }
                    basenameNominalIndex = nil
                }
                fileActions.append(LeanBundledPredeclareFileAction(
                    fileIndex: fileIndex,
                    ownerKind: ownerKind,
                    basenameNominalIndex: basenameNominalIndex
                ))
            }

            guard shellActionCount == row.shells.count else { return nil }
            var shellActions: [LeanBundledPredeclareShellAction] = []
            shellActions.reserveCapacity(shellActionCount)
            for expectedShellIndex in 0 ..< shellActionCount {
                guard cursor + 2 <= words.count,
                      let shellIndex = bundledPredeclareInt(words[cursor]),
                      shellIndex == expectedShellIndex,
                      words[cursor + 1] <= 1
                else { return nil }
                let hasTypeParameter = words[cursor + 1] == 1
                let expectedTypeParameter = expectedShellIndex == 0 && row.firstShellTypeParameter != nil
                guard hasTypeParameter == expectedTypeParameter else { return nil }
                cursor += 2
                shellActions.append(LeanBundledPredeclareShellAction(
                    shellIndex: shellIndex,
                    hasTypeParameter: hasTypeParameter
                ))
            }
            rowPlans.append(LeanBundledPredeclareRowPlan(
                hasSkipSweepQuery: hasSkipSweepQuery == 1,
                basenameNominalInternActions: basenameNominalInternActions,
                fileActions: fileActions,
                shellActions: shellActions
            ))
        }
        guard cursor == words.count else { return nil }
        return LeanBundledPredeclarePlan(rows: rowPlans)
    }

    static func bundledPredeclarePlan(
        rows: [LeanBundledPredeclareRowInput],
        files: [LeanBundledPredeclareFileInput]
    ) -> LeanBundledPredeclarePlan? {
        let input = encodeBundledPredeclareInput(rows: rows, files: files)
        guard let result = runScan(
            BundledPredeclareInput(bytes: input),
            capacityBoost: bundledPredeclareOutputWordLimit(rows: rows, files: files)
        ) else { return nil }
        return decodeBundledPredeclarePlan(words: result.words, rows: rows, files: files)
    }
}
