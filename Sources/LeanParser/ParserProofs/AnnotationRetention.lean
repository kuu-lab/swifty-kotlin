namespace ParserProofs.AnnotationRetention

abbrev Spelling := List UInt32

structure EntryImport where
  visibleName : Spelling
  path : List Spelling

inductive Kind where
  | runtime
  | source
  | binary
  deriving DecidableEq, Repr

structure Decision where
  kind : Kind
  prefixLength : Nat
  replacement : Option String
  deriving DecidableEq, Repr

private def spelling (text : String) : Spelling :=
  text.toList.map Char.val

private def equalsSign : UInt32 := '='.val
private def dot : UInt32 := '.'.val

private def trim (value : Spelling) : Spelling :=
  let whitespace := fun scalar => scalar &&& 0x400000 != 0
  ((value.dropWhile whitespace).reverse.dropWhile whitespace).reverse

private def enclosed : Spelling → Nat → Bool
  | [], depth => depth == 1
  | char :: rest, depth =>
    let next :=
      if char == '('.val then depth + 1
      else if char == ')'.val then depth - 1
      else depth
    next != 0 && enclosed rest next

private def unwrap : Nat → Spelling → Spelling
  | fuel + 1, first :: rest =>
    if first != '('.val then first :: rest else
      match rest.reverse with
      | last :: innerReversed =>
        let inner := innerReversed.reverse
        if last == ')'.val && enclosed inner 1 then unwrap fuel (trim inner)
        else first :: rest
      | [] => [first]
  | _, value => value

private def argumentValue (argument : Spelling) : Spelling :=
  let nonempty := argument.dropWhile (· == equalsSign)
  let (first, suffix) := nonempty.span (· != equalsSign)
  let value :=
    match first, suffix with
    | [], _ => argument
    | _, _ :: next :: rest => next :: rest
    | _, _ => first
  unwrap value.length (trim value)

private def knownKind (entry : Spelling) : Option Kind :=
  if entry == spelling "SOURCE" then some .source
  else if entry == spelling "BINARY" then some .binary
  else if entry == spelling "RUNTIME" then some .runtime
  else none

private def findEntry (value : Spelling) : List EntryImport → Option Spelling
  | [] => none
  | entryImport :: rest =>
    match entryImport.path with
    | [pkg, annotation, enumName, entry] =>
      if entryImport.visibleName == value && pkg == spelling "kotlin" &&
          annotation == spelling "annotation" && enumName == spelling "AnnotationRetention" then
        some entry
      else findEntry value rest
    | _ => findEntry value rest

private def canonicalEntry (value : Spelling) (imports : List EntryImport) : Option String := do
  if value.contains dot then none else
    let entry ← findEntry value imports
    if entry == value then none else
      let kind ← knownKind entry
      let name := match kind with
        | .runtime => "RUNTIME"
        | .source => "SOURCE"
        | .binary => "BINARY"
      some ("kotlin.annotation.AnnotationRetention." ++ name)

def decide (argument : Spelling) (imports : List EntryImport) : Decision :=
  let value := argumentValue argument
  let lastPart := ((value.reverse.dropWhile (· == dot)).takeWhile (· != dot)).reverse
  let (name, suffix) := argument.span (· != equalsSign)
  ⟨(knownKind lastPart).getD .runtime, if suffix.isEmpty then 0 else name.length + 1,
    canonicalEntry value imports⟩

end ParserProofs.AnnotationRetention
