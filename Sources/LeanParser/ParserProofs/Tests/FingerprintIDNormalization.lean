import ParserProofs.FingerprintIDNormalization

namespace ParserProofs.Tests.FingerprintIDNormalization

open ParserProofs.FingerprintIDNormalization

example : normalize [7, 9, 7] [] = ⟨[⟨false,0,true⟩, ⟨false,1,true⟩, ⟨false,0,false⟩], []⟩ := by native_decide
example : normalize [5] [5] = ⟨[⟨false,0,true⟩], [⟨0,true⟩]⟩ := by native_decide
example : normalize [4294967295, 3, 4294967295, 3] [] =
    ⟨[⟨true,0,false⟩, ⟨false,0,true⟩, ⟨true,0,false⟩, ⟨false,0,false⟩], []⟩ := by native_decide
example : normalize [] [2, 4, 2] = ⟨[], [⟨0,true⟩, ⟨1,true⟩, ⟨0,false⟩]⟩ := by native_decide

end ParserProofs.Tests.FingerprintIDNormalization
