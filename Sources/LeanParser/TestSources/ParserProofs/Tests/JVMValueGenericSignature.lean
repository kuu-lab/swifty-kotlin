import ParserProofs.JVMValueGenericSignature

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

end ParserProofs.JVMValueGenericSignature.Tests
