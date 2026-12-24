package kotlin.collections

public fun <T> Array<T>.reverse() {
    var left = 0
    var right = this.size - 1
    while (left < right) {
        val element = this[left]
        this[left] = this[right]
        this[right] = element
        left += 1
        right -= 1
    }
}
