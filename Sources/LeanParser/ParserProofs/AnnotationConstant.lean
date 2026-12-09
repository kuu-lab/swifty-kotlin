set_option warningAsError true

namespace ParserProofs.AnnotationConstant

inductive SymbolKind where
  | other | field | constructor | classType | interface | object | enumClass
  | annotationClass | typeAlias
  deriving DecidableEq

inductive Node where
  | invalid
  | folded
  | nameRef (symbol owner : SymbolKind)
  | callableRef (classMember : Bool) (receiver : SymbolKind)
  | call (symbol owner callee calleeOwner : SymbolKind)
      (kotlinTopLevel arrayFactoryName : Bool) (argumentCount : Nat)

def isEnumField (symbol owner : SymbolKind) : Bool :=
  symbol == .field && owner == .enumClass

def isClassLiteralReceiver : SymbolKind → Bool
  | .classType | .interface | .object | .enumClass | .annotationClass | .typeAlias => true
  | _ => false

private def allArguments [Monad m] (test : Nat → m Bool) (index : Nat) : Nat → m Bool
  | 0 => pure true
  | count + 1 => do
    if ← test index then allArguments test (index + 1) count
    else pure false

def visit [Monad m] (readNode : UInt32 → m Node) (readArgument : UInt32 → Nat → m UInt32)
    (id : UInt32) : Nat → m Bool
  | 0 => pure false
  | fuel + 1 => do
    match ← readNode id with
    | .invalid => return false
    | .folded => return true
    | .nameRef symbol owner => return isEnumField symbol owner
    | .callableRef classMember receiver => return classMember && isClassLiteralReceiver receiver
    | .call symbol owner callee calleeOwner kotlinTopLevel arrayFactoryName argumentCount =>
      if argumentCount == 0 && isEnumField symbol owner then return true
      let isArrayFactory := kotlinTopLevel && arrayFactoryName
      let isAnnotationConstructor := callee == .constructor && calleeOwner == .annotationClass
      if isArrayFactory || isAnnotationConstructor then
        allArguments (fun index => do
          let argument ← readArgument id index
          visit readNode readArgument argument fuel) 0 argumentCount
      else return false

def isConstant [Monad m] (readNode : UInt32 → m Node) (readArgument : UInt32 → Nat → m UInt32)
    (root : UInt32) : m Bool :=
  visit readNode readArgument root 64

theorem visit_exhausted [Monad m] (readNode : UInt32 → m Node)
    (readArgument : UInt32 → Nat → m UInt32) (id : UInt32) :
    visit readNode readArgument id 0 = pure false := rfl

end ParserProofs.AnnotationConstant
