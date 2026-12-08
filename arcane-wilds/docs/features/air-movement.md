## Docks on Movement Logic

Air Movement is working as a side-effect of recent changes to utility-spells which allows movement while casting by disabling root-movement. 

- This effectively allows the flight/movement mechanics to apply physics force on the character.
- This side effect needs to be redirected so it's only applied for the movement ability for spells instead working as a side-effect for utility magic which root motion disabling actually does nothing to fix locked/unmoving players while casting utility magic. Only speeding up casting to disable this behavior allows for player to move faster.