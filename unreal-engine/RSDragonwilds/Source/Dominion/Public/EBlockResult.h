#pragma once
#include "CoreMinimal.h"
#include "EBlockResult.generated.h"

UENUM(BlueprintType)
enum class EBlockResult : uint8 {
    NotBlocking,
    BlockFailed,
    BlockSuccessful,
    Staggered,
};


