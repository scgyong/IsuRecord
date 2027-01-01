#ifndef ISU_SCORE_PANEL_H
#define ISU_SCORE_PANEL_H
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

// One state per camera stream, called from one serial queue. All images are
// upright RGBA8888. Inputs may be padded, outputs are tightly packed.
typedef struct ScorePanel ScorePanel;
enum { scorePanelWindow = 13 };
ScorePanel *scorePanelCreate(int width, int height, int rex);
void scorePanelDestroy(ScorePanel *panel);

// aligned is optional. Returns the number of accumulated frames, 0 when
// tracking is unavailable and -1 for invalid input. Both images are written
// even during acquisition. A new reference or CHECK change restarts the count.
int scorePanelPush(ScorePanel *panel, const uint8_t *rgba, int stride,
                   uint8_t *aligned, uint8_t *corrected);

// Top-left, normalized to the corrected strip. Order: near, right, far, left.
// A zero-width rect means that no complete number was detected at that seat.
typedef struct { float x, y, width, height; } ScorePanelRect;
typedef struct { ScorePanelRect rect; int units; } ScorePanelReading;
ScorePanelRect scorePanelGuide(int rex, int seat);
void scorePanelRead(const uint8_t *corrected, int width, int height, int stride,
                    int rex, ScorePanelReading readings[4]);

#ifdef __cplusplus
}
#endif
#endif
