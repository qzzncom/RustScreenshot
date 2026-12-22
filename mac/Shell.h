#ifndef JIEPING_SHELL_H
#define JIEPING_SHELL_H
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif
// Swift provides a non-capturing C function. Always enqueue its handling
// asynchronously on DispatchQueue.main; NSH emits on its engine thread.
// Actions 1 region, 2 full screen, 3 timed, 4 open, 5 clipboard, 6 history,
// 7 access, 8 preferences. For these actions value is 0.
// 10 change hotkey, value 0 Option-F7, 1 Ctrl-Shift-4, 2 Option-Shift-A, 3 off, 4 plain F7.
// 11 lines, 12 numbers, 13 marker, values 0..100 percent transparency.
// 14 reset all transparency sliders and pencil smoothing to defaults.
// 15 pencil smoothing, 0..100 percent (default 50).
typedef void (*JPShellAction)(int32_t action, int32_t value);
// Main thread only. The single app-owned console view has content size
// 680 x 628 pt (fixed). Reuse it when reopening. Never transfer ownership.
// Language 0 Simplified Chinese, 1 Traditional Chinese, 2 English.
// Remove the current view and call jp_shell_close before changing languages.
void *jp_shell_open(JPShellAction action, int32_t hotkey, int32_t lines,
                    int32_t numbers, int32_t marker, int32_t smoothing, int32_t authorized, int32_t language);
// Synchronize after external preference changes, on reopening, and after
// handling action 14. Authorized: 1 granted, 0 unknown or not granted.
void jp_shell_update(int32_t hotkey, int32_t lines, int32_t numbers,
                     int32_t marker, int32_t smoothing, int32_t authorized);
// Optional at termination, after removing the view from its window.
void jp_shell_close(void);
#ifdef __cplusplus
}
#endif
#endif
