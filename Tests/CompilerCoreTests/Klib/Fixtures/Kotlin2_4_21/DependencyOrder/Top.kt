package kliborder.top

import kliborder.base.baseValue
import kliborder.middle.middleValue

val topValue = initializeTop()

private fun initializeTop(): Int {
    println("top")
    return baseValue + middleValue
}
