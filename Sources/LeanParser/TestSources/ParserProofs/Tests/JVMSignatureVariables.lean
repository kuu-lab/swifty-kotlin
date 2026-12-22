import ParserProofs.JVMMetadata
import ParserProofs.Runtime.JVMSignatureVariables

namespace ParserProofs.Runtime.JVMSignatureVariables

#guard run ⟨"(TT;I)TR;".toUTF8, 2⟩ == ⟨true, #[0, 2, 3, 2, 7, 8]⟩
#guard run ⟨"([[TT;Lx<Ly<TT;>;>;)V".toUTF8, 2⟩ == ⟨true, #[]⟩
#guard !(run ⟨"<T:La;>(TT;)TT;".toUTF8, 1⟩).valid
#guard !(run ⟨"(TX)V".toUTF8, 1⟩).valid
#guard !(run ⟨"(Lx<TT;)V".toUTF8, 1⟩).valid
#guard !(run ⟨"(I)V".toUTF8, 0⟩).valid
#guard !(run ⟨"()V".toUTF8, 1⟩).valid
#guard !(run ⟨"()[".toUTF8, 0⟩).valid

end ParserProofs.Runtime.JVMSignatureVariables

namespace ParserProofs.Tests.JVMMetadataStrings

open ParserProofs.JVMMetadataStrings

example : resolve #[
    utf16 "ignored", utf16 "ignored", utf16 "fallback", utf16 "tail"
  ] [
    { literal := some "xL雪@☃;z".toUTF8, predefined := some 8, substring := some (1, 6),
      replacement := some (64, 36), operation := 2 },
    { predefined := some 8 }, { predefined := some 999 }
  ] = some #[⟨utf16 "雪$☃", true⟩, ⟨utf16 "kotlin/Int", false⟩,
    ⟨utf16 "fallback", false⟩, ⟨utf16 "tail", false⟩] := by native_decide

end ParserProofs.Tests.JVMMetadataStrings
