namespace ParserProofs.KlibCallableSignature

inductive TypeSource (Index : Type) where
  | indexed (index : Index)
  | ownerSelf
  deriving DecidableEq

structure Callable (Index : Type) where
  isConstructor : Bool
  isSuspend : Bool
  hasDispatchReceiver : Bool
  extensionReceiver : Option Index
  declaredReturn : Index
  contextParameters : Array Index
  valueParameters : Array (Index × Option Index)

def receiverSource (callable : Callable Index) : Option (TypeSource Index) :=
  match callable.extensionReceiver with
  | some index => some (.indexed index)
  | none =>
    if callable.hasDispatchReceiver || callable.isConstructor then some .ownerSelf else none

def returnSource (callable : Callable Index) : TypeSource Index :=
  if callable.isConstructor then .ownerSelf else .indexed callable.declaredReturn

def valueSource (parameter : Index × Option Index) : TypeSource Index :=
  .indexed (parameter.2.getD parameter.1)

def render (isSuspend : Bool) (receiver : Option String) (context values : Array String)
    (result : String) : String := Id.run do
  let mut text := (if isSuspend then "SF" else "F") ++ toString values.size ++ "<"
  if !context.isEmpty then
    text := text ++ "C" ++ toString context.size ++ "<" ++ String.intercalate "," context.toList ++ ">,"
  if let some receiver := receiver then
    text := text ++ "R" ++ receiver ++ ","
  for value in values do
    text := text ++ value ++ ","
  return text ++ result ++ ">"

def materialize [Monad m] (callable : Callable Index)
    (resolve : TypeSource Index → m (Option String)) : m (Option String) := do
  let receiver ← match receiverSource callable with
    | some source => resolve source
    | none => pure none
  let some result ← resolve (returnSource callable) | return none
  let mut context := #[]
  for index in callable.contextParameters do
    if let some text ← resolve (.indexed index) then
      context := context.push text
  if context.size != callable.contextParameters.size then return none
  let mut values := #[]
  for parameter in callable.valueParameters do
    let some text ← resolve (valueSource parameter) | return none
    values := values.push text
  return some (render callable.isSuspend receiver context values result)

theorem extensionReceiverTakesPriority (callable : Callable Index) (index : Index)
    (present : callable.extensionReceiver = some index) :
    receiverSource callable = some (.indexed index) := by
  simp [receiverSource, present]

theorem constructorReturnsOwnerSelf (callable : Callable Index)
    (constructor : callable.isConstructor = true) : returnSource callable = .ownerSelf := by
  simp [returnSource, constructor]

theorem varargUsesElementType (declared element : Index) :
    valueSource (declared, some element) = .indexed element := rfl

example : render true (some "Lfixtures.Owner<T0>;") #["C", "F0<U>"] #["Q<I>"] "U" =
    "SF1<C2<C,F0<U>>,RLfixtures.Owner<T0>;,Q<I>,U>" := by decide

end ParserProofs.KlibCallableSignature
