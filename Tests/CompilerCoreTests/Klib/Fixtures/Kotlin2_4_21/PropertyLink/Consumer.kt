import klibpropertylink.Counter
import klibpropertylink.offset
import klibpropertylink.preview
import klibpropertylink.topLevel

private fun expect(actual: Int, expected: Int) {
    if (actual != expected) {
        val failure: Int? = null
        failure!!
    }
}

fun main() {
    val counter = Counter()
    expect(topLevel, 11)
    expect(counter.member, 22)
    expect(5.offset, 16)
    topLevel = 7
    counter.member = 8
    expect(topLevel, 15)
    expect(counter.member, 26)
    expect(5.offset, 20)
    5.offset = 12
    expect(topLevel, 15)
    expect(6.preview, 9)
    5.offset = 9
    expect(topLevel, 9)
    expect(5.offset, 14)
    expect(counter.member, 26)
}
