import kotlin.reflect.typeOf

private class CapturedTokenBox<T>
private inline fun <reified U> matchesCapturedStringArgument(): Boolean =
    typeOf<U>().arguments.single().type == typeOf<String>()
private fun <T> invokeCapturedTokenLambda(block: () -> T): T = block()
private inline fun <reified T> throughCapturedTokenLambda(): Boolean =
    invokeCapturedTokenLambda { matchesCapturedStringArgument<CapturedTokenBox<T>>() }

fun main() {
    println("[reified_token_through_lambda] ${throughCapturedTokenLambda<String>()}:${throughCapturedTokenLambda<Int>()}")
}
