import Foundation
import CompilerCore

enum WasmValType: UInt8 {
    case i64 = 0x7E
    case i32 = 0x7F
    case f32 = 0x7D
    case f64 = 0x7C
    case funcref = 0x70
    case externref = 0x6F
}

struct WasmFuncType: Hashable {
    var params: [WasmValType]
    var results: [WasmValType]

    static func i64Signature(_ parameterCount: Int) -> WasmFuncType {
        WasmFuncType(params: Array(repeating: .i64, count: parameterCount), results: [.i64])
    }
}

enum WasmExternalKind: UInt8 {
    case function = 0x00
    case table = 0x01
    case memory = 0x02
    case global = 0x03
}

enum WasmOpcode {
    static let unreachable: UInt8 = 0x00
    static let block: UInt8 = 0x02
    static let loop: UInt8 = 0x03
    static let `if`: UInt8 = 0x04
    static let `else`: UInt8 = 0x05
    static let end: UInt8 = 0x0B
    static let br: UInt8 = 0x0C
    static let brIf: UInt8 = 0x0D
    static let brTable: UInt8 = 0x0E
    static let `return`: UInt8 = 0x0F
    static let call: UInt8 = 0x10
    static let callIndirect: UInt8 = 0x11
    static let drop: UInt8 = 0x1A
    static let localGet: UInt8 = 0x20
    static let localSet: UInt8 = 0x21
    static let localTee: UInt8 = 0x22
    static let globalGet: UInt8 = 0x23
    static let globalSet: UInt8 = 0x24
    static let i32Load: UInt8 = 0x28
    static let i64Load: UInt8 = 0x29
    static let i32Store: UInt8 = 0x36
    static let i64Store: UInt8 = 0x37
    static let memorySize: UInt8 = 0x3F
    static let memoryGrow: UInt8 = 0x40
    static let memoryCopySubopcode: UInt64 = 10
    static let memoryFillSubopcode: UInt64 = 11
    static let i32Const: UInt8 = 0x41
    static let i64Const: UInt8 = 0x42
    static let i32Eqz: UInt8 = 0x45
    static let i32Eq: UInt8 = 0x46
    static let i32And: UInt8 = 0x71
    static let i32Or: UInt8 = 0x72
    static let i32Shl: UInt8 = 0x74
    static let i32ShrS: UInt8 = 0x75
    static let i32ShrU: UInt8 = 0x76
    static let i64Eqz: UInt8 = 0x50
    static let i64Eq: UInt8 = 0x51
    static let i64Ne: UInt8 = 0x52
    static let i64LtS: UInt8 = 0x53
    static let i64LtU: UInt8 = 0x54
    static let i64GtS: UInt8 = 0x55
    static let i64GtU: UInt8 = 0x56
    static let i64LeS: UInt8 = 0x57
    static let i64LeU: UInt8 = 0x58
    static let i64GeS: UInt8 = 0x59
    static let i64GeU: UInt8 = 0x5A
    static let i64Add: UInt8 = 0x7C
    static let i64Sub: UInt8 = 0x7D
    static let i64Mul: UInt8 = 0x7E
    static let i64DivS: UInt8 = 0x7F
    static let i64DivU: UInt8 = 0x80
    static let i64RemS: UInt8 = 0x81
    static let i64RemU: UInt8 = 0x82
    static let i64And: UInt8 = 0x83
    static let i64Or: UInt8 = 0x84
    static let i64Xor: UInt8 = 0x85
    static let i64Shl: UInt8 = 0x86
    static let i64ShrS: UInt8 = 0x87
    static let i64ShrU: UInt8 = 0x88
    static let i32Add: UInt8 = 0x6A
    static let i32Sub: UInt8 = 0x6B
    static let i32Mul: UInt8 = 0x6C
    static let i32WrapI64: UInt8 = 0xA7
    static let i64ExtendI32S: UInt8 = 0xAC
    static let i64ExtendI32U: UInt8 = 0xAD
    static let f32Eq: UInt8 = 0x5B
    static let f32Ne: UInt8 = 0x5C
    static let f32Lt: UInt8 = 0x5D
    static let f32Gt: UInt8 = 0x5E
    static let f32Le: UInt8 = 0x5F
    static let f32Ge: UInt8 = 0x60
    static let f32Trunc: UInt8 = 0x8F
    static let f32Floor: UInt8 = 0x8E
    static let f32Add: UInt8 = 0x92
    static let f32Sub: UInt8 = 0x93
    static let f32Mul: UInt8 = 0x94
    static let f32Div: UInt8 = 0x95
    static let f32Copysign: UInt8 = 0x98
    static let f64Eq: UInt8 = 0x61
    static let f64Ne: UInt8 = 0x62
    static let f64Lt: UInt8 = 0x63
    static let f64Gt: UInt8 = 0x64
    static let f64Le: UInt8 = 0x65
    static let f64Ge: UInt8 = 0x66
    static let f64Trunc: UInt8 = 0x9D
    static let f64Nearest: UInt8 = 0x9E
    static let f64Ceil: UInt8 = 0x9B
    static let f64Floor: UInt8 = 0x9C
    static let f64Sqrt: UInt8 = 0x9F
    static let f64Add: UInt8 = 0xA0
    static let f64Sub: UInt8 = 0xA1
    static let f64Mul: UInt8 = 0xA2
    static let f64Div: UInt8 = 0xA3
    static let f64Copysign: UInt8 = 0xA6
    static let f32ConvertI32S: UInt8 = 0xB2
    static let f32ConvertI64S: UInt8 = 0xB4
    static let f32ConvertI64U: UInt8 = 0xB5
    static let f32DemoteF64: UInt8 = 0xB6
    static let f64ConvertI32S: UInt8 = 0xB7
    static let f64ConvertI64S: UInt8 = 0xB9
    static let f64ConvertI64U: UInt8 = 0xBA
    static let f64PromoteF32: UInt8 = 0xBB
    static let i32ReinterpretF32: UInt8 = 0xBC
    static let i64ReinterpretF64: UInt8 = 0xBD
    static let f32ReinterpretI32: UInt8 = 0xBE
    static let f64ReinterpretI64: UInt8 = 0xBF
    static let truncSatPrefix: UInt8 = 0xFC
    static let i32TruncSatF32S: UInt64 = 0x00
    static let i32TruncSatF64S: UInt64 = 0x02
    static let i64TruncSatF32S: UInt64 = 0x04
    static let i64TruncSatF64S: UInt64 = 0x06
    static let blockVoid: UInt8 = 0x40
}

