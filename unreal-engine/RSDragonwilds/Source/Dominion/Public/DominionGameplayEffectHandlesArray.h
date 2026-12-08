#pragma once
#include "CoreMinimal.h"
#include "DominionGameplayEffectHandle.h"
#include "DominionGameplayEffectHandlesArray.generated.h"

USTRUCT(BlueprintType)
struct FDominionGameplayEffectHandlesArray {
    GENERATED_BODY()
public:
private:
    UPROPERTY(BlueprintReadWrite, EditAnywhere, Transient, meta=(AllowPrivateAccess=true))
    uint8 ArraySize;
    
    UPROPERTY(BlueprintReadWrite, EditAnywhere, Transient, meta=(AllowPrivateAccess=true))
    TArray<FDominionGameplayEffectHandle> Handles;
    
public:
    DOMINION_API FDominionGameplayEffectHandlesArray();
};


