#pragma once
#include "CoreMinimal.h"
#include "Engine/NetSerialization.h"
#include "BlockOutcome.h"
#include "DominionDamageEvent.h"
#include "DominionDamageStubTypes.h"
#include "DominionPointDamageEvent.generated.h"

class UDominionShape;

USTRUCT(BlueprintType)
struct FDominionPointDamageEvent : public FDominionDamageEvent {
    GENERATED_BODY()
public:
    UPROPERTY(BlueprintReadWrite, EditAnywhere, Transient, meta=(AllowPrivateAccess=true))
    FVector_NetQuantize HitLocation;
    
    UPROPERTY(BlueprintReadWrite, EditAnywhere, Transient, meta=(AllowPrivateAccess=true))
    FVector_NetQuantizeNormal HitDirection;
    
    UPROPERTY(BlueprintReadWrite, EditAnywhere, Transient, meta=(AllowPrivateAccess=true))
    FBlockOutcome BlockOutcome;
    
    UPROPERTY(BlueprintReadWrite, EditAnywhere, Instanced, Transient, meta=(AllowPrivateAccess=true))
    UDominionShape* DamageShape;
    
    UPROPERTY(BlueprintReadWrite, EditAnywhere, Transient, meta=(AllowPrivateAccess=true))
    FTransform DamageShapeTransform;
    
    UPROPERTY(BlueprintReadWrite, EditAnywhere, Transient, meta=(AllowPrivateAccess=true))
    FName WeakPointEventName;
    
    UPROPERTY(BlueprintReadWrite, EditAnywhere, Transient, meta=(AllowPrivateAccess=true))
    float DamageBlocked;
    
    DOMINION_API FDominionPointDamageEvent();
};


