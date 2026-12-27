import Foundation

public enum KIRInterpreterOutcome: Equatable, Sendable {
    case completed(stdout: String)
    case fallback(reason: String)
}

public enum KIRInterpreter {
    public static func run(context ctx: CompilationContext) -> KIRInterpreterOutcome {
        guard let kir = ctx.kir, let ast = ctx.ast, let sema = ctx.sema else {
            return .fallback(reason: "frontend state unavailable")
        }
        guard let entry = ExecutableEntryPointSelector.firstFileLevelSymbol(
            ast: ast, bindings: sema.bindings, arena: kir.arena, interner: ctx.interner,
            symbols: sema.symbols, entryPointFQName: ctx.options.entryPointFQName
        ) else {
            return .fallback(reason: "no entry point")
        }
        let engine = KIRInterpreterEngine(kir: kir, sema: sema, interner: ctx.interner)
        let box = KIRInterpreterEngineBox(engine)
        let outcome = try? LargeStackExecutor.run { box.engine.execute(entry: entry) }
        return outcome ?? .fallback(reason: "interpreter failed to start")
    }
}

private final class KIRInterpreterEngineBox: @unchecked Sendable {
    let engine: KIRInterpreterEngine
    init(_ engine: KIRInterpreterEngine) { self.engine = engine }
}

private enum IValue: Equatable {
    case int(Int64)
    case string(String)
    case unit
    case null

    var equalityOperand: (kind: UInt8, bits: UInt64) {
        switch self {
        case .null: (0, 0)
        case let .int(value): (1, UInt64(bitPattern: value))
        case .string, .unit: (2, 0)
        }
    }
}

private enum InterpreterComparison: UInt8 {
    case boxedFloat = 0
    case boxedDouble = 1
    case nullableBoxedFloat = 2
    case nullableBoxedDouble = 3
    case nullablePrimitiveEqual = 4
    case nullablePrimitiveNotEqual = 5
}

private enum InterpreterComparisonOutcome: UInt8 {
    case unequal = 0
    case equal = 1
    case expectedInteger = 2
    case hostEquality = 3
    case hostInequality = 4
}

private struct InterpreterBail: Error {
    let reason: String
}

final class KIRInterpreterEngine {
    private static let maxCallDepth = 5000

    private enum Callee {
        case user(KIRFunction)
        case builtin(InterpreterCalleeKind, name: String)
        case console(newline: Bool, hasArgument: Bool)
        case stdlibInit
    }

    private struct CalleeKey: Hashable {
        let symbol: SymbolID?
        let name: InternedString
    }

    private let kir: KIRModule
    private let sema: SemaModule
    private let interner: StringInterner
    private let globalSymbols: Set<SymbolID>
    private var globals: [SymbolID: IValue] = [:]
    private var callees: [CalleeKey: Callee?] = [:]
    private var labelIndexByFunction: [SymbolID: [Int32: Int]] = [:]
    private var output = ""
    private var depth = 0

    init(kir: KIRModule, sema: SemaModule, interner: StringInterner) {
        self.kir = kir
        self.sema = sema
        self.interner = interner
        var globals: Set<SymbolID> = []
        for decl in kir.arena.declarations {
            if case let .global(global) = decl { globals.insert(global.symbol) }
        }
        globalSymbols = globals
    }

    func execute(entry: SymbolID) -> KIRInterpreterOutcome {
        guard let function = kir.arena.function(for: entry) else {
            return .fallback(reason: "entry function has no body")
        }
        guard function.params.isEmpty else {
            return .fallback(reason: "entry point takes arguments")
        }
        if let reason = analyze(entry: function) {
            return .fallback(reason: reason)
        }
        do {
            _ = try call(function, arguments: [])
            return .completed(stdout: output)
        } catch let bail as InterpreterBail {
            return .fallback(reason: bail.reason)
        } catch {
            return .fallback(reason: "\(error)")
        }
    }

