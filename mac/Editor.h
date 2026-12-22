#ifndef JIEPING_EDITOR_H
#define JIEPING_EDITOR_H
#include <stdint.h>
#include <stdbool.h>
#ifdef __cplusplus
extern "C" {
#endif
// Packed RGBA (premultiplied), origin upper left. Input pixels copied.
// Width and height in pixels. All other coordinates in logical points.
// All calls on the UI thread. A null editor makes every operation a no-op.
void *jp_new(const uint8_t *rgba, uint32_t width, uint32_t height, float scale);
void jp_free(void *editor);
// Borrowed, width * height * 4 bytes. Valid until next editor call.
const uint8_t *jp_render(void *editor);
// Kind: 0 select/move, 1 pen, 2 line, 3 arrow, 4 rect, 5 ellipse,
// 6 highlighter, 7 step, 8 fill, 9 mosaic, 10 blur, 12 object eraser.
// Color = 0xRRGGBB. Size defaults to 2. End after the last drag.
void jp_begin(void *editor, int32_t kind, float x, float y, uint32_t color, float size);
void jp_drag(void *editor, float x, float y);
void jp_end(void *editor);
void jp_cancel(void *editor);
// Paste a text mask (kind 11) using its alpha channel and the given ink.
// The top left is x,y. Pixel dimensions are at the original display scale.
void jp_text(void *editor, float x, float y, const uint8_t *rgba,
             uint32_t width, uint32_t height, uint32_t color, float size);
// Place a label with editable text. Both the mask and UTF-8 string are copied.
// If replace_selected, update the selected text in place and retain its z-order.
// Returns false for invalid input or a requested replacement without a selected label.
bool jp_label(void *editor, float x, float y, const uint8_t *rgba,
              uint32_t width, uint32_t height, uint32_t color, float size,
              const char *utf8, bool replace_selected);
// Borrowed UTF-8 string, valid until the next editor call. NULL for non-editable layers.
const char *jp_label_text(void *editor);
// Only applies to a selected numbered circle. Range 1...999, zero means none selected.
void jp_set_number(void *editor, uint32_t number);
uint32_t jp_number(void *editor);
// Next automatic value and a manual start for the next numbered circle (1...999).
int32_t jp_next_number(void *editor);
void jp_start_number(void *editor, int32_t number);
// Topmost numbered circle under a point, ignoring its leader. No selection changes.
int32_t jp_number_at(void *editor, float x, float y); // -1 when outside all circles
// Opacity from 0 (transparent) to 1 (opaque). Affects all marks, including existing ones.
void jp_opacity(void *editor, float lines, float numbers, float highlighter);
// Global pencil stabilization, 0...100 (default 50). Does not discard pointer samples.
void jp_smoothing(void *editor, int32_t percent);
// Returns selected kind or 0. Writes x, y, width, height to a 4-float buffer if non-null.
int32_t jp_selection(void *editor, float *bounds);
// Layer indices are zero-based, from back to front, -1 = no selection.
int32_t jp_count(void *editor);
int32_t jp_kind(void *editor, int32_t index);
int32_t jp_index(void *editor);
void jp_select(void *editor, int32_t index);
void jp_reorder(void *editor, int32_t to_index);
void jp_move(void *editor, float dx, float dy);
void jp_deselect(void *editor);
uint32_t jp_selected_color(void *editor);
float jp_selected_size(void *editor);
void jp_color(void *editor, uint32_t color);
void jp_size(void *editor, float size);
void jp_delete(void *editor);
void jp_clear(void *editor);
bool jp_undo(void *editor);
bool jp_redo(void *editor);
bool jp_can_undo(void *editor);
bool jp_can_redo(void *editor);
// UTF-8 path. Selection clipped to screen. No UI elements exported.
bool jp_png(void *editor, const char *path, float x, float y, float width, float height);
#ifdef __cplusplus
}
#endif
#endif
