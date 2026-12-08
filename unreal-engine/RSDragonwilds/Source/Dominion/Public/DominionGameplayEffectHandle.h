#pragma once
#include "CoreMinimal.h"
#include "DomId.h"
#include "DominionDamageStubTypes.h"
#include "DominionGameplayEffectHandle.generated.h"

class UDominionGameplayEffectsComponent;

USTRUCT(BlueprintType)
struct FDominionGameplayEffectHandle {
    GENERATED_BODY()
public:
private:
    UPROPERTY(BlueprintReadWrite, EditAnywhere, Transient, meta=(AllowPrivateAccess=true))
    FDomId ID;
    
    UPROPERTY(BlueprintReadWrite, EditAnywhere, Export, Transient, meta=(AllowPrivateAccess=true))
    TWeakObjectPtr<UDominionGameplayEffectsComponent> Component;
    
public:
    DOMINION_API FDominionGameplayEffectHandle();
};


