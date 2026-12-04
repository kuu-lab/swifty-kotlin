set_option warningAsError true

namespace ParserProofs.JVMClassfileAccess

def utf8 (text : String) : List UInt8 := text.toUTF8.data.toList

def prefixed (bytes pre : List UInt8) : Bool := bytes.take pre.length == pre
def suffixed (bytes suffix : List UInt8) : Bool :=
  bytes.length >= suffix.length && bytes.drop (bytes.length - suffix.length) == suffix

structure AccessFacts where
  access : Nat
  hasKotlinMetadata : Bool
  hasMetroAnnotation : Bool
  owner : List UInt8
  name : List UInt8
  descriptor : List UInt8

def isDefaultArgumentMethod (facts : AccessFacts) : Bool :=
  facts.access &&& 0x1009 == 0x1009 && suffixed facts.name (utf8 "$default")

def isSyntheticConstructor (facts : AccessFacts) : Bool :=
  facts.hasKotlinMetadata && facts.access &&& 0x1001 == 0x1001 && facts.name == utf8 "<init>" &&
    suffixed facts.descriptor (utf8 "Lkotlin/jvm/internal/DefaultConstructorMarker;)V")

def isValueAdapter (facts : AccessFacts) : Bool :=
  facts.hasKotlinMetadata && [utf8 "box-impl", utf8 "unbox-impl", utf8 "constructor-impl"].contains facts.name

def isReifiedGlanceAction (facts : AccessFacts) : Bool :=
  facts.hasKotlinMetadata && facts.owner == utf8 "androidx/glance/action/StartActivityActionKt" &&
    facts.name == utf8 "actionStartActivity" &&
    facts.descriptor == utf8 "(Landroidx/glance/action/ActionParameters;)Landroidx/glance/action/Action;"

def isReifiedWorkBuilder (facts : AccessFacts) : Bool :=
  facts.hasKotlinMetadata && facts.owner == utf8 "androidx/work/OneTimeWorkRequestKt" &&
    facts.name == utf8 "OneTimeWorkRequestBuilder" &&
    facts.descriptor == utf8 "()Landroidx/work/OneTimeWorkRequest$Builder;"

def isReifiedContextService (facts : AccessFacts) : Bool :=
  facts.hasKotlinMetadata && facts.access &&& 0x1009 == 0x1009 &&
    facts.owner == utf8 "androidx/core/content/ContextKt" && facts.name == utf8 "getSystemService" &&
    facts.descriptor == utf8 "(Landroid/content/Context;)Ljava/lang/Object;"

def isReifiedActivityViewModel (facts : AccessFacts) : Bool :=
  facts.hasKotlinMetadata && facts.access &&& 0x1009 == 0x1009 &&
    facts.owner == utf8 "androidx/activity/ActivityViewModelLazyKt" && facts.name == utf8 "viewModels" &&
    facts.descriptor == utf8 "(Landroidx/activity/ComponentActivity;Lkotlin/jvm/functions/Function0;)Lkotlin/Lazy;"

def isReifiedHiltViewModel (facts : AccessFacts) : Bool :=
  facts.hasKotlinMetadata && facts.access &&& 0x1009 == 0x1009 &&
    facts.owner == utf8 "androidx/hilt/navigation/compose/HiltViewModelKt" && facts.name == utf8 "hiltViewModel" &&
    facts.descriptor == utf8 "(Landroidx/lifecycle/ViewModelStoreOwner;Landroidx/compose/runtime/Composer;II)Landroidx/lifecycle/ViewModel;"

def isKotlinMetadataSynthetic (facts : AccessFacts) : Bool :=
  facts.hasKotlinMetadata && facts.access &&& 0x1000 != 0 && facts.access &&& 0x0040 == 0 &&
    !isDefaultArgumentMethod facts && !isValueAdapter facts && !isSyntheticConstructor facts &&
    !isReifiedGlanceAction facts && !isReifiedWorkBuilder facts

def isMetroAccessorWith (facts : AccessFacts) (providesAnnotation : Bool) : Bool :=
  facts.hasMetroAnnotation &&
    (((providesAnnotation || facts.name == utf8 "<init>") && facts.access &&& 0x0002 != 0) ||
      (facts.access &&& 0x1009 == 0x1009 && prefixed facts.name (utf8 "access$")))

def isPackageConstructor (facts : AccessFacts) : Bool :=
  facts.name == utf8 "<init>" && facts.access &&& 0x0007 == 0

def isPackagePrivate (facts : AccessFacts) : Bool :=
  !facts.hasKotlinMetadata && facts.access &&& 0x0007 == 0

