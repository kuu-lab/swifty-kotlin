import klibpropertylink.Counter
import klibpropertylink.offset
import klibpropertylink.preview
import klibpropertylink.topLevel

fun main() {
    val counter = Counter()
    println(topLevel)
    println(counter.member)
    println(5.offset)
    topLevel = 7
    counter.member = 8
    println(topLevel)
    println(counter.member)
    println(5.offset)
    5.offset = 12
    println(topLevel)
    println(6.preview)
    5.offset = 9
    println(topLevel)
    println(5.offset)
    println(counter.member)
}
