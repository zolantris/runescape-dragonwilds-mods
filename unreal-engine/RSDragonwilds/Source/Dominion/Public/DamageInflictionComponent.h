#pragma once
#include "CoreMinimal.h"
#include "Components/SceneComponent.h"
#include "GameplayTagContainer.h"
#include "DominionPointDamageEvent.h"
#include "EDamageClass.h"
#include "DominionDamageStubTypes.h"
#include "DamageInflictionComponent.generated.h"

class AActor;
class UDamageComponent;
class UDominionGameplayEffectData;

UCLASS(Blueprintable, ClassGroup=Custom, meta=(BlueprintSpawnableComponent))
class DOMINION_API UDamageInflictionComponent : public USceneComponent {
    GENERATED_BODY()
public:
private:
    UPROPERTY(BlueprintReadWrite, EditAnywhere, meta=(AllowPrivateAccess=true))
    float DamageAmount;
    
    UPROPERTY(BlueprintReadWrite, EditAnywhere, meta=(AllowPrivateAccess=true))
    float DamageCooldown;
    
    UPROPERTY(BlueprintReadWrite, EditAnywhere, meta=(AllowPrivateAccess=true))
    EDamageClass DamageClass;
    
    UPROPERTY(BlueprintReadWrite, EditAnywhere, meta=(AllowPrivateAccess=true))
    FGameplayTagContainer DamageTypes;
    
    UPROPERTY(BlueprintReadWrite, EditAnywhere, Instanced, meta=(AllowPrivateAccess=true))
    TArray<UDominionGameplayEffectData*> OnDamagedGameplayEffects;
    
    UPROPERTY(BlueprintReadWrite, EditAnywhere, meta=(AllowPrivateAccess=true))
    int32 AttackPropertyFlags;
    
    UPROPERTY(BlueprintReadWrite, EditAnywhere, meta=(AllowPrivateAccess=true))
    float DamageForce;
    
    UPROPERTY(BlueprintReadWrite, EditAnywhere, meta=(AllowPrivateAccess=true))
    bool bCanCrit;
    
public:
    UDamageInflictionComponent(const FObjectInitializer& ObjectInitializer);

private:
    UFUNCTION(BlueprintCallable, NetMulticast, Unreliable)
    void Multicast_ApplyDamage(UDamageComponent* DamageComponent, const FDominionPointDamageEvent& DamageEvent);
    
public:
    UFUNCTION(BlueprintAuthorityOnly, BlueprintCallable)
    void InflictDamageWithLocationAndOrigin(AActor* Actor, const FVector& HitLocation, const FVector& DamageOrigin, const bool bOverrideInstigatorLocWithDamageOrigin);
    
    UFUNCTION(BlueprintAuthorityOnly, BlueprintCallable)
    void InflictDamage(AActor* Actor);
    
};


