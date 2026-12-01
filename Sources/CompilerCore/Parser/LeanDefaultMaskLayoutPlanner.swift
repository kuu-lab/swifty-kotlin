import Foundation

enum LeanDefaultMaskLayoutPlanner {
    static func layout(paramCount: Int, indices: Int) -> (wordCount: Int, positions: [(word: Int, bit: Int)])? {
        guard let output = LeanParser.defaultMaskLayout(paramCount: paramCount, layoutCount: indices),
              output.count == 1 + indices * 2
        else { return nil }
        var positions: [(word: Int, bit: Int)] = []
        for index in 0 ..< indices {
            positions.append((word: Int(output[1 + index * 2]), bit: Int(output[2 + index * 2])))
        }
        return (wordCount: Int(output[0]), positions: positions)
    }

    static func fallbackLayout(paramCount: Int, indices: Int) -> (wordCount: Int, positions: [(word: Int, bit: Int)]) {
        (wordCount: (paramCount + 31) / 32, positions: (0 ..< indices).map { (word: $0 / 32, bit: $0 % 32) })
    }

    static func authoritativeLayout(paramCount: Int, indices: Int) -> (wordCount: Int, positions: [(word: Int, bit: Int)]) {
        layout(paramCount: paramCount, indices: indices) ?? fallbackLayout(paramCount: paramCount, indices: indices)
    }

    static func wordCount(paramCount: Int) -> Int {
        authoritativeLayout(paramCount: paramCount, indices: 0).wordCount
    }
}
