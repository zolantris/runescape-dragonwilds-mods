#pragma once
#include "CoreMinimal.h"
#include "UObject/Interface.h"
#include "DominionDamageStubTypes.h"
#include "Damageable.generated.h"

class UDamageComponent;
class UGameplayTagsComponent;
class UHitPointsComponent;
class UHitReactionsComponent;

UINTERFACE(Blueprintable, MinimalAPI)
class UDamageable : public UInterface {
    GENERATED_BODY()
};

class IDamageable : public IInterface {
    GENERATED_BODY()
public:
    UFUNCTION(BlueprintCallable, BlueprintNativeEvent)
    UHitReactionsComponent* GetHitReactionComponent() const;
    
    UFUNCTION(BlueprintCallable, BlueprintNativeEvent)
    UHitPointsComponent* GetHitPointsComponent() const;
    
    UFUNCTION(BlueprintCallable, BlueprintNativeEvent)
    UGameplayTagsComponent* GetGameplayTagsComponentDamageable() const;
    
    UFUNCTION(BlueprintCallable, BlueprintNativeEvent)
    UDamageComponent* GetDamageComponent() const;
    
    UFUNCTION(BlueprintCallable, BlueprintNativeEvent)
    bool CanHitMultipleComponents() const;
    
};


