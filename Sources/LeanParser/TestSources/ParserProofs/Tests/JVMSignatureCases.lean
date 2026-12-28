import ParserProofs.MethodDescriptor
import ParserProofs.Runtime.JVMAnnotationToSignature
import ParserProofs.JVMMetadataPlans
import ParserProofs.JVMGenericSignaturePlans
import ParserProofs.Runtime.JVMGenericSignatureRuntime
import ParserProofs.CompactMetadataWire
import ParserProofs.Runtime.MetadataConstValue

section

/- Original module: JVMMethodDescriptorCases. -/

namespace ParserProofs.Tests.MethodDescriptor

open ParserProofs.MethodDescriptor

example : ends "(I[[Lpkg/C$Inner;)V".toUTF8 = #[2, 17, 19] := by decide +kernel
example : ends "()V".toUTF8 = #[3] := by decide +kernel
example : ends "(Lpkg/C)V".toUTF8 = #[] := by decide +kernel
example : ends "()[V".toUTF8 = #[] := by decide +kernel
example : ends "(V)I".toUTF8 = #[] := by decide +kernel
example : ends "()VI".toUTF8 = #[] := by decide +kernel

end ParserProofs.Tests.MethodDescriptor

namespace ParserProofs.Tests.JVMLoweredConstructor

open ParserProofs.JVMLoweredConstructor

