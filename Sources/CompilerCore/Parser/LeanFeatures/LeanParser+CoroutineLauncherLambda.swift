import Foundation

extension LeanParser {
    static func coroutineLauncherLambdaMarks(
        _ rows: [CoroutineLauncherLambdaInput]
    ) -> [CoroutineLauncherLambdaResult]? {
        runWordBatch(rows)
    }
}
