#pragma once
#include "CoreMinimal.h"
#include "Kismet/BlueprintFunctionLibrary.h"
#include "DominionDamageEvent.h"
#include "DominionPointDamageEvent.h"
#include "EStatusEffectType.h"
#include "Templates/SubclassOf.h"
#include "DominionDamageStubTypes.h"
#include "DamageFunctionLibrary.generated.h"

class AActor;
class UFloatAttribute;

UCLASS(Blueprintable)
class DOMINION_API UDamageFunctionLibrary : public UBlueprintFunctionLibrary {
    GENERATED_BODY()
public:
    UDamageFunctionLibrary();

    UFUNCTION(BlueprintCallable, BlueprintPure)
    static bool IsPointDamageEventCriticalHitPoint(const FDominionPointDamageEvent& DamageEvent);

    UFUNCTION(BlueprintCallable, BlueprintPure)
    static bool IsDamageEventCriticalHitPoint(const FDominionDamageEvent& DamageEvent);

    UFUNCTION(BlueprintCallable)
    static TSubclassOf<UFloatAttribute> GetResistanceClass(const EStatusEffectType Type);
    
    UFUNCTION(BlueprintCallable)
    static bool ApplyPointDamage(AActor* Target, const FDominionPointDamageEvent& PointDamageEvent);
    
    UFUNCTION(BlueprintCallable)
    static bool ApplyDamage(AActor* Target, const FDominionDamageEvent& DamageEvent);
    
};


