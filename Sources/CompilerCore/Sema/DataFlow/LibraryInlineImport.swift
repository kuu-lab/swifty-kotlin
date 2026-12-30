import Foundation

extension DataFlowSemaPhase {
    static func parseImportedInlineFunction(
        path: String,
        importedSymbol: SymbolID,
        signature: FunctionSignature?,
        types: TypeSystem,
        interner: StringInterner,
        diagnostics: DiagnosticEngine,
        resolver: ImportedSymbolResolver,
        reifiedComponentTokens: Bool = false,
        packedValueParameterTypes: [TypeID]? = nil
    ) -> KIRFunction? {
        guard let content = try? String(contentsOfFile: path, encoding: .utf8) else {
            diagnostics.warning(
                "KSWIFTK-LIB-0002",
                "Unable to read inline KIR artifact: \(path)",
                range: nil
            )
            return nil
        }

        var functionName = interner.intern("__imported_inline_\(importedSymbol.rawValue)")
        let signatureParameterCount = (signature?.receiverType != nil ? 1 : 0) + (signature?.parameterTypes.count ?? 0)
        var parsedParameterCount = max(0, signatureParameterCount)
        var parsedParameterSymbols: [Int32] = []
        var isSuspend = false

        // Check every explicit version field before interpreting any header
        // metadata or body instruction. A headerless/v1 artifact must fail
        // closed even if its parameter metadata would otherwise only warn.
        let lines = content.split(whereSeparator: \.isNewline)
        var hasCurrentVersion = false
        var headerEnd = lines.endIndex
        for (index, rawLine) in lines.enumerated() {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line == "body:" {
                headerEnd = index
                break
            }
            guard line.hasPrefix("version=") else { continue }
            let version = String(line.dropFirst("version=".count))
            guard version == "2" else {
                diagnostics.error(
                    "KSWIFTK-LIB-0037",
                    "Unsupported inline KIR format version '\(version)' in '\(path)'; rebuild the library with a compatible compiler",
                    range: nil
                )
                return nil
            }
            hasCurrentVersion = true
        }
        guard hasCurrentVersion else {
            diagnostics.error(
                "KSWIFTK-LIB-0037",
                "Missing inline KIR format version in '\(path)'; rebuild the library with a compatible compiler",
                range: nil
            )
            return nil
        }

        // Bound the number of KIR parameters that can be requested by an
        // untrusted inline KIR artifact.  This prevents a tiny `params=<huge>`
        // line from driving a billion-iteration allocation loop.
        let maxAllowedParameterCount = ImportedLibraryLimits.maxCallableArity

        for rawLine in lines[..<headerEnd] {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty {
                continue
            }
            guard let separatorIndex = line.firstIndex(of: "=") else {
                continue
            }
            let key = String(line[..<separatorIndex])
            let value = String(line[line.index(after: separatorIndex)...])
            switch key {
            case "nameB64":
                if let decoded = decodeBase64String(value) {
                    functionName = interner.intern(decoded)
                }
            case "params":
                if let rawValue = Int(value) {
                    parsedParameterCount = max(0, rawValue)
                    guard parsedParameterCount <= maxAllowedParameterCount else {
                        diagnostics.error(
                            "KSWIFTK-LIB-0020",
                            "Inline KIR parameter count \(parsedParameterCount) in '\(path)' exceeds the maximum supported (\(maxAllowedParameterCount))",
                            range: nil
                        )
                        return nil
                    }
                }
            case "paramSymbols":
                let rawSymbols = parseInlineIntList(value)
                parsedParameterSymbols = rawSymbols.compactMap { Int32(exactly: $0) }
                guard parsedParameterSymbols.count == rawSymbols.count else {
                    diagnostics.warning(
                        "KSWIFTK-LIB-0023",
                        "Parameter symbol outside signed 32-bit range in inline KIR artifact '\(path)'; the function will not be inlined",
                        range: nil
                    )
                    return nil
                }
                guard parsedParameterSymbols.count <= maxAllowedParameterCount else {
                    diagnostics.error(
                        "KSWIFTK-LIB-0020",
                        "Inline KIR parameter-symbol count \(parsedParameterSymbols.count) in '\(path)' exceeds the maximum supported (\(maxAllowedParameterCount))",
                        range: nil
                    )
                    return nil
                }
            case "suspend":
                isSuspend = value == "1" || value == "true"
            default:
                continue
            }
        }

        parsedParameterCount = max(parsedParameterCount, parsedParameterSymbols.count)
        guard parsedParameterCount <= maxAllowedParameterCount else {
            diagnostics.error(
                "KSWIFTK-LIB-0020",
                "Inline KIR parameter count \(parsedParameterCount) in '\(path)' exceeds the maximum supported (\(maxAllowedParameterCount))",
                range: nil
            )
            return nil
        }
        var params: [KIRParameter] = []
        var parameterSymbolMapping: [Int32: SymbolID] = [:]
        let hasReceiver = signature?.receiverType != nil
        for index in 0 ..< parsedParameterCount {
            let localSymbol = importedInlineParameterSymbol(functionSymbol: importedSymbol, index: index)
            let paramType: TypeID
            if let signature, index == 0, let receiverType = signature.receiverType {
                paramType = receiverType
            } else if let signature, index < parsedParameterCount {
                let parameterIndex = index - (hasReceiver ? 1 : 0)
                if parameterIndex >= 0 && parameterIndex < signature.parameterTypes.count {
                    paramType = packedValueParameterTypes?[parameterIndex] ?? signature.parameterTypes[parameterIndex]
                } else if index >= signatureParameterCount,
                          index < signatureParameterCount + signature.reifiedTypeParameterIndices.count * (reifiedComponentTokens ? 2 : 1) {
                    // Reified tokens follow the declared arguments in KIR.
                    // They are raw runtime words; treating the hidden token as
                    // Any makes imported HOF expansion box it and breaks is/T::class.
                    paramType = types.intType
                } else {
                    paramType = types.anyType
                }
            } else {
                paramType = types.anyType
            }
            params.append(KIRParameter(symbol: localSymbol, type: paramType))
            if index < parsedParameterSymbols.count {
                parameterSymbolMapping[parsedParameterSymbols[index]] = localSymbol
            }
        }

        // Reuse the original line slices, trimming one body line at a time.
        // Do not make a second owned String array (or reserve instruction
        // capacity based on untrusted whitespace-only lines).
        let bodyStart = headerEnd < lines.endIndex ? headerEnd + 1 : headerEnd
        var body: [KIRInstruction] = []
        var importLabelCounter: Int32 = 900_000
        var importExprCounter: Int32 = 900_000
        for rawLine in lines[bodyStart...] {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }
            guard let instructions = parseImportedInlineInstructions(
                line: line,
                parameterSymbolMapping: parameterSymbolMapping,
                interner: interner,
                labelCounter: &importLabelCounter,
                exprCounter: &importExprCounter,
                resolver: resolver
            ) else {
                // Dropping a single instruction leaves the remaining ones reading
                // registers that are never defined, which silently miscompiles the
                // call site. Skip the inline body entirely instead so the call
                // keeps targeting the library function.
                diagnostics.warning(
                    "KSWIFTK-LIB-0023",
                    "Unsupported instruction in inline KIR artifact '\(path)'; the function will not be inlined",
                    range: nil
                )
                return nil
            }
            body.append(contentsOf: instructions.lazy.map(shiftImportedInlineExprIDs))
        }
        if body.isEmpty {
            body = [.returnUnit]
        }

