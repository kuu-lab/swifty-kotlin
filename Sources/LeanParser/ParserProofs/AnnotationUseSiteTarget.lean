namespace ParserProofs.AnnotationUseSiteTarget

inductive Category where
  | classLike
  | function
  | property
  | typeAlias
  | enumEntry

inductive Target where
  | property
  | field
  | delegate
  | get
  | set
  | receiver
  | unsupported

inductive Site where
  | property
  | field
  | delegate
  | getter
  | setter
  | extensionReceiver

def resolve : Category → Target → Option Site
  | .property, .property => some .property
  | .property, .field => some .field
  | .property, .delegate => some .delegate
  | .property, .get => some .getter
  | .property, .set => some .setter
  | .function, .receiver => some .extensionReceiver
  | _, _ => none

/-- Declaration-level routing. Storage, receiver presence and @Target checks use Sema data. -/
inductive AppliesTo : Category → Target → Site → Prop where
  | property : AppliesTo .property .property .property
  | field : AppliesTo .property .field .field
  | delegate : AppliesTo .property .delegate .delegate
  | getter : AppliesTo .property .get .getter
  | setter : AppliesTo .property .set .setter
  | receiver : AppliesTo .function .receiver .extensionReceiver

theorem resolves_iff_applies (category : Category) (target : Target) (site : Site) :
    resolve category target = some site ↔ AppliesTo category target site := by
  constructor
  · intro resolved
    cases category <;> cases target <;> simp [resolve] at resolved <;> subst site <;> constructor
  · intro applies
    cases applies <;> rfl

theorem rejects_iff_no_site (category : Category) (target : Target) :
    resolve category target = none ↔ ¬ ∃ site, AppliesTo category target site := by
  constructor
  · intro rejected ⟨site, applies⟩
    have resolved := (resolves_iff_applies category target site).mpr applies
    simp [rejected] at resolved
  · intro noSite
    cases resolved : resolve category target with
    | none => rfl
    | some site => exact (noSite ⟨site, (resolves_iff_applies category target site).mp resolved⟩).elim

end ParserProofs.AnnotationUseSiteTarget
