@file:Suppress("UNCHECKED_CAST")

package kotlin

import kotlin.internal.KsSymbolName

@KsSymbolName("kk_runtime_result_is_success")
private external fun __kkRuntimeResultIsSuccess(result: Any?): Boolean

@KsSymbolName("kk_runtime_result_value_or_null")
private external fun <T> __kkRuntimeResultValueOrNull(result: Result<T>): T?

@KsSymbolName("kk_runtime_result_exception_or_null")
private external fun __kkRuntimeResultExceptionOrNull(result: Any?): Throwable?

@KsSymbolName("kk_runtime_result_get_or_throw")
private external fun <T> __kkRuntimeResultGetOrThrow(result: Result<T>): T

public class Result<out T> {
    @KsSymbolName("kk_runtime_result_success")
    @PublishedApi
    internal constructor(value: Any?)

    public val isSuccess: Boolean
        get() = __kkRuntimeResultIsSuccess(this)

    public val isFailure: Boolean
        get() = !isSuccess

    public fun getOrNull(): T? =
        __kkRuntimeResultValueOrNull(this)

    public fun getOrThrow(): T =
        __kkRuntimeResultGetOrThrow(this)

    public fun exceptionOrNull(): Throwable? =
        __kkRuntimeResultExceptionOrNull(this)

    override fun equals(other: Any?): Boolean {
        if (this === other) return true
        val otherResult = other as? Result<*> ?: return false
        val success = isSuccess
        if (success != otherResult.isSuccess) return false
        return if (success) {
            getOrNull() == otherResult.getOrNull()
        } else {
            exceptionOrNull() == otherResult.exceptionOrNull()
        }
    }

    override fun hashCode(): Int =
        if (isSuccess) getOrNull()?.hashCode() ?: 0
        else exceptionOrNull()?.hashCode() ?: 0

    public companion object {}
}

public inline fun <R, T> Result<T>.fold(onSuccess: (value: T) -> R, onFailure: (exception: Throwable) -> R): R {
    val exception = this.exceptionOrNull()
    return if (exception == null) onSuccess(this.getOrThrow()) else onFailure(exception)
}

public inline fun <R, T : R> Result<T>.getOrElse(onFailure: (exception: Throwable) -> R): R {
    val exception = this.exceptionOrNull()
    return if (exception == null) this.getOrThrow() else onFailure(exception)
}

@Suppress("UNCHECKED_CAST")
public inline fun <R, T> Result<T>.map(transform: (value: T) -> R): Result<R> =
    if (this.isSuccess) Result.success(transform(this.getOrThrow())) else this as Result<R>

@Suppress("UNCHECKED_CAST")
public inline fun <R, T> Result<T>.mapCatching(transform: (value: T) -> R): Result<R> =
    if (this.isSuccess) runCatching { transform(this.getOrThrow()) } else this as Result<R>

public inline fun <R, T : R> Result<T>.recover(transform: (exception: Throwable) -> R): Result<R> {
    val exception = this.exceptionOrNull()
    return if (exception == null) this else Result.success(transform(exception))
}

public inline fun <R, T : R> Result<T>.recoverCatching(transform: (exception: Throwable) -> R): Result<R> {
    val exception = this.exceptionOrNull()
    return if (exception == null) this else runCatching { transform(exception) }
}

public inline fun <R, T : R> Result<T>.getOrDefault(defaultValue: R): R =
    if (isSuccess) getOrThrow() else defaultValue

public inline fun <T> Result.Companion.success(value: T): Result<T> =
    Result<T>(value)

public inline fun <T> Result.Companion.failure(exception: Throwable): Result<T> =
    __kkRuntimeResultRunCatching<T> { throw exception }

public inline fun <T> Result<T>.onSuccess(action: (value: T) -> Unit): Result<T> {
    if (this.isSuccess) action(this.getOrThrow())
    return this
}

public inline fun <T> Result<T>.onFailure(action: (exception: Throwable) -> Unit): Result<T> {
    val exception = this.exceptionOrNull()
    if (exception != null) action(exception)
    return this
}