struct WasmFunctionBody {
    var bytes: [UInt8]
    var directCallees: [Int] = []
}

struct WasmCode {
    var bytes: [UInt8] = []
    private(set) var directCallees: [Int] = []

    mutating func op(_ opcode: UInt8) { bytes.append(opcode) }
    mutating func append(_ other: WasmCode) {
        bytes.append(contentsOf: other.bytes)
        directCallees.append(contentsOf: other.directCallees)
    }

    mutating func u(_ value: UInt64) {
        bytes.append(contentsOf: wasmUnsignedLEB128(value))
    }

    mutating func s(_ value: Int64) {
        bytes.append(contentsOf: wasmSignedLEB128(value))
    }

    mutating func localGet(_ index: Int) { op(WasmOpcode.localGet); u(UInt64(index)) }
    mutating func localSet(_ index: Int) { op(WasmOpcode.localSet); u(UInt64(index)) }
    mutating func localTee(_ index: Int) { op(WasmOpcode.localTee); u(UInt64(index)) }
    mutating func globalGet(_ index: Int) { op(WasmOpcode.globalGet); u(UInt64(index)) }
    mutating func globalSet(_ index: Int) { op(WasmOpcode.globalSet); u(UInt64(index)) }
    mutating func i64Const(_ value: Int64) { op(WasmOpcode.i64Const); s(value) }
    mutating func truncSat(_ subopcode: UInt64) { op(WasmOpcode.truncSatPrefix); u(subopcode) }
    mutating func memoryCopy() {
        op(WasmOpcode.truncSatPrefix); u(WasmOpcode.memoryCopySubopcode); u(0); u(0)
    }
    mutating func i32Const(_ value: Int32) { op(WasmOpcode.i32Const); s(Int64(value)) }
    mutating func call(_ index: Int) {
        op(WasmOpcode.call)
        u(UInt64(index))
        directCallees.append(index)
    }
    mutating func callIndirect(_ typeIndex: Int) {
        op(WasmOpcode.callIndirect); u(UInt64(typeIndex)); u(0)
    }
    mutating func i64Load(offset: UInt64, align: UInt64 = 0) {
        op(WasmOpcode.i64Load); u(align); u(offset)
    }
    mutating func i64Store(offset: UInt64, align: UInt64 = 0) {
        op(WasmOpcode.i64Store); u(align); u(offset)
    }
    mutating func i32Load(offset: UInt64, align: UInt64 = 0) {
        op(WasmOpcode.i32Load); u(align); u(offset)
    }
    mutating func i64Load8S() {
        op(0x30); u(0); u(0)
    }
    mutating func i32Store(offset: UInt64 = 0, align: UInt64 = 0) {
        op(WasmOpcode.i32Store); u(align); u(offset)
    }
    mutating func i32Load8U(offset: UInt64 = 0) {
        op(0x2D); u(0); u(offset)
    }
    mutating func i32Load16U(offset: UInt64 = 0) {
        op(0x2F); u(0); u(offset)
    }
    mutating func i32Store8(offset: UInt64 = 0) {
        op(0x3A); u(0); u(offset)
    }
    mutating func br(_ depth: Int) { op(WasmOpcode.br); u(UInt64(depth)) }
    mutating func brIf(_ depth: Int) { op(WasmOpcode.brIf); u(UInt64(depth)) }
    mutating func brTable(_ depths: [Int], defaultDepth: Int) {
        op(WasmOpcode.brTable)
        u(UInt64(depths.count))
        for depth in depths {
            u(UInt64(depth))
        }
        u(UInt64(defaultDepth))
    }
    mutating func increment(_ local: Int) {
        localGet(local)
        i64Const(1)
        op(WasmOpcode.i64Add)
        localSet(local)
    }

