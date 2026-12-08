#pragma once
#include "CoreMinimal.h"
#include "GameplayTagContainer.h"
#include "EStatusEffectType.h"
#include "TypeDamage.generated.h"

USTRUCT(BlueprintType)
struct FTypeDamage {
    GENERATED_BODY()
public:
    UPROPERTY(BlueprintReadWrite, EditAnywhere, Transient, meta=(AllowPrivateAccess=true))
    EStatusEffectType StatusEffect;
    
    UPROPERTY(BlueprintReadWrite, EditAnywhere, Transient, meta=(AllowPrivateAccess=true))
    FGameplayTagContainer Types;
    
    UPROPERTY(BlueprintReadWrite, EditAnywhere, Transient, meta=(AllowPrivateAccess=true))
    float Amount;
    
    DOMINION_API FTypeDamage();
};