        return KIRFunction(
            symbol: importedSymbol,
            name: functionName,
            params: params,
            returnType: signature?.returnType ?? types.anyType,
            body: body,
            isSuspend: isSuspend,
            isInline: true
        )
    }

    /// Expression IDs in an inline KIR artifact are the ones the library used
    /// when it was compiled, so they would otherwise alias unrelated
    /// expressions of the importing module — inline expansion looks types and
    /// expression kinds up by ID in the importing arena and would read whatever
    /// happens to sit at the same index. Shifting them out of that range keeps
    /// an imported body's expressions unresolvable there, which is the correct
    /// answer: the artifact carries no expression types.
    private static let importedInlineExprIDBase: Int32 = 4_000_000

    private static func shiftImportedInlineExprIDs(_ instruction: KIRInstruction) -> KIRInstruction {
        ImportedInlineKIRMaterializer.remapInstruction(instruction) { id in
            KIRExprID(rawValue: Self.importedInlineExprIDBase &+ id.rawValue)
        }
    }

    private static func importedInlineParameterSymbol(functionSymbol: SymbolID, index: Int) -> SymbolID {
        let raw = Int32(truncatingIfNeeded: Int64(-200_000) - Int64(functionSymbol.rawValue) * 64 - Int64(index))
        return SymbolID(rawValue: raw)
    }

    private static func parseImportedInlineInstructions(
        line: String,
        parameterSymbolMapping: [Int32: SymbolID],
        interner: StringInterner,
        labelCounter: inout Int32,
        exprCounter: inout Int32,
        resolver: ImportedSymbolResolver
    ) -> [KIRInstruction]? {
        let parts = line.split(separator: " ")
        guard let opcode = parts.first else {
            return nil
        }
        let pairs = parseInlineKeyValuePairs(parts.dropFirst())

        if opcode == "select" {
            guard let condition = parseImportedExprID(pairs["condition"]),
                  let thenValue = parseImportedExprID(pairs["then"]),
                  let elseValue = parseImportedExprID(pairs["else"]),
                  let result = parseImportedExprID(pairs["result"])
            else {
                return nil
            }
            let elseLabel = labelCounter
            let endLabel = labelCounter + 1
            labelCounter += 2
            let falseExprID = KIRExprID(rawValue: exprCounter)
            exprCounter += 1
            return [
                .constValue(result: result, value: .unit),
                .constValue(result: falseExprID, value: .boolLiteral(false)),
                .jumpIfEqual(lhs: condition, rhs: falseExprID, target: elseLabel),
                .copy(from: thenValue, to: result),
                .jump(endLabel),
                .label(elseLabel),
                .copy(from: elseValue, to: result),
                .label(endLabel),
            ]
        }

        guard let instruction = parseImportedInlineInstruction(
            line: line,
            pairs: pairs,
            opcode: opcode,
            parameterSymbolMapping: parameterSymbolMapping,
            interner: interner,
            resolver: resolver
        ) else {
            return nil
        }
        return [instruction]
    }

    private static func parseImportedExprID(_ raw: String?) -> KIRExprID? {
        raw.flatMap { Int32($0) }.map(KIRExprID.init(rawValue:))
    }

    private static func parseImportedArgumentIDs(_ raw: String?) -> [KIRExprID]? {
        let values = parseInlineIntList(raw ?? "[]")
        var arguments: [KIRExprID] = []
        arguments.reserveCapacity(values.count)
        for value in values {
            guard let id = Int32(exactly: value) else { return nil }
            arguments.append(KIRExprID(rawValue: id))
        }
        return arguments
    }

    private static func parseImportedLabelID(_ raw: String?) -> Int32? {
        guard let raw, let id = Int32(raw), id >= 0, id <= InlineLabelAllocator.maxSupportedLabel else {
            return nil
        }
        return id
    }

    private static func parseImportedInlineInstruction(
        line _: String,
        pairs: [String: String],
        opcode: Substring,
        parameterSymbolMapping: [Int32: SymbolID],
        interner: StringInterner,
        resolver: ImportedSymbolResolver
    ) -> KIRInstruction? {
        func returnTarget(_ key: String) -> KIRReturnTarget? {
            guard let encoded = pairs[key], let link = decodeBase64String(encoded), !link.isEmpty else { return nil }
            if let symbol = resolver.symbol(forLinkName: link) { return .function(symbol) }
            return .importedFunction(interner.intern(link))
        }
        for key in ["targetB64", "functionB64"] where pairs[key] != nil {
            guard returnTarget(key) != nil else { return nil }
        }
        switch opcode {
        case "nop":
            return .nop
        case "beginBlock":
            return .beginBlock
        case "endBlock":
            return .endBlock
        case "label":
            guard let id = parseImportedLabelID(pairs["id"]) else { return nil }
            return .label(id)
        case "jump":
            guard let target = parseImportedLabelID(pairs["target"]) else { return nil }
            return .jump(target)
        case "jumpIfEqual":
            guard let lhs = parseImportedExprID(pairs["lhs"]),
                  let rhs = parseImportedExprID(pairs["rhs"]),
                  let target = parseImportedLabelID(pairs["target"])
            else {
                return nil
            }
            return .jumpIfEqual(
                lhs: lhs,
                rhs: rhs,
                target: target
            )
        case "const":
            guard let result = parseImportedExprID(pairs["result"]),
                  let valueToken = pairs["value"],
                  let value = parseImportedInlineExprKind(
                      token: valueToken,
                      parameterSymbolMapping: parameterSymbolMapping,
                      interner: interner,
                      resolver: resolver
                  )
            else {
                return nil
            }
            return .constValue(result: result, value: value)
        case "binary":
            guard let opRaw = pairs["op"], let op = parseBinaryOp(opRaw),
                  let lhs = parseImportedExprID(pairs["lhs"]),
                  let rhs = parseImportedExprID(pairs["rhs"]),
                  let result = parseImportedExprID(pairs["result"])
            else {
                return nil
            }
            return .binary(
                op: op,
                lhs: lhs,
                rhs: rhs,
                result: result
            )
        case "unary":
            guard let opRaw = pairs["op"], let op = parseUnaryOp(opRaw),
                  let operand = parseImportedExprID(pairs["operand"]),
                  let result = parseImportedExprID(pairs["result"])
            else {
                return nil
            }
            return .unary(
                op: op,
                operand: operand,
                result: result
            )
        case "copy":
            guard let from = parseImportedExprID(pairs["from"]),
                  let to = parseImportedExprID(pairs["to"])
            else {
                return nil
            }
            return .copy(
                from: from,
                to: to
            )
        case "nullAssert":
            guard let operand = parseImportedExprID(pairs["operand"]),
                  let result = parseImportedExprID(pairs["result"])
            else {
                return nil
            }
            return .nullAssert(
                operand: operand,
                result: result
            )
        case "jumpIfNotNull":
            guard let value = parseImportedExprID(pairs["value"]),
                  let target = parseImportedLabelID(pairs["target"])
            else {
                return nil
            }
            return .jumpIfNotNull(
                value: value,
                target: target
            )
        case "storeGlobal":
            guard let value = parseImportedExprID(pairs["value"]),
                  let symbol = parseImportedSymbol(
                      pairs: pairs,
                      resolver: resolver
                  )
            else {
                return nil
            }
            return .storeGlobal(
                value: value,
                symbol: symbol
            )
        case "loadGlobal":
            guard let result = parseImportedExprID(pairs["result"]),
                  let symbol = parseImportedSymbol(
                      pairs: pairs,
                      resolver: resolver
                  )
            else {
                return nil
            }
            return .loadGlobal(
                result: result,
                symbol: symbol
            )
        case "rethrow":
            guard let value = parseImportedExprID(pairs["value"]) else {
                return nil
            }
            return .rethrow(value: value)
        case "beginFinallyGuard":
            return .beginFinallyGuard
        case "beginNonLocalReturnScope":
            guard let value = parseImportedExprID(pairs["value"]),
                  let targetRaw = pairs["target"], let target = Int32(targetRaw)
            else { return nil }
            return .beginNonLocalReturnScope(value: value, target: target, function: returnTarget("functionB64"))
        case "endNonLocalReturnScope":
            return .endNonLocalReturnScope
        case "beginFinallyCleanup":
            guard let raw = pairs["skipping"], let skipping = Int(raw), skipping >= 0 else { return nil }
            return .beginFinallyCleanup(skipping: skipping)
        case "endFinallyCleanup":
            return .endFinallyCleanup
        case "resumeNonLocalReturn":
            guard let value = parseImportedExprID(pairs["value"]) else { return nil }
            return .resumeNonLocalReturn(value)
        case "endFinallyGuard":
            return .endFinallyGuard
        case "returnUnit":
            return .returnUnit
        case "returnValue":
            guard let value = parseImportedExprID(pairs["value"]) else {
                return nil
            }
            return .returnValue(value)
        case "returnIfEqual":
            guard let lhs = parseImportedExprID(pairs["lhs"]),
                  let rhs = parseImportedExprID(pairs["rhs"])
            else {
                return nil
            }
            return .returnIfEqual(
                lhs: lhs,
                rhs: rhs
            )
        case "nonLocalReturn":
            guard let value = parseImportedExprID(pairs["value"]) else {
                return nil
            }
            return .nonLocalReturn(value, target: returnTarget("targetB64"))
        case "nonLocalReturnUnit":
            return .nonLocalReturn(nil, target: returnTarget("targetB64"))
        case "call":
            guard let calleeEncoded = pairs["calleeB64"],
                  let calleeName = decodeBase64String(calleeEncoded)
            else {
                return nil
            }
            guard let args = parseImportedArgumentIDs(pairs["args"]) else { return nil }
            let result: KIRExprID? = if let resultRaw = pairs["result"], resultRaw != "_" {
                Int32(resultRaw).map(KIRExprID.init(rawValue:))
            } else {
                nil
            }
            let thrownResult: KIRExprID? = if let raw = pairs["thrownResult"], raw != "_" {
                Int32(raw).map(KIRExprID.init(rawValue:))
            } else {
                nil
            }
            let canThrowRaw = pairs["canThrow"] ?? "0"
            let canThrow = canThrowRaw == "1" || canThrowRaw == "true"
            let isSuperCallRaw = pairs["isSuperCall"] ?? "0"
            let isSuperCall = isSuperCallRaw == "1" || isSuperCallRaw == "true"
            var callSymbol: SymbolID? = nil
            var resolvedCalleeName = calleeName
            if let rawSymbol = pairs["symbol"].flatMap(Int32.init),
               let parameterSymbol = parameterSymbolMapping[rawSymbol]
            {
                // Calls to function-valued parameters must share the local
                // identity used by their symbolRef constants. Producer FQ
                // names resolve to metadata symbols, not these body locals.
                callSymbol = parameterSymbol
            } else if let linkEncoded = pairs["linkB64"],
               let linkName = decodeBase64String(linkEncoded),
               !linkName.isEmpty
            {
                if let consumerSymbol = resolver.symbol(forLinkName: linkName) {
                    callSymbol = consumerSymbol
                } else {
                    // The callee is defined by the library itself (a mangled
                    // `kk_fn_*` symbol in its object archive) and has no
                    // counterpart in the consumer's symbol table. The declared
                    // name would not resolve at link time, so call the library
                    // symbol directly.
                    resolvedCalleeName = linkName
                }
            } else if let symbolFQNameEncoded = pairs["symbolFQNameB64"],
                      let symbolFQName = decodeBase64String(symbolFQNameEncoded)
            {
                callSymbol = resolver.symbol(forFQName: symbolFQName)
            }
            return .call(
                symbol: callSymbol,
                callee: interner.intern(resolvedCalleeName),
                arguments: args,
                result: result,
                canThrow: canThrow,
                thrownResult: thrownResult,
                isSuperCall: isSuperCall
            )
        case "virtualCall":
            guard let calleeEncoded = pairs["calleeB64"],
                  let calleeName = decodeBase64String(calleeEncoded),
                  let receiver = parseImportedExprID(pairs["receiver"]),
                  let dispatch = parseImportedInlineDispatchKind(pairs["dispatch"] ?? "")
            else {
                return nil
            }
            guard let args = parseImportedArgumentIDs(pairs["args"]) else { return nil }
            let result: KIRExprID? = if let resultRaw = pairs["result"], resultRaw != "_" {
                Int32(resultRaw).map(KIRExprID.init(rawValue:))
            } else {
                nil
            }
            let thrownResult: KIRExprID? = if let thrownResultRaw = pairs["thrownResult"], thrownResultRaw != "_" {
                Int32(thrownResultRaw).map(KIRExprID.init(rawValue:))
            } else {
                nil
            }
            let canThrowRaw = pairs["canThrow"] ?? "0"
            let canThrow = canThrowRaw == "1" || canThrowRaw == "true"
            var callSymbol: SymbolID? = nil
            if let linkEncoded = pairs["linkB64"],
               let linkName = decodeBase64String(linkEncoded),
               !linkName.isEmpty,
               let consumerSymbol = resolver.symbol(forLinkName: linkName)
            {
                callSymbol = consumerSymbol
            } else if pairs["linkB64"] == nil,
                      let symbolFQNameEncoded = pairs["symbolFQNameB64"],
                      let symbolFQName = decodeBase64String(symbolFQNameEncoded)
            {
                callSymbol = resolver.symbol(forFQName: symbolFQName)
            }
            return .virtualCall(
                symbol: callSymbol,
                callee: interner.intern(calleeName),
                receiver: receiver,
                arguments: args,
                result: result,
                canThrow: canThrow,
                thrownResult: thrownResult,
                dispatch: dispatch
            )
        default:
            return nil
        }
    }

    private static func parseImportedInlineDispatchKind(_ token: String) -> KIRDispatchKind? {
        let parts = token.split(separator: ":", omittingEmptySubsequences: false)
        switch parts.first {
        case "vtable":
            guard parts.count == 2, let slot = Int(parts[1]) else { return nil }
            return .vtable(slot: slot)
        case "itable":
            guard parts.count == 3,
                  let interfaceSlot = Int(parts[1]),
                  let methodSlot = Int(parts[2])
            else { return nil }
            return .itable(interfaceSlot: interfaceSlot, methodSlot: methodSlot)
        case "itableDynamic":
            guard parts.count == 3,
                  let interfaceTypeID = Int64(parts[1]),
                  let methodSlot = Int(parts[2])
            else { return nil }
            return .itableDynamic(interfaceTypeID: interfaceTypeID, methodSlot: methodSlot)
        default:
            return nil
        }
    }

    private static func parseImportedInlineExprKind(
        token: String,
        parameterSymbolMapping: [Int32: SymbolID],
        interner: StringInterner,
        resolver: ImportedSymbolResolver
    ) -> KIRExprKind? {
        if token == "unit" {
            return .unit
        }
        if token == "null" {
            return .null
        }
        // The longest supported tag is symbolFQNameB64:. Don't scan an
        // unrecognized payload for a delimiter beyond the tag boundary.
        guard let colon = token.prefix("symbolFQNameB64:".count).firstIndex(of: ":") else {
            return nil
        }
        let payload = token[token.index(after: colon)...]
        switch token[..<colon] {
        case "int":
            return Int64(String(payload)).map(KIRExprKind.intLiteral)
        case "long":
            return Int64(String(payload)).map(KIRExprKind.longLiteral)
        case "uint":
            return UInt64(String(payload)).map(KIRExprKind.uintLiteral)
        case "ulong":
            return UInt64(String(payload)).map(KIRExprKind.ulongLiteral)
        case "float":
            return Double(String(payload)).map(KIRExprKind.floatLiteral)
        case "double":
            return Double(String(payload)).map(KIRExprKind.doubleLiteral)
        case "char":
            return UInt32(String(payload)).map(KIRExprKind.charLiteral)
        case "bool":
            let value = String(payload)
            return .boolLiteral(value == "1" || value == "true")
        case "stringB64":
            let encoded = String(payload)
            guard let decoded = decodeBase64String(encoded) else {
                return nil
            }
            return .stringLiteral(interner.intern(decoded))
        case "symbol":
            let raw = String(payload)
            guard let symbolRaw = Int32(raw) else {
                return nil
            }
            if let mapped = parameterSymbolMapping[symbolRaw] {
                return .symbolRef(mapped)
            }
            return .symbolRef(SymbolID(rawValue: symbolRaw))
        case "symbolFQNameB64":
            // Resolve library symbols by name because inline KIR symbol IDs
            // belong to the producer's symbol table.
            let encoded = String(payload)
            guard let fQName = decodeBase64String(encoded),
                  let symbol = resolver.symbol(forFQName: fQName)
            else {
                return nil
            }
            return .symbolRef(symbol)
        case "temp":
            return Int32(String(payload)).map(KIRExprKind.temporary)
        case "externB64":
            let encoded = String(payload)
            guard let decoded = decodeBase64String(encoded) else {
                return nil
            }
            return .externSymbolAddress(interner.intern(decoded))
        case "extern":
            return .externSymbolAddress(interner.intern(String(payload)))
        default:
            return nil
        }
    }

    private static func parseImportedSymbol(
        pairs: [String: String],
        resolver: ImportedSymbolResolver
    ) -> SymbolID? {
        if let encoded = pairs["symbolFQNameB64"],
           let fQName = decodeBase64String(encoded),
           let symbol = resolver.symbol(forFQName: fQName)
        {
            return symbol
        }
        guard let raw = pairs["symbol"], let value = Int32(raw) else {
            return nil
        }
        return SymbolID(rawValue: value)
    }

    private static func parseBinaryOp(_ raw: String) -> KIRBinaryOp? {
        switch raw {
        case "add":
            .add
        case "subtract":
            .subtract
        case "multiply":
            .multiply
        case "divide":
            .divide
        case "modulo":
            .modulo
        case "equal":
            .equal
        case "notEqual":
            .notEqual
        case "lessThan":
            .lessThan
        case "lessOrEqual":
            .lessOrEqual
        case "greaterThan":
            .greaterThan
        case "greaterOrEqual":
            .greaterOrEqual
        case "logicalAnd":
            .logicalAnd
        case "logicalOr":
            .logicalOr
        default:
            nil
        }
    }

    private static func parseUnaryOp(_ raw: String) -> KIRUnaryOp? {
        switch raw {
        case "not":
            .not
        case "unaryPlus":
            .unaryPlus
        case "unaryMinus":
            .unaryMinus
        default:
            nil
        }
    }

    private static func parseInlineKeyValuePairs(_ tokens: ArraySlice<Substring>) -> [String: String] {
        var mapping: [String: String] = [:]
        for token in tokens {
            guard let separatorIndex = token.firstIndex(of: "=") else {
                continue
            }
            let key = String(token[..<separatorIndex])
            let value = String(token[token.index(after: separatorIndex)...])
            mapping[key] = value
        }
        return mapping
    }

    private static func parseInlineIntList(_ token: String) -> [Int] {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        let inner: Substring
        if trimmed.hasPrefix("["), trimmed.hasSuffix("]") {
            inner = trimmed.dropFirst().dropLast()
        } else {
            inner = Substring(trimmed)
        }
        if inner.isEmpty {
            return []
        }
        return inner.split(separator: ",").compactMap { Int($0) }
    }

    private static func decodeBase64String(_ token: String) -> String? {
        guard let data = Data(base64Encoded: token),
              let decoded = String(data: data, encoding: .utf8)
        else {
            return nil
        }
        return decoded
    }
}