    mutating func beginCountedLoop(index: Int, limit: Int, unsigned: Bool) {
        openBlock()
        openLoop()
        localGet(index)
        localGet(limit)
        op(unsigned ? WasmOpcode.i64GeU : WasmOpcode.i64GeS)
        brIf(1)
    }

    mutating func endCountedLoop(index: Int) {
        increment(index)
        br(0)
        end()
        end()
    }

    mutating func elementAddress(array: Int, index: Int, delta: Int64 = 0) {
        localGet(array)
        op(WasmOpcode.i32WrapI64)
        localGet(index)
        if delta != 0 {
            i64Const(delta)
            op(WasmOpcode.i64Add)
        }
        op(WasmOpcode.i32WrapI64)
        i32Const(8)
        op(WasmOpcode.i32Mul)
        op(WasmOpcode.i32Add)
    }

    /// Emit sequential element copies, retaining overlap and trapping behavior.
    mutating func copyElements(to: Int, from: Int, count: Int, index: Int) {
        i64Const(0)
        localSet(index)
        beginCountedLoop(index: index, limit: count, unsigned: false)
        elementAddress(array: to, index: index)
        elementAddress(array: from, index: index)
        i64Load(offset: 0)
        i64Store(offset: 0)
        endCountedLoop(index: index)
    }

    mutating func openBlock() { op(WasmOpcode.block); op(WasmOpcode.blockVoid) }
    mutating func openBlock(result: WasmValType) { op(WasmOpcode.block); op(result.rawValue) }
    mutating func openLoop() { op(WasmOpcode.loop); op(WasmOpcode.blockVoid) }
    mutating func i64Truthy() {
        i64Const(0)
        op(WasmOpcode.i64Ne)
    }

    mutating func returnIf(_ value: Int64) {
        openIf()
        i64Const(value)
        op(WasmOpcode.return)
        end()
    }

    /// Emit equality against a nonempty list of values in its original order.
    mutating func equalsAny(_ local: Int, _ values: [Int64]) {
        for (index, value) in values.enumerated() {
            localGet(local)
            i64Const(value)
            op(WasmOpcode.i64Eq)
            if index != 0 { op(WasmOpcode.i32Or) }
        }
    }

    mutating func openIf() { op(WasmOpcode.if); op(WasmOpcode.blockVoid) }
    mutating func openIf(result: WasmValType) { op(WasmOpcode.if); op(result.rawValue) }
    mutating func elseBranch() { op(WasmOpcode.else) }
    mutating func end() { op(WasmOpcode.end) }
    mutating func bitsToFloatingPoint(isFloat: Bool) {
        if isFloat {
            op(WasmOpcode.i32WrapI64)
            op(WasmOpcode.f32ReinterpretI32)
        } else {
            op(WasmOpcode.f64ReinterpretI64)
        }
    }
    mutating func floatingPointToBits(isFloat: Bool) {
        if isFloat {
            op(WasmOpcode.i32ReinterpretF32)
            op(WasmOpcode.i64ExtendI32U)
        } else {
            op(WasmOpcode.i64ReinterpretF64)
        }
    }
    mutating func i64ExtendFromComparison() { op(WasmOpcode.i64ExtendI32U) }
}

private func wasmUnsignedLEB128(_ value: UInt64) -> [UInt8] {
    requireLeanResult(LeanLEB128Encoder.unsigned(value))
}

private func wasmSignedLEB128(_ value: Int64) -> [UInt8] {
    requireLeanResult(LeanLEB128Encoder.signed(value))
}

final class WasmModule {
    private var types: [WasmFuncType] = []
    private var typeIndexByType: [WasmFuncType: Int] = [:]
    private var imports: [(module: String, name: String, typeIndex: Int)] = []
    private var functionEntries: [(typeIndex: Int, name: String)] = []
    private var bodyByLocalFunctionIndex: [Int: [UInt8]] = [:]
    private var directCalleesByFunction: [Int: [Int]] = [:]
    private var globals: [(mutable: Bool, initValue: Int64, name: String)] = []
    private var globalIndexByName: [String: Int] = [:]
    private var exports: [(name: String, kind: WasmExternalKind, index: Int)] = []
    private var tableFunctions: [Int] = []
    // Memoizes slots already returned by the Lean registrar; registration order
    // and first-use numbering remain decided by Lean.
    private var tableSlotCache: [Int: Int] = [:]
    private var dataSegments: [(offset: Int64, bytes: [UInt8])] = []