def includeWith (facts : AccessFacts) (providesAnnotation : Bool) : Bool :=
  (isMetroAccessorWith facts providesAnnotation ||
    ((facts.access &&& 0x0005 != 0 || isPackageConstructor facts || isPackagePrivate facts) &&
      (facts.access &&& 0x1040 == 0 || facts.access &&& 0x0040 != 0 || facts.hasKotlinMetadata ||
        isDefaultArgumentMethod facts || isValueAdapter facts || isSyntheticConstructor facts ||
        isReifiedGlanceAction facts || isReifiedWorkBuilder facts || isReifiedContextService facts ||
        isReifiedActivityViewModel facts || isReifiedHiltViewModel facts))) &&
    facts.name != utf8 "<clinit>"

def bit (condition : Bool) (position : Nat) : Nat := if condition then 2 ^ position else 0

def decisionBits (facts : AccessFacts) : Nat :=
  bit (isDefaultArgumentMethod facts) 0 +
  bit (isSyntheticConstructor facts) 1 +
  bit (isValueAdapter facts) 2 +
  bit (isReifiedGlanceAction facts) 3 +
  bit (isReifiedWorkBuilder facts) 4 +
  bit (isReifiedContextService facts) 5 +
  bit (isReifiedActivityViewModel facts) 6 +
  bit (isReifiedHiltViewModel facts) 7 +
  bit (isKotlinMetadataSynthetic facts) 8 +
  bit (isMetroAccessorWith facts false) 9 +
  bit (isMetroAccessorWith facts true) 10 +
  bit (isPackageConstructor facts) 11 +
  bit (isPackagePrivate facts) 12 +
  bit (includeWith facts false) 13 +
  bit (includeWith facts true) 14

def facts (access : Nat) (kotlin metro : Bool) (owner name descriptor : String) : AccessFacts :=
  ⟨access, kotlin, metro, utf8 owner, utf8 name, utf8 descriptor⟩

theorem visibility_and_package_rules :
    includeWith (facts 0x0001 false false "x/C" "m" "()V") false = true ∧
    includeWith (facts 0x0004 false false "x/C" "m" "()V") false = true ∧
    includeWith (facts 0x0000 false false "x/C" "m" "()V") false = true ∧
    includeWith (facts 0x0002 false false "x/C" "m" "()V") false = false ∧
    includeWith (facts 0x0000 true false "x/C" "<init>" "()V") false = true := by native_decide

theorem synthetic_bridge_and_metadata_rules :
    includeWith (facts 0x1001 false false "x/C" "m" "()V") false = false ∧
    includeWith (facts 0x1001 true false "x/C" "m" "()V") false = true ∧
    includeWith (facts 0x1041 false false "x/C" "m" "()V") false = true ∧
    isKotlinMetadataSynthetic (facts 0x1001 true false "x/C" "m" "()V") = true ∧
    isKotlinMetadataSynthetic (facts 0x1041 true false "x/C" "m" "()V") = false := by native_decide

theorem default_constructor_and_value_adapter_exceptions :
    isDefaultArgumentMethod (facts 0x1009 true false "x/C" "m$default" "()V") = true ∧
    isSyntheticConstructor (facts 0x1001 true false "x/C" "<init>" "(Lkotlin/jvm/internal/DefaultConstructorMarker;)V") = true ∧
    isValueAdapter (facts 0x1009 true false "x/C" "box-impl" "()V") = true ∧
    isKotlinMetadataSynthetic (facts 0x1009 true false "x/C" "m$default" "()V") = false := by native_decide

theorem reified_helper_exceptions :
    isReifiedContextService (facts 0x1009 true false "androidx/core/content/ContextKt" "getSystemService" "(Landroid/content/Context;)Ljava/lang/Object;") = true ∧
    isReifiedActivityViewModel (facts 0x1009 true false "androidx/activity/ActivityViewModelLazyKt" "viewModels" "(Landroidx/activity/ComponentActivity;Lkotlin/jvm/functions/Function0;)Lkotlin/Lazy;") = true ∧
    isReifiedHiltViewModel (facts 0x1009 true false "androidx/hilt/navigation/compose/HiltViewModelKt" "hiltViewModel" "(Landroidx/lifecycle/ViewModelStoreOwner;Landroidx/compose/runtime/Composer;II)Landroidx/lifecycle/ViewModel;") = true := by native_decide

theorem metro_access_rules :
    isMetroAccessorWith (facts 0x1009 false true "x/C" "access$get" "()V") false = true ∧
    includeWith (facts 0x0002 false true "x/C" "<init>" "()V") true = true ∧
    includeWith (facts 0x0001 false false "x/C" "<clinit>" "()V") false = false := by native_decide

end ParserProofs.JVMClassfileAccess
