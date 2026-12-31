//
//  SamaeTerminusHideHomeBar.h
//  Terminus
//

#ifndef SamaeTerminusHideHomeBarH
#define SamaeTerminusHideHomeBarH

#include <stdbool.h>

// Both change the bar's height in SpringBoard's own settings, once. Nothing is
// written to disk; a respring brings the bar back. Need an open SpringBoard
// session.
bool SamaeTerminusHideHomeBarApplyInSession(void);
bool SamaeTerminusHideHomeBarRestoreInSession(void);

#endif /* SamaeTerminusHideHomeBarH */