    private func resolveCallee(symbol: SymbolID?, name: InternedString) -> Callee? {
        let key = CalleeKey(symbol: symbol, name: name)
        if let cached = callees[key] { return cached }

        let function = symbol.flatMap { kir.arena.function(for: $0) }
        let info = symbol.flatMap { sema.symbols.symbol($0) }
        let signature = symbol.flatMap { sema.symbols.functionSignature(for: $0) }
        let linkName = interner.resolve(name)
        let kind = requireLeanResult(LeanParser.interpreterCallee(
            hasBody: function != nil,
            linkName: linkName,
            symbolName: info?.fqName.map(interner.resolve) ?? [],
            signature: signature,
            stringType: sema.types.stringType
        ))
        let callee: Callee? = switch kind {
        case .unsupported: nil
        case .user: .user(requireLeanResult(function))
        case .stdlibInit: .stdlibInit
        case .print: .console(newline: false, hasArgument: false)
        case .printString: .console(newline: false, hasArgument: true)
        case .println: .console(newline: true, hasArgument: false)
        case .printlnString: .console(newline: true, hasArgument: true)
        default: .builtin(kind, name: linkName)
        }
        callees.updateValue(callee, forKey: key)
        return callee
    }

    private enum GraphAnalysis {
        case success
        case failure(String)
        case unavailable(String)
    }

    func analyzeForTesting(entry: KIRFunction) -> String? {
        analyze(entry: entry)
    }

    private func analyze(entry: KIRFunction) -> String? {
        switch analyzeWithLean(entry: entry) {
        case .success:
            return nil
        case let .failure(reason):
            return reason
        case let .unavailable(reason):
            return "Lean interpreter graph analysis unavailable: \(reason)"
        }
    }

    private func analyzeWithLean(entry: KIRFunction) -> GraphAnalysis {
        let functions = kir.arena.declarations.compactMap { declaration -> KIRFunction? in
            guard case let .function(function) = declaration else { return nil }
            return function
        }
        guard functions.count < 65535 else {
            return .unavailable("module exceeds graph function limit")
        }
        guard let entryIndex = functions.firstIndex(where: { $0.symbol == entry.symbol }) else {
            return .unavailable("entry function is missing from graph")
        }
        var indexBySymbol: [SymbolID: Int] = [:]
        for (index, function) in functions.enumerated() { indexBySymbol[function.symbol] = index }

        var bytes: [UInt8] = []
        bytes.reserveCapacity(functions.count * 3)
        func appendUInt16(_ value: Int) {
            bytes.append(UInt8(value & 0xff))
            bytes.append(UInt8((value >> 8) & 0xff))
        }
        func appendUInt32(_ value: Int32) {
            let bits = UInt32(bitPattern: value)
            bytes.append(UInt8(bits & 0xff))
            bytes.append(UInt8((bits >> 8) & 0xff))
            bytes.append(UInt8((bits >> 16) & 0xff))
            bytes.append(UInt8((bits >> 24) & 0xff))
        }
        for function in functions {
            guard function.body.count < 65535 else {
                return .unavailable("function exceeds graph instruction limit")
            }
            bytes.append(function.isSuspend ? 1 : 0)
            appendUInt16(function.body.count)
            let paramSymbols = Set(function.params.map(\.symbol))
            for instruction in function.body {
                var action = 0
                var target = 0
                var aux: Int32 = 0
                switch instruction {
                case .nop, .beginBlock, .endBlock, .label, .jump, .jumpIfEqual, .jumpIfNotNull,
                     .copy, .returnUnit, .returnValue:
                    break
                case let .constValue(_, value):
                    switch value {
                    case .intLiteral, .longLiteral, .boolLiteral, .stringLiteral, .charLiteral, .unit, .null:
                        break
                    case let .symbolRef(symbol) where paramSymbols.contains(symbol) || globalSymbols.contains(symbol):
                        break
                    default:
                        action = 1
                    }
                case let .loadGlobal(_, symbol), let .storeGlobal(_, symbol):
                    if !globalSymbols.contains(symbol) { action = 2 }
                case let .call(symbol, callee, _, _, _, _, isSuperCall, _):
                    if isSuperCall {
                        action = 3
                    } else if let resolved = resolveCallee(symbol: symbol, name: callee) {
                        if case let .user(targetFunction) = resolved,
                           let targetIndex = indexBySymbol[targetFunction.symbol] {
                            action = 7
                            target = targetIndex + 1
                        }
                    } else {
                        action = 4
                        aux = callee.rawValue
                    }
                default:
                    action = 5
                }
                bytes.append(UInt8(action))
                appendUInt16(target)
                appendUInt32(aux)
            }
        }

        guard let analysis = LeanParser.interpreterGraphAnalysis(
            bytes: bytes,
            functionCount: functions.count,
            entryIndex: entryIndex
        ) else { return .unavailable("Lean graph bridge did not return a valid result") }
        if analysis.succeeded { return .success }
        guard let reason = leanFailureReason(analysis, functions: functions) else {
            return .unavailable("Lean graph result has an invalid failure description")
        }
        return .failure(reason)
    }