    var exportMemoryName: String?
    var memoryMinPages: Int = 1

    func funcTypeIndex(_ type: WasmFuncType) -> Int {
        if let existing = typeIndexByType[type] { return existing }
        let index = types.count
        types.append(type)
        typeIndexByType[type] = index
        return index
    }

    func addImportFunction(module: String, name: String, type: WasmFuncType) -> Int {
        let index = imports.count
        imports.append((module, name, funcTypeIndex(type)))
        return index
    }

    func addFunction(type: WasmFuncType, name: String) -> Int {
        let index = imports.count + functionEntries.count
        functionEntries.append((funcTypeIndex(type), name))
        return index
    }

    func setBody(_ body: WasmFunctionBody, forFunctionIndex index: Int) {
        bodyByLocalFunctionIndex[index - imports.count] = body.bytes
        directCalleesByFunction[index] = body.directCallees
    }

    func functionsReachedByDirectCalls(from roots: [Int]) -> Set<Int> {
        var reached = Set(roots)
        var pending = roots
        while let index = pending.popLast() {
            for callee in directCalleesByFunction[index] ?? [] where reached.insert(callee).inserted {
                pending.append(callee)
            }
        }
        return reached
    }

    func addGlobal(initialValue: Int64 = 0, name: String) -> Int {
        if let existing = globalIndexByName[name] { return existing }
        let index = globals.count
        globals.append((true, initialValue, name))
        globalIndexByName[name] = index
        return index
    }

    func setGlobalInitialValue(index: Int, value: Int64) {
        globals[index].initValue = value
    }

    func addExport(name: String, kind: WasmExternalKind, index: Int) {
        exports.append((name, kind, index))
    }

    func tableSlot(forFunction functionIndex: Int) -> Int {
        if let cached = tableSlotCache[functionIndex] { return cached }
        let registration = requireLeanResult(registerWasmTableSlotWithLean(
            tableFunctions: tableFunctions,
            functionIndex: functionIndex
        ))
        tableFunctions = registration.tableFunctions
        tableSlotCache[functionIndex] = registration.slot
        return registration.slot
    }

    func addDataSegment(offset: Int64, bytes: [UInt8]) {
        dataSegments.append((offset, bytes))
    }

    func encode() -> [UInt8] {
        var out: [UInt8] = [0x00, 0x61, 0x73, 0x6D, 0x01, 0x00, 0x00, 0x00]

        func writeULEB(_ value: UInt64, to sink: inout [UInt8]) {
            sink.append(contentsOf: wasmUnsignedLEB128(value))
        }

        func writeSection(_ id: UInt8, payload: [UInt8]) {
            out.append(id)
            writeULEB(UInt64(payload.count), to: &out)
            out.append(contentsOf: payload)
        }

        let typeBytes = types.map { (params: $0.params.map(\.rawValue), results: $0.results.map(\.rawValue)) }
        writeSection(1, payload: requireLeanResult(LeanWasmSectionEncoder.types(typeBytes)))

        if !imports.isEmpty {
            writeSection(2, payload: requireLeanResult(LeanWasmSectionEncoder.imports(imports)))
        }

        writeSection(3, payload: requireLeanResult(LeanWasmSectionEncoder.functions(functionEntries.map(\.typeIndex))))

        out.append(contentsOf: requireLeanResult(encodeWasmStorageSectionsWithLean(
            tableFunctionCount: tableFunctions.count,
            memoryMinPages: UInt64(memoryMinPages),
            globals: globals.map { ($0.mutable, $0.initValue) }
        )))

        let moduleSections = requireLeanResult(encodeWasmModuleSectionsWithLean(
            exports: exports.map { ($0.name, $0.kind.rawValue, $0.index) },
            memoryName: exportMemoryName,
            tableFunctions: tableFunctions
        ))
        writeSection(7, payload: moduleSections.exports)
        if let elements = moduleSections.elements {
            writeSection(9, payload: elements)
        }

        let bodies = functionEntries.indices.map { bodyByLocalFunctionIndex[$0] }
        writeSection(10, payload: requireLeanResult(encodeWasmCodeSectionWithLean(bodies)))

        let dataSection = requireLeanResult(encodeWasmDataSectionWithLean(dataSegments))
        if !dataSection.isEmpty {
            writeSection(11, payload: dataSection)
        }

        let names = imports.map(\.name) + functionEntries.map(\.name)
        writeSection(0, payload: requireLeanResult(LeanWasmSectionEncoder.functionNames(names)))

        return out
    }
}
