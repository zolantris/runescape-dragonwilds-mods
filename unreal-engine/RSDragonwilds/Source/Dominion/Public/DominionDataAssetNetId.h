#pragma once
#include "CoreMinimal.h"
#include "DominionDataAssetNetId.generated.h"

USTRUCT(BlueprintType)
struct DOMINION_API FDominionDataAssetNetId {
    GENERATED_BODY()
public:
    UPROPERTY(EditAnywhere, meta=(AllowPrivateAccess=true))
    uint16 NetId;
    
    FDominionDataAssetNetId();
};


