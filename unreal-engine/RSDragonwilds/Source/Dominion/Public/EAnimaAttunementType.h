#pragma once
#include "CoreMinimal.h"
#include "EAnimaAttunementType.generated.h"

UENUM(BlueprintType)
enum class EAnimaAttunementType : uint8 {
    None,
    Air,
    Earth,
    Fire = 4,
    Water = 8,
};


