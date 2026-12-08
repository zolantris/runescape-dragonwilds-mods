#pragma once
#include "CoreMinimal.h"
#include "EDomDamageFloatiesStrategy.generated.h"

UENUM(BlueprintType)
enum class EDomDamageFloatiesStrategy : uint8 {
    AlwaysShow,
    ShowIfNonZero,
    Never,
    Count,
};


