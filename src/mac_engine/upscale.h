#pragma once
#include <stdint.h>
#include <stdlib.h>

static inline int bounded(int x, int hi) { return x < 0 ? 0 : x > hi ? hi : x; }

// Catmull-Rom at quarter-pixel offsets. Interpolate in premultiplied
// alpha so transparent texels can't darken the silhouette. Limit ringing
// to the range of the four surrounding visible pixels.
static uint8_t *upscale2x(const uint8_t *src, int w, int h) {
  if (w < 1 || h < 1 || w > 2048 || h > 2048)
    return NULL;
  uint8_t *dst = malloc((size_t)w * h * 16);
  if (!dst)
    return NULL;
  static const int weights[2][4] = {{-3, 29, 111, -9}, {-9, 111, 29, -3}};
  for (int y = 0; y < h * 2; y++)
    for (int x = 0; x < w * 2; x++) {
      int sum[3] = {0}, alpha = 0, lo[3] = {255, 255, 255}, hi[3] = {0};
      for (int j = 0; j < 4; j++) {
        int row = bounded((y + 1) / 2 + j - 2, h - 1);
        for (int i = 0; i < 4; i++) {
          int col = bounded((x + 1) / 2 + i - 2, w - 1);
          const uint8_t *p = src + 4 * (row * w + col);
          int weight = weights[y & 1][j] * weights[x & 1][i] * p[3];
          alpha += weight;
          for (int k = 0; k < 3; k++) {
            sum[k] += weight * p[k];
            if ((i == 1 || i == 2) && (j == 1 || j == 2) && p[3]) {
              if (p[k] < lo[k])
                lo[k] = p[k];
              if (p[k] > hi[k])
                hi[k] = p[k];
            }
          }
        }
      }
      uint8_t *q = dst + 4 * (y * 2 * w + x);
      q[3] = hi[0] < lo[0] ? 0 : bounded((alpha + 8192) / 16384, 255);
      for (int k = 0; k < 3; k++)
        q[k] = q[3] ? lo[k] + bounded((sum[k] + alpha / 2) / alpha - lo[k],
                                      hi[k] - lo[k])
                    : 0;
    }
  return dst;
}