    private func leanFailureReason(
        _ analysis: (succeeded: Bool, functionIndex: Int, instructionIndex: Int, reasonCode: Int, aux: Int),
        functions: [KIRFunction]
    ) -> String? {
        guard functions.indices.contains(analysis.functionIndex) else { return nil }
        let function = functions[analysis.functionIndex]
        let name = interner.resolve(function.name)
        switch analysis.reasonCode {
        case 1:
            guard function.body.indices.contains(analysis.instructionIndex),
                  case let .constValue(_, value) = function.body[analysis.instructionIndex]
            else { return nil }
            return "constant \(value) in \(name)"
        case 2:
            return "external global in \(name)"
        case 3:
            return "super call in \(name)"
        case 4:
            guard analysis.aux >= Int(Int32.min), analysis.aux <= Int(UInt32.max) else { return nil }
            let callee = InternedString(rawValue: Int32(bitPattern: UInt32(analysis.aux)))
            return "call to \(interner.resolve(callee)) in \(name)"
        case 5:
            guard function.body.indices.contains(analysis.instructionIndex) else { return nil }
            return "instruction \(function.body[analysis.instructionIndex]) in \(name)"
        case 6:
            return "suspend function \(name)"
        default:
            return nil
        }
    }

    private func labelIndex(for function: KIRFunction) -> [Int32: Int] {
        if let cached = labelIndexByFunction[function.symbol] { return cached }
        var index: [Int32: Int] = [:]
        for (position, instruction) in function.body.enumerated() {
            if case let .label(id) = instruction { index[id] = position }
        }
        labelIndexByFunction[function.symbol] = index
        return index
    }

    private func call(_ function: KIRFunction, arguments: [IValue]) throws -> IValue {
        guard depth < Self.maxCallDepth else { throw InterpreterBail(reason: "call depth exceeded") }
        guard arguments.count == function.params.count else {
            throw InterpreterBail(reason: "arity mismatch calling \(interner.resolve(function.name))")
        }
        depth += 1
        defer { depth -= 1 }

        var params: [SymbolID: IValue] = [:]
        for (parameter, argument) in zip(function.params, arguments) { params[parameter.symbol] = argument }
        var registers: [Int32: IValue] = [:]
        let labels = labelIndex(for: function)
        let body = function.body
        var pc = 0

        // A register naming a top-level property aliases that property's
        // storage: native codegen stores writes to it into the global.
        func globalAlias(_ id: KIRExprID) -> SymbolID? {
            if case let .symbolRef(symbol)? = kir.arena.expr(id), globalSymbols.contains(symbol) { return symbol }
            return nil
        }
        func write(_ id: KIRExprID, _ value: IValue) {
            registers[id.rawValue] = value
            if let symbol = globalAlias(id) { globals[symbol] = value }
        }
        func read(_ id: KIRExprID) throws -> IValue {
            if let symbol = globalAlias(id) { return globals[symbol] ?? .int(0) }
            if let value = registers[id.rawValue] { return value }
            if let expr = kir.arena.expr(id) {
                switch expr {
                case let .intLiteral(v), let .longLiteral(v): return .int(v)
                case let .boolLiteral(b): return .int(b ? 1 : 0)
                case let .stringLiteral(s): return .string(interner.resolve(s))
                case .null: return .null
                default: break
                }
            }
            throw InterpreterBail(reason: "uninitialized register r\(id.rawValue)")
        }
        func jump(to label: Int32) throws {
            guard let target = labels[label] else { throw InterpreterBail(reason: "unknown label L\(label)") }
            pc = target
        }

        while pc < body.count {
            let instruction = body[pc]
            pc += 1
            switch instruction {
            case .nop, .beginBlock, .endBlock, .label:
                break
            case let .jump(label):
                try jump(to: label)
            case let .jumpIfEqual(lhs, rhs, target):
                if try read(lhs) == read(rhs) { try jump(to: target) }
            case let .jumpIfNotNull(value, target):
                if try read(value) != .null { try jump(to: target) }
            case let .constValue(result, value):
                if case let .symbolRef(symbol) = value, params[symbol] == nil, globalSymbols.contains(symbol) {
                    break
                }
                registers[result.rawValue] = try constant(value, params: params)
            case let .copy(from, to):
                write(to, try read(from))
            case let .loadGlobal(result, symbol):
                registers[result.rawValue] = globals[symbol] ?? .int(0)
            case let .storeGlobal(value, symbol):
                globals[symbol] = try read(value)
            case .returnUnit:
                return .unit
            case let .returnValue(id):
                return try read(id)
            case let .call(symbol, calleeName, arguments, result, _, thrownResult, _, _):
                guard let callee = resolveCallee(symbol: symbol, name: calleeName) else {
                    throw InterpreterBail(reason: "call to \(interner.resolve(calleeName))")
                }
                let values = try arguments.map(read)
                let value: IValue
                switch callee {
                case let .user(target): value = try call(target, arguments: values)
                case let .builtin(kind, name): value = try callBuiltin(kind, name: name, values)
                case let .console(newline, hasArgument): value = try console(newline, hasArgument, values)
                case .stdlibInit: value = .unit
                }
                if let result { write(result, value) }
                if let thrownResult { registers[thrownResult.rawValue] = .int(0) }
            default:
                throw InterpreterBail(reason: "instruction \(instruction)")
            }
        }
        return .unit
    }

