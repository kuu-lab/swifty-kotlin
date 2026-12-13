import ParserProofs.Runtime.TypeDisplay

namespace ParserProofs.Tests.TypeDisplay

open ParserProofs.TypeDisplay
open ParserProofs.Runtime.TypeDisplay (render)

#guard functionName .reflection .nullable #["kotlin.String", "kotlin.Int"] true
    (some "kotlin.Long") #["out kotlin.String", "*"] "kotlin.Unit!" ==
  "(context(kotlin.String, kotlin.Int) suspend kotlin.Long.(out kotlin.String, *) -> kotlin.Unit!)?"

#guard functionName .diagnostic .platform #[] false none #[] "Unit" == "() -> Unit!"

#guard render #[3, 1, 0, 8, 0, 0, 0, 0,
    2, 1, 1, 6, 0, 0, 0, 0, 9, 1, 0, 0, 1, 0, 0, 0,
    10, 1, 0, 0, 0, 0, 0, 0, 4, 1, 2, 0, 3, 0, 0, 0,
    2, 1, 2, 3, 0, 0, 0, 0, 6, 1, 0, 0, 2, 0, 0, 0]
    "例.ListStringAny".toUTF8 == some "例.List<in kotlin.String?, *> & kotlin.Any"

#guard (render #[8, 1, 0, 0, 1, 0, 0, 0] "".toUTF8).isNone
#guard (render #[3, 1, 0, 4, 0, 0, 0, 0] "例".toUTF8).isNone

end ParserProofs.Tests.TypeDisplay
