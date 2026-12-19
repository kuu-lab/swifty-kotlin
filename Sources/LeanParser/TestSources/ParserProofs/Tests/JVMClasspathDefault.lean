import ParserProofs.Runtime.JVMClasspathDefault

namespace ParserProofs.Runtime.JVMClasspathDefault

private def member : ScanInput := ⟨"fBoxIJV".toUTF8, 1, 3, 2, 2, 1, 1, false, false, false, true⟩
#guard (run member).signature == "f$default(LBox;IJILjava/lang/Object;)V".toUTF8.data.map UInt8.toUInt64
#guard (run { member with isStatic := true }).signature ==
  "f$default(IJILjava/lang/Object;)V".toUTF8.data.map UInt8.toUInt64
#guard (run { member with isSuspend := true }).signature.isEmpty
#guard (run { member with hasContext := true }).signature.isEmpty
#guard (run { member with hasDefault := false }).signature.isEmpty
#guard (run { member with leadingCount := 0 }).signature.isEmpty
#guard (run { member with parameterSize := 20 }).signature.isEmpty
#guard (JVMClasspathDefaultMatch.run ⟨⟨#[0,1,1, 1,0,1, 1,1,0, 1,1,1, 1,1,1]⟩⟩).indexPlusOne == 4

end ParserProofs.Runtime.JVMClasspathDefault
