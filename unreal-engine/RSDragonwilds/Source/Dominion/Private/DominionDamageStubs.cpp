#include "Net/UnrealNetwork.h"
#include "DomId.h"
#include "DominionDataAssetNetId.h"
#include "DominionGameplayEffectHandle.h"
#include "DominionGameplayEffectHandlesArray.h"
#include "TypeDamage.h"
#include "TypeDamageArray.h"
#include "BlockOutcome.h"
#include "DominionDamageEvent.h"
#include "DominionPointDamageEvent.h"
#include "FatalDamageInfo.h"
#include "FloatiesModifierCollection.h"
#include "DamageFunctionLibrary.h"
#include "Damageable.h"
#include "DamageComponent.h"
#include "AiDamageComponent.h"
#include "DamageFloatiesSubsystem.h"
#include "DamageInflictionComponent.h"

// Struct constructors
FDomId::FDomId() : Value(0) {}
FDominionDataAssetNetId::FDominionDataAssetNetId() : NetId(0) {}
FDominionGameplayEffectHandle::FDominionGameplayEffectHandle() {}
FDominionGameplayEffectHandlesArray::FDominionGameplayEffectHandlesArray() : ArraySize(0) {}
FTypeDamage::FTypeDamage() : StatusEffect(EStatusEffectType::None), Amount(0.0f) {}
FTypeDamageArray::FTypeDamageArray() : ArraySize(0) {}

FBlockOutcome::FBlockOutcome()
	: Equipment(nullptr)
	, Result(EBlockResult::NotBlocking)
	, DamageMitigationPercentage(0.0f)
	, StaminaCost(0.0f)
	, ParryRefund(0.0f)
	, bParried(false)
	, bSpecialParry(false)
	, bPassiveBlock(false)
	, bEquipmentShouldLoseDurability(false)
	, bWasBlockableAttack(false)
{}

FDominionDamageEvent::FDominionDamageEvent()
	: Amount(0.0f)
	, AmountAbsorbedByShield(0.0f)
	, DamageClass(EDamageClass::None)
	, Instigator(nullptr)
	, Source(nullptr)
	, Directionality(EReactionDirectionality::UpToDown)
	, Force(0.0f)
	, AttackProperties(0)
	, StaminaCostMultiplier(0.0f)
	, HitReaction(nullptr)
	, DamageProperties(0)
	, AttackId(0)
	, bIsFatalHit(false)
	, Seed(0)
	, CachedDamageShouldHitReact(false)
	, ID(0)
{}

FDominionPointDamageEvent::FDominionPointDamageEvent()
	: DamageShape(nullptr)
	, DamageBlocked(0.0f)
{}

FFatalDamageInfo::FFatalDamageInfo()
	: KilledByPowerLevel(0.0f)
	, KilledByStatusEffectFlags(0)
	, bIsSet(false)
{}

FFloatiesModifierCollection::FFloatiesModifierCollection() {}

// UDamageFunctionLibrary
UDamageFunctionLibrary::UDamageFunctionLibrary() {}

bool UDamageFunctionLibrary::IsPointDamageEventCriticalHitPoint(const FDominionPointDamageEvent& DamageEvent)
{
	return false;
}

bool UDamageFunctionLibrary::IsDamageEventCriticalHitPoint(const FDominionDamageEvent& DamageEvent)
{
	return false;
}

TSubclassOf<UFloatAttribute> UDamageFunctionLibrary::GetResistanceClass(const EStatusEffectType Type)
{
	return nullptr;
}

bool UDamageFunctionLibrary::ApplyPointDamage(AActor* Target, const FDominionPointDamageEvent& PointDamageEvent)
{
	return false;
}

bool UDamageFunctionLibrary::ApplyDamage(AActor* Target, const FDominionDamageEvent& DamageEvent)
{
	return false;
}

// UDamageComponent
UDamageComponent::UDamageComponent(const FObjectInitializer& ObjectInitializer) : Super(ObjectInitializer)
{
	DefaultSkillUsedToDamageThisActor = nullptr;
	DamagedByDurabilityMultiplier = 1.0f;
	bCanReceiveCriticalHits = false;
	bShowDamageFloaties = true;
	bCanTakeDamage = true;
	bAwardsXPThroughPlayerDamageComponent = true;
}

void UDamageComponent::GetLifetimeReplicatedProps(TArray<FLifetimeProperty>& OutLifetimeProps) const
{
	Super::GetLifetimeReplicatedProps(OutLifetimeProps);
	DOREPLIFETIME(UDamageComponent, FatalDamageInfo);
}

