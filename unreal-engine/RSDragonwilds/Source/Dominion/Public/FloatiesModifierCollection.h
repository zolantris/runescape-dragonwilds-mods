#pragma once
#include "CoreMinimal.h"
#include "Templates/SubclassOf.h"
#include "DominionDamageStubTypes.h"
#include "FloatiesModifierCollection.generated.h"

class UFloatiesModifier;

USTRUCT(BlueprintType)
struct DOMINION_API FFloatiesModifierCollection {
    GENERATED_BODY()
public:
    UPROPERTY(BlueprintReadWrite, EditAnywhere, meta=(AllowPrivateAccess=true))
    TArray<TSubclassOf<UFloatiesModifier>> Modifiers;
    
    FFloatiesModifierCollection();
};


