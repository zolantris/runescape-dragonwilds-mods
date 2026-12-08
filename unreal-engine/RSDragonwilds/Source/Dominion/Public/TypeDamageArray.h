#pragma once
#include "CoreMinimal.h"
#include "TypeDamage.h"
#include "TypeDamageArray.generated.h"

USTRUCT(BlueprintType)
struct FTypeDamageArray {
    GENERATED_BODY()
public:
private:
    UPROPERTY(BlueprintReadWrite, EditAnywhere, Transient, meta=(AllowPrivateAccess=true))
    uint8 ArraySize;
    
    UPROPERTY(BlueprintReadWrite, EditAnywhere, Transient, meta=(AllowPrivateAccess=true))
    TArray<FTypeDamage> TypeDamages;
    
public:
    DOMINION_API FTypeDamageArray();
};


