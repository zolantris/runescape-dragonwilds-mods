# Spell Creation
  

## Features

- Allows for taking any game vfx, sfx, animations, and spells and apply them to the character
- Adds additional capabilities like
  - custom damage (applied on top of any spell effect. This can effectively add double damage so careful)
  - custom movement
  - hold effects / repeat casting


## Expected Behaviors

- In game spells impacts can be tracked and apply effects when they hit.
- Hold spells
    - apply their animations repeatedly per hold tick
    - apply their other effects repeatedly
- animations
    - can repeated when they finish
    - can cancel their animation (if they are looping) when finished. EG a max animation time to not lock out a character
