package enum LeanCLIArguments {
    static func encode(_ arguments: [String]) -> [UInt8] {
        var bytes: [UInt8] = []
        func appendLength(_ length: Int) {
            var littleEndian = UInt64(length).littleEndian
            withUnsafeBytes(of: &littleEndian) { bytes.append(contentsOf: $0) }
        }

        appendLength(arguments.count)
        for argument in arguments {
            let utf8 = argument.utf8
            appendLength(utf8.count)
            bytes.append(contentsOf: utf8)
        }
        return bytes
    }

    package static func shouldAppendWatchIncremental(to arguments: [String], emit: EmitMode) -> Bool {
        let result = LeanParser.runScan(WatchIncrementalInput(bytes: encode(arguments), isJVM: emit.isJVM))
        return requireLeanResult(result.flatMap { $0.valid ? $0.shouldAppend : nil })
    }
}
