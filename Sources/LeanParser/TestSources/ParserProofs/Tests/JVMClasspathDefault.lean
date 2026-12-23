import ParserProofs.Runtime.JVMDefaultMethodPlanningRuntime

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
private def suspendExtension : ScanInput :=
  ⟨"fBoxLjava/lang/String;JLkotlin/coroutines/Continuation;Ljava/lang/Object;".toUTF8,
    1, 3, ("Ljava/lang/String;JLkotlin/coroutines/Continuation;".toUTF8).size.toUInt64,
    3, 1, 1, true, true, false, true⟩
#guard (run suspendExtension).signature ==
  "f$default(Ljava/lang/String;JLkotlin/coroutines/Continuation;ILjava/lang/Object;)Ljava/lang/Object;".toUTF8.data.map UInt8.toUInt64
#guard (run { suspendExtension with isStatic := false }).signature.isEmpty
#guard (run { suspendExtension with valueCount := 2 }).signature.isEmpty
#guard (run { suspendExtension with parameterSize := suspendExtension.parameterSize - 1 }).signature.isEmpty
#guard (JVMClasspathDefaultMatch.run ⟨⟨#[0,1,1, 1,0,1, 1,1,0, 1,1,1, 1,1,1]⟩⟩).indexPlusOne == 4

end ParserProofs.Runtime.JVMClasspathDefault
