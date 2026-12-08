#pragma once
#include "CoreMinimal.h"
#include "Components/ActorComponent.h"
#include "DominionDamageEvent.h"
#include "DominionPointDamageEvent.h"
#include "EDamageClass.h"
#include "EDomDamageFloatiesStrategy.h"
#include "EReactionDirectionality.h"
#include "FatalDamageInfo.h"
#include "OnDamageReceivedSignatureDynamicDelegate.h"
#include "OnWillReceiveDamageDynamicDelegate.h"
#include "TypeDamage.h"
#include "DominionDamageStubTypes.h"
#include "DamageComponent.generated.h"

class AActor;
class UDamageModifier;
class UDominionGameplayEffectData;
class UDominionShape;
class UFatalDamageEventBase;
class UObject;
class USkillData;

UCLASS(Abstract, Blueprintable, ClassGroup=Custom, meta=(BlueprintSpawnableComponent))
class DOMINION_API UDamageComponent : public UActorComponent {
    GENERATED_BODY()
public:
    UPROPERTY(BlueprintAssignable, BlueprintReadWrite, EditAnywhere, meta=(AllowPrivateAccess=true))
    FOnDamageReceivedSignatureDynamic OnDamageReceivedDynamic;
    
    UPROPERTY(BlueprintAssignable, BlueprintReadWrite, EditAnywhere, meta=(AllowPrivateAccess=true))
    FOnWillReceiveDamageDynamic OnWillReceiveDamageDynamic;
    
protected:
    UPROPERTY(BlueprintReadWrite, EditAnywhere, meta=(AllowPrivateAccess=true))
    USkillData* DefaultSkillUsedToDamageThisActor;
    
    UPROPERTY(BlueprintReadWrite, EditAnywhere, meta=(AllowPrivateAccess=true))
    TArray<UDamageModifier*> DamageModifiers;
    
    UPROPERTY(BlueprintReadWrite, EditAnywhere, meta=(AllowPrivateAccess=true))
    float DamagedByDurabilityMultiplier;
    
    UPROPERTY(BlueprintReadWrite, EditAnywhere, meta=(AllowPrivateAccess=true))
    bool bCanReceiveCriticalHits;
    
    UPROPERTY(BlueprintReadWrite, EditAnywhere, meta=(AllowPrivateAccess=true))
    bool bShowDamageFloaties;
    
    UPROPERTY(BlueprintReadWrite, EditAnywhere, meta=(AllowPrivateAccess=true))
    bool bCanTakeDamage;
    
    UPROPERTY(BlueprintReadWrite, EditAnywhere, Instanced, meta=(AllowPrivateAccess=true))
    TArray<UFatalDamageEventBase*> AppliedFatalDamageEvents;
    
    UPROPERTY(BlueprintReadWrite, EditAnywhere, meta=(AllowPrivateAccess=true))
    bool bAwardsXPThroughPlayerDamageComponent;
    
private:
    UPROPERTY(BlueprintReadWrite, EditAnywhere, ReplicatedUsing=OnRep_FatalDamageInfo, meta=(AllowPrivateAccess=true))
    FFatalDamageInfo FatalDamageInfo;
    
public:
    UDamageComponent(const FObjectInitializer& ObjectInitializer);

    virtual void GetLifetimeReplicatedProps(TArray<FLifetimeProperty>& OutLifetimeProps) const override;

    UFUNCTION(BlueprintCallable)
    bool SetIsInvulnerable(bool bValue, const UObject* LockerObj);
    
    UFUNCTION(BlueprintCallable)
    void SetCanTakeDamage(bool bValue);
    
    UFUNCTION(BlueprintCallable)
    void SetCanShowDamageFloaties(bool bInCanShowDamageFloaties);
    
    UFUNCTION(BlueprintAuthorityOnly, BlueprintCallable)
    FDominionDamageEvent PredictDamage(EDamageClass DamageClass, TArray<FTypeDamage> TypeDamages, float ApplicationTime, AActor* Instigator, UObject* Source, const FVector& Location, EReactionDirectionality Directionality, float Force, int32 AttackId);
    
protected:
    UFUNCTION(BlueprintCallable)
    void OnRep_FatalDamageInfo();
    
private:
    UFUNCTION(BlueprintCallable, NetMulticast, Reliable)
    void Multicast_ApplyPointDamageFromGameplayEffect(const FDominionPointDamageEvent& PointDamageEvent, EDomDamageFloatiesStrategy FloatiesStrategy);
    
    UFUNCTION(BlueprintCallable, NetMulticast, Reliable)
    void Multicast_ApplyDamageFromGameplayEffect(const FDominionDamageEvent& DamageEvent, EDomDamageFloatiesStrategy FloatiesStrategy);
    
public:
    UFUNCTION(BlueprintCallable, BlueprintPure)
    USkillData* GetSkillUsedToDamageThisActor() const;
    
    UFUNCTION(BlueprintCallable, BlueprintPure)
    bool CanTakeDamage() const;
    
    UFUNCTION(BlueprintCallable, BlueprintNativeEvent, BlueprintPure)
    bool CanBeDamagedBy(const AActor* Instigator) const;
    
    UFUNCTION(BlueprintAuthorityOnly, BlueprintCallable)
    FDominionPointDamageEvent BP_PredictPointDamage(EDamageClass DamageClass, TArray<FTypeDamage> TypeDamages, float ApplicationTime, AActor* Instigator, UObject* Source, const FVector& Location, const FVector& Direction, EReactionDirectionality Directionality, float Force, TArray<UDominionGameplayEffectData*> OptionalGameplayEffectsToApply, int32 DamageProperties, int32 AttackProperties, int32 AttackId, float StaminaCostMultiplier, const UDominionShape* DamageShape, const FTransform& DamageShapeTransform, FName WeakPointEventName, bool bCanCauseCrits, bool bApplyGEsIfBlocked, float ParryWindowExtensionMs, const FVector& OverrideInstigatorLocation);
    
    UFUNCTION(BlueprintCallable, BlueprintImplementableEvent)
    void BP_OnWillReceivePointDamage(AActor* Target, const FDominionPointDamageEvent& PointDamageEvent, float DamageTime);
    
    UFUNCTION(BlueprintCallable, BlueprintImplementableEvent)
    void BP_OnWillReceiveDamage(AActor* Target, const FDominionDamageEvent& DamageEvent, float DamageTime);
    
    UFUNCTION(BlueprintCallable, BlueprintImplementableEvent)
    void BP_OnPointDamageReceived(AActor* Target, const FDominionPointDamageEvent& PointDamageEvent);
    
    UFUNCTION(BlueprintCallable, BlueprintImplementableEvent)
    void BP_OnDamageReceived(AActor* Target, const FDominionDamageEvent& DamageEvent);
    
    UFUNCTION(BlueprintCallable, BlueprintImplementableEvent)
    void BP_OnAnyDamageReceived(AActor* Target);
    
    UFUNCTION(BlueprintAuthorityOnly, BlueprintCallable)
    void ApplyDamageFromGameplayEffect(const FDominionDamageEvent& DamageEvent, const bool bShowDamageFloatieIfZeroDamage, const bool bMulticast);
    

    // Fix for true pure virtual functions not being implemented
};


