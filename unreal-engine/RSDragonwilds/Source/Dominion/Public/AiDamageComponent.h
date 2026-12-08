#pragma once
#include "CoreMinimal.h"
#include "DamageComponent.h"
#include "EAnimaAttunementType.h"
#include "AiDamageComponent.generated.h"

UCLASS(Blueprintable, ClassGroup=Custom, meta=(BlueprintSpawnableComponent))
class DOMINION_API UAiDamageComponent : public UDamageComponent {
    GENERATED_BODY()
public:
    UAiDamageComponent(const FObjectInitializer& ObjectInitializer);

    UFUNCTION(BlueprintCallable, BlueprintPure)
    EAnimaAttunementType GetAppliedAnimaChargeAttunement() const;
    
    UFUNCTION(BlueprintAuthorityOnly, BlueprintCallable)
    void AdjustPowerLevelForDamageInfliction(float AdditionalPowerLevel);
    
};


