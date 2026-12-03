import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

enum LeanParser {
    struct Library: @unchecked Sendable { let handle: UnsafeMutableRawPointer }
    static let library = Library(handle: dlopen(CommandLine.arguments[1], RTLD_NOW | RTLD_LOCAL)!)
    static func featureSymbol<T>(_ name: String, as type: T.Type) -> T? {
        dlsym(library.handle, name).map { unsafeBitCast($0, to: type) }
    }
    #if LEGACY
    typealias Pool = @convention(c) (UInt16, UInt16, UInt8) -> UInt32
    static let place = featureSymbol("kswiftk_lean_parser_jvm_constant_pool_place", as: Pool.self)!
    static func placeJVMConstant(occupied: UInt16, existing: UInt16, tag: UInt8) -> UInt32? {
        place(occupied, existing, tag)
    }
    #else
    struct Bindings { let scalars: LeanScalarBindings }
    static let bindings = LeanScalarBindings(resolve: { dlsym(library.handle, $0) }).map(Bindings.init)
    #endif
}

func boxing(_ n: Int) -> UInt32 {
    let result = LeanBoxingDecisionPlanner.decisions(
        sourceCategory: n / 2048, sourcePrimitive: n >> 7 & 15,
        targetIsPrimitiveNonNull: n & 1 != 0, targetPrimitive: n >> 3 & 15,
        targetIsPrimitiveNullable: n & 2 != 0, targetIsNonNullStringStruct: n & 4 != 0
    )
    return (result.unbox ? 1 : 0) + (result.boxForCopy ? 2 : 0)
}

struct PoolInput {
    let occupied: UInt16
    let existing: UInt16?
    let tag: UInt8
}

func placement(_ row: PoolInput) -> UInt32 {
    switch LeanJVMConstantPool.place(occupied: row.occupied, existing: row.existing, tag: row.tag)! {
    case .full: return 0
    case let .reuse(index): return UInt32(index)
    case let .insert(index, wide): return UInt32(index) | (wide ? 2 : 1) << 16
    }
}

func threadNanoseconds() -> UInt64 {
    var stamp = timespec()
    precondition(clock_gettime(CLOCK_THREAD_CPUTIME_ID, &stamp) == 0)
    return UInt64(stamp.tv_sec) * 1_000_000_000 + UInt64(stamp.tv_nsec)
}

func measure<T>(_ label: String, sample: [T], rounds: Int, call: (T) -> UInt32) {
    let expected = sample.reduce(0) { $0 + UInt64(call($1)) } * UInt64(rounds)
    var cpu = [Double]()
    var wall = [Double]()
    for iteration in 0..<12 {
        var checksum: UInt64 = 0
        let start = DispatchTime.now().uptimeNanoseconds
        let cpuStart = threadNanoseconds()
        for _ in 0..<rounds {
            for row in sample { checksum += UInt64(call(row)) }
        }
        let perRow = Double(sample.count * rounds)
        let cpuTime = Double(threadNanoseconds() - cpuStart) / perRow
        let wallTime = Double(DispatchTime.now().uptimeNanoseconds - start) / perRow
        precondition(checksum == expected)
        if iteration > 0 {
            cpu.append(cpuTime)
            wall.append(wallTime)
        }
    }
    print(String(format: "%@ CPU %.2f ns, wall %.2f ns", label, cpu.sorted()[5], wall.sorted()[5]))
}

let initialize = LeanParser.featureSymbol("kswiftk_lean_parser_init", as: (@convention(c) () -> Int32).self)!
precondition(initialize() == 1)
#if LEGACY
precondition(LeanParser.boxingDecision(input: [0, 0, 0, 0, 0, 0]) != nil)
#else
let transport = LeanParser.wordTransport!
#endif
var output = Data()
@MainActor func append(_ value: UInt32) {
    withUnsafeBytes(of: value.littleEndian) { output.append(contentsOf: $0) }
}
for n in 0..<12288 {
    let value = boxing(n)
    #if !LEGACY
    let raw = try transport.call(BoxingDecisionInput(
        sourceCategory: UInt64(n / 2048), sourcePrimitive: UInt64(n >> 7 & 15),
        targetIsPrimitiveNonNull: n & 1 != 0, targetPrimitive: UInt64(n >> 3 & 15),
        targetIsPrimitiveNullable: n & 2 != 0, targetIsNonNullStringStruct: n & 4 != 0
    ))
    precondition(value == (raw.unbox ? 1 : 0) + (raw.boxForCopy ? 2 : 0))
    #endif
    append(value)
}
var pools = [PoolInput]()
for occupied: UInt16 in [0, 1, 2, 1000, 65531, 65532, 65533, 65534, 65535] {
    for existing: UInt16? in [nil, 1, occupied, UInt16.max] {
        for tag in UInt8.min...UInt8.max {
            let row = PoolInput(occupied: occupied, existing: existing, tag: tag)
            pools.append(row)
            append(placement(row))
        }
    }
}
for occupied in UInt16.min...UInt16.max {
    for (existing, tag): (UInt16?, UInt8) in [(nil, 1), (nil, 5), (occupied, 6)] {
        append(placement(PoolInput(occupied: occupied, existing: existing, tag: tag)))
    }
}
try output.write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
measure("boxing", sample: (0..<256).map { $0 * 12287 / 255 }, rounds: 128, call: boxing)
measure("pool", sample: (0..<256).map { pools[$0 * (pools.count - 1) / 255] }, rounds: 2048, call: placement)
