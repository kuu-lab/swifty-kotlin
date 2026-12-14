import ParserProofs.SyntheticSymbolScheme

namespace ParserProofs.Tests.SyntheticSymbolScheme

open ParserProofs.SyntheticSymbolScheme

example : roundTrip kindReceiver 0 0 := by decide
example : roundTrip 8 0 maxOriginalRawValue := by decide
example : roundTrip 3 1 1000000 := by decide
example : roundTrip kindReceiver 1 overflowBandBase := by decide
example : encode 1 0 0 != encode 2 0 0 := by decide
example : decode 0 10000 = [0] := by decide

end ParserProofs.Tests.SyntheticSymbolScheme