example : visibility 4 = some true := by decide
example : visibility 6 = some false := by decide
example : visibility 8 = none := by decide
example : (plan "(IJ)V".toUTF8 ⟨#[0, 2]⟩ 2).map (·.defaults) = some #[0, 1] := by decide +kernel
example : (plan "(I)V".toUTF8 ⟨#[0]⟩ 1).isNone := by decide +kernel
example : (plan "(I)I".toUTF8 ⟨#[2]⟩ 1).isNone := by decide +kernel
example : (plan "(I)V".toUTF8 ⟨#[2, 0]⟩ 2).isNone := by decide +kernel
example : (plan "(I)V".toUTF8 ⟨#[2]⟩ 0).isNone := by decide +kernel
example : (plan "(ILkotlin/jvm/internal/DefaultConstructorMarker;)V".toUTF8 ⟨#[0]⟩ 1).map
    (fun result => (result.descriptorPrefix, result.defaults)) = some (2, #[0]) := by decide +kernel

end ParserProofs.Tests.JVMLoweredConstructor

end

section

/- Original module: JVMPropertySignature. -/

namespace ParserProofs.Runtime.JVMPropertySignature

theorem field_precedence (input : Input) :
    let candidates := [
      (input.hasDelegateField != 0, FieldSource.delegateField),
      (input.hasBackingField != 0, FieldSource.backingField),
      (input.hasRelocatedField != 0, FieldSource.relocatedField),
      (input.isConst != 0, FieldSource.constant)]
    selectField input = ((candidates.find? Prod.fst).map Prod.snd).getD .none := by
  by_cases delegateField : input.hasDelegateField = 0 <;>
    by_cases backingField : input.hasBackingField = 0 <;>
    by_cases relocatedField : input.hasRelocatedField = 0 <;>
    by_cases isConst : input.isConst = 0 <;>
    simp [selectField, delegateField, backingField, relocatedField, isConst]

theorem getter_iff (input : Input) :
    (run input).emitGetter = 1 ↔ input.isConst = 0 ∧ input.hasGetter ≠ 0 := by
  simp [run]

end ParserProofs.Runtime.JVMPropertySignature

end

section

/- Original module: JVMSignatureVariables. -/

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

end

section

/- Original module: JVMValueGenericSignature. -/

namespace ParserProofs.JVMValueGenericSignature.Tests

open ParserProofs.JVMValueGenericSignature

private def utf8 (text : String) : Bytes := text.toUTF8.toList

private def listCarrier : Carrier :=
  ⟨utf8 "Ljava/util/List<TT;>;", utf8 "Ljava/util/List<+TT;>;", [utf8 "T"]⟩

private def listType : LogicalType := ⟨utf8 "LBox;", some listCarrier⟩
private def listDescriptor := utf8 "Ljava/util/List;"

example : adapt (utf8 "<X:Ljava/lang/Object;>(LBox<+Ljava/lang/String;>;TX;)LBox<*>;")
    [listType, ⟨utf8 "Ljava/lang/Object;", none⟩] listType
    [listDescriptor, listDescriptor, utf8 "Ljava/lang/Object;"] listDescriptor 1 (some listCarrier) =
    some (utf8 "<X:Ljava/lang/Object;>(Ljava/util/List<+TT;>;Ljava/util/List<Ljava/lang/String;>;TX;)Ljava/util/List<Ljava/lang/Object;>;") := by native_decide

example : adapt (utf8 "(LBox<-[Ljava/util/List<TR;>;>;)V") [listType] ⟨utf8 "V", none⟩
    [listDescriptor] (utf8 "V") 0 none =
    some (utf8 "(Ljava/util/List<+[Ljava/util/List<TR;>;>;)V") := by native_decide

example : adapt (utf8 "()V") [listType] ⟨utf8 "V", none⟩ [] (utf8 "V") 0 none = none := by native_decide

private def wordText (text : String) : Array UInt64 :=
  #[UInt64.ofNat text.toUTF8.size] ++ (text.toUTF8.toList.map UInt8.toUInt64).toArray

private def duplicateBindingWords (signature name : String) : Array UInt64 :=
  #[0] ++ wordText signature ++ #[1] ++ wordText "LBox;" ++ #[1] ++
    wordText "Ljava/util/List<TT;>;" ++ wordText "Ljava/util/List<TT;>;" ++
    #[2] ++ wordText name ++ wordText name ++ wordText "V" ++ #[0,1] ++
    wordText "Ljava/util/List;" ++ wordText "V" ++ #[0]

private def adaptWords (words : Array UInt64) (limit : UInt64) : Bool × Nat × Array UInt64 :=
  let result := ParserProofs.Runtime.JVMValueGenericSignature.run ⟨words, limit⟩
  (result.valid, result.count, result.output)

private def expectedWire (text : String) : Bool × Nat × Array UInt64 :=
  (true, text.toUTF8.size, (text.toUTF8.toList.map UInt8.toUInt64).toArray)

private def duplicateInput := duplicateBindingWords "(LBox<Ljava/lang/Integer;Ljava/lang/String;>;)V" "T"
private def duplicateExpected := "(Ljava/util/List<Ljava/lang/String;>;)V"

#guard adaptWords duplicateInput 200 == expectedWire duplicateExpected
#guard adaptWords duplicateInput 0 == (true, duplicateExpected.toUTF8.size, #[])
#guard adaptWords (duplicateBindingWords "(LBox<Ljava/lang/String;+Ljava/lang/Long;>;)V" "T") 200 ==
  expectedWire "(Ljava/util/List<Ljava/lang/Long;>;)V"
#guard adaptWords (duplicateBindingWords "(LBox<Ljava/lang/Integer;>;)V" "T") 200 ==
  expectedWire "(Ljava/util/List<Ljava/lang/Integer;>;)V"
#guard adaptWords (duplicateBindingWords "(LBox<Ljava/lang/Integer;Ljava/lang/String;Ljava/lang/Long;>;)V" "T") 200 ==
  expectedWire duplicateExpected
#guard adaptWords (duplicateBindingWords "(LBox<Ljava/lang/Integer;Ljava/lang/String;>;)V" "U") 200 ==
  expectedWire "(Ljava/util/List<TT;>;)V"
#guard adaptWords (duplicateBindingWords "(LBox;)V" "T") 200 ==
  expectedWire "(Ljava/util/List<TT;>;)V"
#guard adaptWords (duplicateInput.extract 0 (duplicateInput.size - 1)) 200 == (false,0,#[])
#guard adaptWords (duplicateInput.push 0) 200 == (false,0,#[])

end ParserProofs.JVMValueGenericSignature.Tests

end

section

/- Original module: MetadataConstValue. -/

namespace ParserProofs.Tests.MetadataConstValue

open ParserProofs.MetadataConstValue

private def rejects (encoded : String) : Bool := (decode encoded.toUTF8.data.toList).isNone

theorem rejects_noncanonical_bool (payload : List UInt8) (notFalse : payload ≠ [48])
    (notTrue : payload ≠ [49]) : decode (Tag.bool.prefix ++ payload) = none := by
  apply rejects_invalid_payload
  unfold decodePayload
  split <;> simp_all

example : rejects "z:1" = true := by decide
example : rejects "i:" = true := by decide
example : rejects "l:-9223372036854775809" = true := by decide
example : rejects "ul:18446744073709551616" = true := by decide
example : rejects "c:4294967296" = true := by decide
example : rejects "s:AA=" = true := by decide
example : rejects "s:AA==AAAA" = true := by decide
example : rejects "s:/w==" = true := by decide

open ParserProofs.Runtime.MetadataConstValue in
#guard packBytes ByteArray.empty == #[]

open ParserProofs.Runtime.MetadataConstValue in
#guard packBytes ⟨#[255]⟩ == #[255]

open ParserProofs.Runtime.MetadataConstValue in
#guard packBytes ⟨#[0, 1, 2, 3, 4, 5, 6, 255]⟩ == #[0xFF06050403020100]

open ParserProofs.Runtime.MetadataConstValue in
#guard packBytes ⟨#[0, 1, 2, 3, 4, 5, 6, 255, 128]⟩ == #[0xFF06050403020100, 128]

#guard
  let result := ParserProofs.Runtime.MetadataConstEncode.run ⟨ByteArray.empty, 7, 1⟩
  result.valid && result.byteCount == 3 && result.packedBytes == #[0x313A62]

#guard
  let result := ParserProofs.Runtime.MetadataConstEncode.run ⟨ByteArray.empty, 8, 0⟩
  result.valid && result.byteCount == 2 && result.packedBytes == #[0x3A73]

#guard
  let result := ParserProofs.Runtime.MetadataConstEncode.run ⟨ByteArray.empty, 9, 0⟩
  !result.valid && result.byteCount == 0 && result.packedBytes.isEmpty

#guard
  let result := ParserProofs.Runtime.MetadataConstDecode.run ⟨"s:YWJj".toUTF8⟩
  result.valid && result.tag == 8 && result.word == 0 && result.byteCount == 3 && result.packedBytes == #[0x636261]

#guard
  let result := ParserProofs.Runtime.MetadataConstDecode.run ⟨"i:1".toUTF8⟩
  result.valid && result.tag == 0 && result.word == 1 && result.byteCount == 0 && result.packedBytes.isEmpty

#guard
  let result := ParserProofs.Runtime.MetadataConstDecode.run ⟨"b:2".toUTF8⟩
  !result.valid && result.tag == 0 && result.word == 0 && result.byteCount == 0 && result.packedBytes.isEmpty

end ParserProofs.Tests.MetadataConstValue

end
