#pragma once
#include "CoreMinimal.h"
#include "EDamageClass.generated.h"

UENUM(BlueprintType)
enum class EDamageClass : uint8 {
    None,
    Melee,
    Magical,
    Ranged,
};