    private func constant(_ value: KIRExprKind, params: [SymbolID: IValue]) throws -> IValue {
        switch value {
        case let .intLiteral(v), let .longLiteral(v): return .int(v)
        case let .charLiteral(c): return .int(Int64(c))
        case let .boolLiteral(b): return .int(b ? 1 : 0)
        case let .stringLiteral(s): return .string(interner.resolve(s))
        case .unit: return .unit
        case .null: return .null
        case let .symbolRef(symbol):
            if let parameter = params[symbol] { return parameter }
            throw InterpreterBail(reason: "unresolved symbol reference")
        default: throw InterpreterBail(reason: "constant \(value)")
        }
    }

    private func console(_ newline: Bool, _ hasArgument: Bool, _ args: [IValue]) throws -> IValue {
        var text = ""
        if hasArgument {
            guard args.count == 1, case let .string(s) = args[0] else {
                throw InterpreterBail(reason: "console argument is not a string")
            }
            text = s
        }
        output += newline ? text + "\n" : text
        return .unit
    }

    private func callBuiltin(_ kind: InterpreterCalleeKind, name: String, _ args: [IValue]) throws -> IValue {
        func int(_ index: Int) throws -> Int64 {
            guard index < args.count, case let .int(v) = args[index] else {
                throw InterpreterBail(reason: "\(name): expected integer operand")
            }
            return v
        }
        func flag(_ condition: Bool) -> IValue { .int(condition ? 1 : 0) }
        func compare(_ comparison: InterpreterComparison, peerFlag: Int64 = 0) throws -> IValue {
            let lhs = args[0].equalityOperand
            let rhs = args[1].equalityOperand
            let input = InterpreterEqualityInput(
                comparison: comparison.rawValue,
                lhsKind: lhs.kind,
                rhsKind: rhs.kind,
                lhsBits: lhs.bits,
                rhsBits: rhs.bits,
                peerFlag: UInt64(bitPattern: peerFlag)
            )
            guard let result = LeanParser.bindings?.scalars.interpreterEquality.call(input),
                  let outcome = InterpreterComparisonOutcome(rawValue: result.outcome)
            else {
                throw InterpreterBail(reason: "\(name): Lean equality unavailable")
            }
            switch outcome {
            case .unequal: return flag(false)
            case .equal: return flag(true)
            case .expectedInteger: throw InterpreterBail(reason: "\(name): expected integer operand")
            case .hostEquality: return flag(args[0] == args[1])
            case .hostInequality: return flag(args[0] != args[1])
            }
        }

        func evaluateInteger(
            _ operation: LeanParser.IntegerOperation,
            width: LeanParser.IntegerWidth = .int64,
            unary: Bool = false
        ) throws -> IValue {
            let lhs = try int(0)
            let rhs = unary ? 0 : try int(1)
            do {
                return .int(try LeanParser.evaluateFixedWidthInteger(
                    width: width, operation: operation, lhs: lhs, rhs: rhs
                ))
            } catch {
                switch error {
                case .divisionByZero: throw InterpreterBail(reason: "division by zero")
                case .unavailable: throw InterpreterBail(reason: "\(name): Lean integer arithmetic unavailable")
                }
            }
        }

        switch kind {
        case .builtinIdentity:
            guard args.count == 1 else { throw InterpreterBail(reason: "\(name): arity") }
            return args[0]
        case .builtinSignedNarrow: return try evaluateInteger(.signedNarrow, width: .int32, unary: true)
        case .builtinUnsignedNarrow: return try evaluateInteger(.unsignedNarrow, width: .int32, unary: true)
        case .builtinAdd: return try evaluateInteger(.add)
        case .builtinSubtract: return try evaluateInteger(.subtract)
        case .builtinMultiply: return try evaluateInteger(.multiply)
        case .builtinDivide: return try evaluateInteger(.divide)
        case .builtinRemainder: return try evaluateInteger(.remainder)
        case .builtinEqual:
            guard args.count == 2 else { throw InterpreterBail(reason: "\(name): arity") }
            return flag(args[0] == args[1])
        case .builtinNotEqual:
            guard args.count == 2 else { throw InterpreterBail(reason: "\(name): arity") }
            return flag(args[0] != args[1])
        case .builtinBoxedDoubleEqual, .builtinBoxedFloatEqual:
            guard args.count >= 2 else { throw InterpreterBail(reason: "\(name): expected integer operand") }
            return try compare(kind == .builtinBoxedDoubleEqual ? .boxedDouble : .boxedFloat)
        case .builtinNullableBoxedDoubleEqual, .builtinNullableBoxedFloatEqual:
            guard args.count == 2 else { throw InterpreterBail(reason: "\(name): arity") }
            return try compare(kind == .builtinNullableBoxedDoubleEqual ? .nullableBoxedDouble : .nullableBoxedFloat)
        case .builtinNullablePrimitiveEqual, .builtinNullablePrimitiveNotEqual:
            guard args.count == 3, case let .int(peerFlag) = args[2] else {
                throw InterpreterBail(reason: "\(name): arity")
            }
            let comparison: InterpreterComparison = kind == .builtinNullablePrimitiveEqual
                ? .nullablePrimitiveEqual : .nullablePrimitiveNotEqual
            return try compare(comparison, peerFlag: peerFlag)
        case .builtinLess: return flag(try int(0) < int(1))
        case .builtinLessEqual: return flag(try int(0) <= int(1))
        case .builtinGreater: return flag(try int(0) > int(1))
        case .builtinGreaterEqual: return flag(try int(0) >= int(1))
        case .builtinAnd: return flag(try int(0) != 0 && int(1) != 0)
        case .builtinOr: return flag(try int(0) != 0 || int(1) != 0)
        case .builtinNot: return flag(try int(0) == 0)
        case .builtinBitwiseAnd: return try evaluateInteger(.bitwiseAnd)
        case .builtinBitwiseOr: return try evaluateInteger(.bitwiseOr)
        case .builtinBitwiseXor: return try evaluateInteger(.bitwiseXor)
        case .builtinShiftLeft: return try evaluateInteger(.shl, width: .int32)
        case .builtinShiftRight: return try evaluateInteger(.narrowedShr, width: .int32)
        case .builtinStringConcat:
            guard args.count == 2, case let .string(l) = args[0], case let .string(r) = args[1] else {
                throw InterpreterBail(reason: "string concat of non-string operands")
            }
            return .string(l + r)
        case .builtinAnyToString:
            guard args.count == 2, case let .int(tag) = args[1] else {
                throw InterpreterBail(reason: "kk_any_to_string: arity")
            }
            if args[0] == .null { return .string("null") }
            if args[0] == .unit { return .string("kotlin.Unit") }
            if case let .string(s) = args[0], tag == 3 { return .string(s) }
            if args[0] == .null { return .string("null") }
            guard case let .int(v) = args[0] else { throw InterpreterBail(reason: "kk_any_to_string: operand") }
            // Floating-point/ULong tags are decoded before the null check
            // natively and need their own formatting; only Int/Boolean/Long
            // here (Long shares the Int rendering inside the `.int` domain).
            guard tag == 1 || tag == 2 || tag == 8 || tag == 14 else { throw InterpreterBail(reason: "kk_any_to_string tag \(tag)") }
            return .string(tag == 2 ? (v != 0 ? "true" : "false") : String(v))
        case .builtinPrint, .builtinPrintln:
            guard args.count == 1, case let .string(s) = args[0] else {
                throw InterpreterBail(reason: "\(name): argument is not a string")
            }
            output += kind == .builtinPrintln ? s + "\n" : s
            return .unit
        case .builtinZero:
            return .int(0)
        case .unsupported, .user, .stdlibInit, .print, .printString, .println, .printlnString:
            throw InterpreterBail(reason: "unsupported builtin \(name)")
        }
    }
}
