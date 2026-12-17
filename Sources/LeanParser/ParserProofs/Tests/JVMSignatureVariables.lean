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
