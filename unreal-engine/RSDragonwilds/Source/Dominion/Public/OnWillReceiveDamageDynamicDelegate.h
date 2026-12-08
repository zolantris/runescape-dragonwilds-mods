#pragma once
#include "CoreMinimal.h"
#include "DominionDamageEvent.h"
#include "OnWillReceiveDamageDynamicDelegate.generated.h"

class AActor;

UDELEGATE(BlueprintCallable) DECLARE_DYNAMIC_MULTICAST_DELEGATE_ThreeParams(FOnWillReceiveDamageDynamic, AActor*, Target, const FDominionDamageEvent&, DamageEvent, float, DamageTime);


