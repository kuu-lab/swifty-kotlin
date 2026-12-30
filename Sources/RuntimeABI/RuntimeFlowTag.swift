/// Numeric wire tags passed to the existing checked Flow runtime operation.
public enum RuntimeFlowTag: Int64 {
    case emit = 0
    case map = 1
    case filter = 2
    case take = 3
    case onEach = 4
    case distinctUntilChanged = 5
    case catchHandler = 6
    case retry = 7
    case retryWhen = 8
    // KUU-1351: tags 9/10 (onErrorReturn/onErrorResume) and 19 (delayEach)
    // backed Flow operators that do not exist in kotlinx-coroutines; the
    // values stay retired so no lowering emits them.
    case transform = 11
    case takeWhile = 12
    case dropWhile = 13
    case buffer = 14
    case conflate = 15
    case flowOn = 16
    case debounce = 17
    case sample = 18
    case onCompletion = 20
}
