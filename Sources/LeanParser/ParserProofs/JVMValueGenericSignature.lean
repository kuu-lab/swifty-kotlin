import ParserProofs.SignatureClassRefs

namespace ParserProofs.JVMValueGenericSignature

abbrev Bytes := List UInt8

structure Carrier where
  underlying : Bytes
  input : Bytes
  parameters : List Bytes

structure LogicalType where
  descriptor : Bytes
  carrier : Option Carrier := none

private def utf8 (text : String) : Bytes := text.toUTF8.toList

private def isProjection (b : UInt8) : Bool := b == '+'.toUInt8 || b == '-'.toUInt8
private def isPrefix (b : UInt8) : Bool := b == '['.toUInt8 || isProjection b

private def takeReference (state : ScanState) (reversed : Bytes) : Bytes → Option (Bytes × Bytes)
  | [] => none
  | b :: rest =>
    if b == semiB && state.depth == 0 then
      some ((b :: reversed).reverse, rest)
    else
      takeReference (scanStep state b) (b :: reversed) rest

private def takeType (bytes : Bytes) : Option (Bytes × Bytes) := do
  let (markers, rest) := bytes.span isPrefix
  match rest with
  | [] => none
  | b :: tail =>
    if b == lB || b == tB then
      let mode := if b == lB then ScanMode.inClass else ScanMode.inTypeVar
      let (reference, remaining) ← takeReference ⟨mode, 0, [], [[]], []⟩ [b] tail
      return (markers ++ reference, remaining)
    else if b == gtB || b == ')'.toUInt8 then
      none
    else
      return (markers ++ [b], tail)

private def takeTypes (terminator : UInt8) (bytes : Bytes) :
    Nat → List Bytes → Option (List Bytes × Bytes)
  | 0, _ => none
  | fuel + 1, reversed => do
    match bytes with
    | [] => none
    | b :: rest =>
      if b == terminator then
        some (reversed.reverse, rest)
      else
        let (ty, remaining) ← takeType bytes
        takeTypes terminator remaining fuel (ty :: reversed)

private def arguments (bytes : Bytes) : Option (List Bytes) := do
  match bytes.dropWhile (· != ltB) with
  | [] => some []
  | _ :: rest =>
    let (args, _) ← takeTypes gtB rest (rest.length + 1) []
    return args

private def argumentValue (bytes : Bytes) : Bytes :=
  let value := if bytes.head?.any isProjection then bytes.drop 1 else bytes
  if value == utf8 "*" then utf8 "Ljava/lang/Object;" else value

private def substitute (bindings : List (Bytes × Bytes)) (field : Bytes) :
    Nat → Option Bytes
  | 0 => none
  | fuel + 1 => do
    let (markers, rest) := field.span isPrefix
    if rest.head? == some tB then
      let replacement := (bindings.find? (·.1 == rest)).map Prod.snd
      return markers ++ replacement.getD rest
    let (head, group) := rest.span (· != ltB)
    match group with
    | [] => some field
    | _ :: tail =>
      let (args, suffix) ← takeTypes gtB tail (tail.length + 1) []
      let mapped ← args.mapM (fun arg => substitute bindings arg fuel)
      let suffix ← substitute bindings suffix fuel
      return markers ++ head ++ (ltB :: mapped.flatten) ++ (gtB :: suffix)

private def suppressFinalCovariance (bytes : Bytes) : Option Bytes := do
  let signature ← String.fromUTF8? (ByteArray.mk bytes.toArray)
  let names := ["String", "Integer", "Long", "Float", "Double", "Boolean", "Byte", "Short", "Character"]
  let result := names.foldl (fun text name =>
    let descriptor := "Ljava/lang/" ++ name ++ ";"
    text.replace ("+" ++ descriptor) descriptor) signature
  return utf8 result

private def usable (carrier : Carrier) : Bool :=
  !(carrier.underlying.head?.any (fun b => b == tB || b == '['.toUInt8))

private def adaptType (source : Bytes) (logical : LogicalType) (physical : Bytes)
    (isInput : Bool) : Option Bytes := do
  if logical.descriptor == physical then return source
  let some carrier := logical.carrier.filter usable | return physical
  let template := if isInput then carrier.input else carrier.underlying
  let args ← arguments source
  let bindings := (carrier.parameters.zip args).reverse.map fun (name, arg) =>
    (tB :: name ++ [semiB], argumentValue arg)
  let adapted ← if bindings.isEmpty then some template else substitute bindings template (template.length + 1)
  suppressFinalCovariance adapted

def adapt (signature : Bytes) (logicalParameters : List LogicalType) (logicalResult : LogicalType)
    (physicalParameters : List Bytes) (physicalResult : Bytes) (receiverOffset : Nat)
    (owner : Option Carrier) : Option Bytes := do
  let (formals, method) := signature.span (· != '('.toUInt8)
  let _ :: rest := method | none
  let (parameters, result) ← takeTypes ')'.toUInt8 rest (rest.length + 1) []
  if parameters.length != logicalParameters.length ||
      physicalParameters.length != parameters.length + receiverOffset then
    none
  else
    let receivers := physicalParameters.take receiverOffset
    let receivers :=
      if receiverOffset == 1 then
        (owner.filter usable).map (fun carrier => [carrier.input]) |>.getD receivers
      else receivers
    let positions := (parameters.zip logicalParameters).zip (physicalParameters.drop receiverOffset)
    let adapted ← positions.mapM fun ((source, logical), physical) => adaptType source logical physical true
    let output ← adaptType result logicalResult physicalResult false
    return formals ++ utf8 "(" ++ (receivers ++ adapted).flatten ++ utf8 ")" ++ output

theorem unchangedDescriptor (field : Bytes) (logical : LogicalType) (isInput : Bool) :
    adaptType field logical logical.descriptor isInput = some field := by
  simp [adaptType]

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

end ParserProofs.JVMValueGenericSignature
