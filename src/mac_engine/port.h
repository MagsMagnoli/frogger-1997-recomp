#pragma once
#include <math.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#define _stricmp strcasecmp
#define _strnicmp strncasecmp
#define _snprintf snprintf
#define _fseeki64 fseeko
#define _ftelli64 ftello
#define _mkdir(p) 0
#define MAX_PATH 1024
#define _WASI_EMULATED_PROCESS_CLOCKS
typedef struct {
  unsigned dwFileAttributes;
  char cFileName[260];
} WIN32_FIND_DATAA;
typedef void *HANDLE;
#define INVALID_HANDLE_VALUE NULL
#define FILE_ATTRIBUTE_DIRECTORY 16
#define FindFirstFileA(a, b) NULL
#define FindNextFileA(a, b) 0
#define FindClose(a) 0
#ifdef __cplusplus
extern "C" {
#endif
int strcasecmp(const char *, const char *);
int strncasecmp(const char *, const char *, size_t);
#ifdef __cplusplus
}
#endif
#if !defined(__cplusplus) && defined(GAME_CORE)
void FlushCache();
void OuterProduct12();
void gte_stsxy3_ft3();
void ProjectMatrixOntoWorldXZ();
void FrogRequestAnimation();
void gte_stsxy3_f3();
void gte_stsxy3_gt3();
void gte_strgb3_gt3();
void gte_stsxy3_g3();
void gte_strgb3_g3();
void InitTAP();
void XAUpdate();
void XAShutdown();
void gte_strgb3_gt4();
void UpdateFrogAnimationScripts();
void XAInitialise();
void XAStartup();
void gte_stlvnl2();
void XAPlayChannel();
void ChangeClearPAD();
void LoadGenericWad();
void FrogInitialiseAnimation();
void gte_strgb3_g4();
void ExitCriticalSection();
void _bu_init();
void StopLoadingSfxLoop();
void Card_init();
void InitCARD();
void StartTAP();
#endif
#if defined(GAME_CORE) && !defined(DEFINING_HUD)
void DisplayHUDHelp();
void UpdateSpriteDisplay();
#endif
