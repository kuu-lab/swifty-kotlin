import Foundation

enum LeanInterfaceMethodSelectionPlanner {
    static func selection(presenceMatrix rows: [[Bool]], ownerCount: Int) -> [Int?]? {
        let keyCount = rows.count
        var input: [UInt64] = [UInt64(keyCount), UInt64(ownerCount)]
        for row in rows {
            for present in row {
                input.append(present ? 1 : 0)
            }
        }
        guard let output = LeanParser.interfaceMethodSelection(input, keyCount: keyCount),
              output.count == keyCount
        else { return nil }
        return output.map { $0 == UInt64.max ? nil : Int($0) }
    }

    static func fallbackSelection(presenceMatrix rows: [[Bool]], ownerCount: Int) -> [Int?] {
        rows.map { row in
            row.firstIndex(of: true)
        }
    }

    static func authoritativeSelection(presenceMatrix rows: [[Bool]], ownerCount: Int) -> [Int?] {
        selection(presenceMatrix: rows, ownerCount: ownerCount) ?? fallbackSelection(presenceMatrix: rows, ownerCount: ownerCount)
    }
}
