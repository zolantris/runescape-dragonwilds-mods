#pragma once
#include "CoreMinimal.h"
#include "DomId.generated.h"

USTRUCT(BlueprintType)
struct DOMINION_API FDomId {
    GENERATED_BODY()
public:
private:
    UPROPERTY(EditAnywhere, meta=(AllowPrivateAccess=true))
    uint32 Value;
    
public:
    FDomId();
};


