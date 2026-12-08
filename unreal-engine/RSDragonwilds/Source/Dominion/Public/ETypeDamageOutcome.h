#pragma once
#include "CoreMinimal.h"
#include "ETypeDamageOutcome.generated.h"

UENUM(BlueprintType)
enum class ETypeDamageOutcome : uint8 {
    Neutral,
    Weak,
    Resistant,
    Immune,
};


