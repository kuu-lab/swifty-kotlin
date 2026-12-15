namespace ParserProofs.ObjectOwnerPosition

inductive OwnerKind where
  | file | function | classDecl | enumDecl | interfaceDecl
  | objectDecl | companionObject | enumEntry | annotationClass
  deriving DecidableEq

def isLocalSite (owner : OwnerKind) (isLocalOwner : Bool) : Bool :=
  match owner with
  | .file => false
  | .function | .enumEntry => true
  | _ => isLocalOwner

def allowsCompanion (owner : OwnerKind) (isLocalOwner : Bool) : Bool :=
  match owner with
  | .classDecl | .enumDecl | .interfaceDecl | .annotationClass => !isLocalOwner
  | _ => false

def rejectsObject (owner : OwnerKind) (isLocalOwner isCompanion : Bool) : Bool :=
  if isCompanion then !allowsCompanion owner isLocalOwner else isLocalSite owner isLocalOwner

theorem enum_entry_rejects_either_object (isLocalOwner isCompanion : Bool) :
    rejectsObject .enumEntry isLocalOwner isCompanion = true := by
  cases isCompanion <;> rfl

theorem function_rejects_either_object (isLocalOwner isCompanion : Bool) :
    rejectsObject .function isLocalOwner isCompanion = true := by
  cases isCompanion <;> rfl

theorem file_accepts_only_named_objects (isLocalOwner isCompanion : Bool) :
    rejectsObject .file isLocalOwner isCompanion = isCompanion := by
  cases isCompanion <;> rfl

theorem local_nominal_rejects_either_object (owner : OwnerKind) (isCompanion : Bool)
    (notFile : owner ≠ .file) : rejectsObject owner true isCompanion = true := by
  cases owner <;> cases isCompanion <;> simp_all [rejectsObject, allowsCompanion, isLocalSite]

theorem nonlocal_annotation_accepts_either_object (isCompanion : Bool) :
    rejectsObject .annotationClass false isCompanion = false := by
  cases isCompanion <;> rfl

end ParserProofs.ObjectOwnerPosition
