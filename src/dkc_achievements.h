/* Recomp Achievements (RecompLauncher). See dkc_achievements.c. */
#ifndef DKC_ACHIEVEMENTS_H
#define DKC_ACHIEVEMENTS_H
void DkcAchStart(void);        /* the game itself starts (not the menu, not the setup) */
void DkcAchFrame(void);        /* after every game frame */
void DkcAchStateLoaded(void);  /* a save state or rewind changed the game's memory */
void DkcAchStop(void);
#endif
