#pragma once
#include "CoreMinimal.h"
#include "EStatusEffectType.generated.h"

UENUM(BlueprintType)
enum class EStatusEffectType : uint8 {
    None,
    Poison,
    Burning,
    Bleeding,
    Shock,
    Starvation,
    Dehydration,
    Toxicity,
    Scorch,
};