bool UDamageComponent::SetIsInvulnerable(bool bValue, const UObject* LockerObj) { return false; }
void UDamageComponent::SetCanTakeDamage(bool bValue) {}
void UDamageComponent::SetCanShowDamageFloaties(bool bInCanShowDamageFloaties) {}

FDominionDamageEvent UDamageComponent::PredictDamage(
	EDamageClass DamageClass, TArray<FTypeDamage> TypeDamages, float ApplicationTime,
	AActor* Instigator, UObject* Source, const FVector& Location,
	EReactionDirectionality Directionality, float Force, int32 AttackId)
{
	return FDominionDamageEvent{};
}

void UDamageComponent::OnRep_FatalDamageInfo() {}
void UDamageComponent::Multicast_ApplyPointDamageFromGameplayEffect_Implementation(const FDominionPointDamageEvent& PointDamageEvent, EDomDamageFloatiesStrategy FloatiesStrategy) {}
void UDamageComponent::Multicast_ApplyDamageFromGameplayEffect_Implementation(const FDominionDamageEvent& DamageEvent, EDomDamageFloatiesStrategy FloatiesStrategy) {}
USkillData* UDamageComponent::GetSkillUsedToDamageThisActor() const { return nullptr; }
bool UDamageComponent::CanTakeDamage() const { return false; }
bool UDamageComponent::CanBeDamagedBy_Implementation(const AActor* Instigator) const { return false; }

FDominionPointDamageEvent UDamageComponent::BP_PredictPointDamage(
	EDamageClass DamageClass, TArray<FTypeDamage> TypeDamages, float ApplicationTime,
	AActor* Instigator, UObject* Source, const FVector& Location, const FVector& Direction,
	EReactionDirectionality Directionality, float Force,
	TArray<UDominionGameplayEffectData*> OptionalGameplayEffectsToApply,
	int32 DamageProperties, int32 AttackProperties, int32 AttackId, float StaminaCostMultiplier,
	const UDominionShape* DamageShape, const FTransform& DamageShapeTransform,
	FName WeakPointEventName, bool bCanCauseCrits, bool bApplyGEsIfBlocked,
	float ParryWindowExtensionMs, const FVector& OverrideInstigatorLocation)
{
	return FDominionPointDamageEvent{};
}

void UDamageComponent::ApplyDamageFromGameplayEffect(const FDominionDamageEvent& DamageEvent, const bool bShowDamageFloatieIfZeroDamage, const bool bMulticast) {}

// UAiDamageComponent
UAiDamageComponent::UAiDamageComponent(const FObjectInitializer& ObjectInitializer) : Super(ObjectInitializer) {}
EAnimaAttunementType UAiDamageComponent::GetAppliedAnimaChargeAttunement() const { return EAnimaAttunementType::None; }
void UAiDamageComponent::AdjustPowerLevelForDamageInfliction(float AdditionalPowerLevel) {}

// UDamageFloatiesSubsystem
UDamageFloatiesSubsystem::UDamageFloatiesSubsystem()
{
	bShouldCreate = false;
	InitialWidgetCount = 16;
	DistanceFloatieOffsetCurve = nullptr;
	StatusEffectFloatieOffset = 25.0f;
	DamageWidgetClass = nullptr;
	TextWidgetClass = nullptr;
	FloatiesManager = nullptr;
}

void UDamageFloatiesSubsystem::DisplayText(const FText& Text, const FVector& Location) const {}
void UDamageFloatiesSubsystem::DisplayDamage(float Damage, const FVector& Location) const {}

// UDamageInflictionComponent
UDamageInflictionComponent::UDamageInflictionComponent(const FObjectInitializer& ObjectInitializer) : Super(ObjectInitializer)
{
	DamageAmount = 0.0f;
	DamageCooldown = 0.0f;
	DamageClass = EDamageClass::None;
	AttackPropertyFlags = 0;
	DamageForce = 0.0f;
	bCanCrit = false;
}

void UDamageInflictionComponent::Multicast_ApplyDamage_Implementation(UDamageComponent* DamageComponent, const FDominionPointDamageEvent& DamageEvent) {}
void UDamageInflictionComponent::InflictDamageWithLocationAndOrigin(AActor* Actor, const FVector& HitLocation, const FVector& DamageOrigin, const bool bOverrideInstigatorLocWithDamageOrigin) {}
void UDamageInflictionComponent::InflictDamage(AActor* Actor) {}
