package struct LeanBatchManifestJob: Equatable {
    package let stdout: String
    package let stderr: String
    package let exitCode: String
    package let arguments: [String]

    package static func parse(_ text: String) -> [Self] {
        requireLeanResult(LeanParser.batchManifestJobs(text))
    }
}

extension LeanParser {
    static func batchManifestJobs(_ text: String) -> [LeanBatchManifestJob]? {
        let source = Array(text.utf8)
        // Only single-byte graphemes can be delimiters. Preserve the original byte offsets.
        var graphemes: [UInt8] = []
        graphemes.reserveCapacity(source.count)
        for character in text {
            let bytes = character.utf8
            if bytes.count == 1, let byte = bytes.first {
                graphemes.append(byte)
            } else {
                graphemes.append(contentsOf: repeatElement(0, count: bytes.count))
            }
        }
        // A job with t tabs needs 2t + 3 output words and has at least three tabs.
        let capacity = graphemes.lazy.filter { $0 == 0x09 }.count * 3
        guard let result = runScan(BatchManifestInput(graphemes: graphemes), capacityBoost: capacity) else {
            return nil
        }

        var words = result.words[...]
        func readField() -> String? {
            guard let start = words.popFirst(), let end = words.popFirst(),
                  start <= end, end <= UInt64(source.count)
            else { return nil }
            return String(decoding: source[Int(start) ..< Int(end)], as: UTF8.self)
        }

        var jobs: [LeanBatchManifestJob] = []
        while let count = words.popFirst() {
            guard let stdout = readField(), let stderr = readField(), let exitCode = readField(),
                  count <= UInt64(words.count / 2)
            else { return nil }
            var arguments: [String] = []
            arguments.reserveCapacity(Int(count))
            for _ in 0 ..< Int(count) {
                guard let argument = readField() else { return nil }
                arguments.append(argument)
            }
            jobs.append(.init(stdout: stdout, stderr: stderr, exitCode: exitCode, arguments: arguments))
        }
        return jobs
    }
}
