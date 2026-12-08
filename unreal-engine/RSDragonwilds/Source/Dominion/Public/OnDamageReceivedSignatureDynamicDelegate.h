#pragma once
#include "CoreMinimal.h"
#include "DominionDamageEvent.h"
#include "OnDamageReceivedSignatureDynamicDelegate.generated.h"

class AActor;

UDELEGATE(BlueprintCallable) DECLARE_DYNAMIC_MULTICAST_DELEGATE_ThreeParams(FOnDamageReceivedSignatureDynamic, AActor*, Target, const FDominionDamageEvent&, DamageEvent, float, DamageTaken);


