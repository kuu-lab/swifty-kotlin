enum LeanWordError: Error { case rejected }

protocol LeanWordRequest {
    associatedtype Result
    static var key: UInt64 { get }
    static var inputWidth: Int { get }
    static var outputWidth: Int { get }
    func encode(into words: UnsafeMutableBufferPointer<UInt64>, at start: Int)
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int) -> Result
}

struct LeanWordTransport: Sendable {
    typealias Entry = @convention(c) (UnsafePointer<UInt64>?, Int, UnsafeMutablePointer<UInt64>?, Int) -> UInt64
    let invoke: Entry

    private func withBuffers<R: LeanWordRequest, T>(
        _ type: R.Type, count: Int, encode: (UnsafeMutableBufferPointer<UInt64>) -> Void,
        decode: (UnsafeBufferPointer<UInt64>) -> T
    ) throws -> T {
        try withUnsafeTemporaryAllocation(of: UInt64.self, capacity: 1 + count * R.inputWidth) { input in
            try withUnsafeTemporaryAllocation(of: UInt64.self, capacity: count * R.outputWidth) { output in
                input[0] = R.key
                encode(input)
                guard invoke(input.baseAddress, input.count, output.baseAddress, output.count) == output.count
                else { throw LeanWordError.rejected }
                return decode(UnsafeBufferPointer(output))
            }
        }
    }

    func call<R: LeanWordRequest>(_ row: R) throws -> R.Result {
        try withBuffers(R.self, count: 1, encode: { row.encode(into: $0, at: 1) },
                        decode: { R.decode($0, at: 0) })
    }

    func call<R: LeanWordRequest>(_ rows: [R]) throws -> [R.Result] {
        try withBuffers(R.self, count: rows.count, encode: { input in
            for (index, row) in rows.enumerated() {
                row.encode(into: input, at: 1 + index * R.inputWidth)
            }
        }, decode: { output in
            rows.indices.map { R.decode(output, at: $0 * R.outputWidth) }
        })
    }
}

extension LeanParser {
    static let wordTransport = featureSymbol("kswiftk_typed_invoke", as: LeanWordTransport.Entry.self)
        .map(LeanWordTransport.init)
}
