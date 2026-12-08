#pragma once
#include "CoreMinimal.h"
#include "EReactionDirectionality.generated.h"

UENUM(BlueprintType)
enum class EReactionDirectionality : uint8 {
    UpToDown,
    DownToUp,
    LeftToRight,
    RightToLeft,
    Straight,
    Outwards,
};


