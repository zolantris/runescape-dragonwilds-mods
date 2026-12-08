#pragma once
#include "CoreMinimal.h"
#include "Components/ActorComponent.h"
#include "GameFramework/Actor.h"
#include "DominionDamageStubTypes.generated.h"

// Minimal opaque stubs for Dominion types referenced as pointers / TSubclassOf by the damage interfaces.
// None of these are cooked into the mod .pak; they only allow UnrealHeaderTool & UnrealEditor to
// compile Blueprints referencing /Script/Dominion damage functions.

UCLASS(Blueprintable)
class DOMINION_API UFloatAttribute : public UObject { GENERATED_BODY() };

UCLASS(Blueprintable)
class DOMINION_API UEquipment : public UObject { GENERATED_BODY() };

UCLASS(Blueprintable, EditInlineNew)
class DOMINION_API UDominionShape : public UObject { GENERATED_BODY() };

UCLASS(Blueprintable, EditInlineNew)
class DOMINION_API UDominionGameplayEffectData : public UObject { GENERATED_BODY() };

UCLASS(Blueprintable, ClassGroup=Custom)
class DOMINION_API UDominionGameplayEffectsComponent : public UActorComponent { GENERATED_BODY() };

UCLASS(Blueprintable)
class DOMINION_API USkillData : public UObject { GENERATED_BODY() };

UCLASS(Blueprintable)
class DOMINION_API UDamageModifier : public UObject { GENERATED_BODY() };

UCLASS(Blueprintable, EditInlineNew)
class DOMINION_API UFatalDamageEventBase : public UObject { GENERATED_BODY() };

UCLASS(Blueprintable, ClassGroup=Custom)
class DOMINION_API UHitPointsComponent : public UActorComponent { GENERATED_BODY() };

UCLASS(Blueprintable, ClassGroup=Custom)
class DOMINION_API UHitReactionsComponent : public UActorComponent { GENERATED_BODY() };

UCLASS(Blueprintable, ClassGroup=Custom)
class DOMINION_API UGameplayTagsComponent : public UActorComponent { GENERATED_BODY() };

UCLASS(Blueprintable)
class DOMINION_API UFloatiesModifier : public UObject { GENERATED_BODY() };

UCLASS(Blueprintable)
class DOMINION_API AFloatiesManager : public AActor { GENERATED_BODY() };

UCLASS(Blueprintable, EditInlineNew)
class DOMINION_API UFloatingDamageWidget : public UObject { GENERATED_BODY() };

UCLASS(Blueprintable, EditInlineNew)
class DOMINION_API UFloatingTextWidget : public UObject { GENERATED_BODY() };
