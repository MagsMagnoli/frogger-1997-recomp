#pragma once
#include "archive.hpp"
#import <Cocoa/Cocoa.h>

// Render original MOF meshes at load time. Keep the PC file offsets separate
// from host pointers. Y is down and Z points along the path.
struct Models {
  struct Texture {
    const Bytes *file;
    size_t offset;
    int w, h;
  };
  std::map<int, Texture> textures;
  std::map<int, Bytes> meshes;
  void addVlo(const Bytes &b) {
    for (unsigned i = 0; i < b.num(4); i++) {
      size_t p = b.num(8) + 24 * i, off = b.num(p + 8);
      int w = b.word(p + 4), h = b.word(p + 6);
      if (w < 3 || h < 3 || w > 1024 || h > 1024 || off + w * h * 4 > b.size())
        continue;
      textures[b.word(p + 12)] = {&b, off, w, h};
    }
  }
  void addWad(const Bytes &b) {
    for (size_t p = 0; p + 16 <= b.size();) {
      unsigned id = b.num(p), n = b.num(p + 8);
      p += 16;
      if (n > b.size() - p)
        throw std::runtime_error("Bad model size");
      if (n >= 64 && b.num(p) == 0x4d4f4602)
        meshes[id] = Bytes(b.begin() + p, b.begin() + p + n);
      p += n;
    }
  }
  struct Point {
    double x, y, z, u, v;
  };
  NSImage *render(int id, int frame, int direction) {
    const Bytes &m = meshes.at(id);
    const Bytes &geometry = (id >= 207 && id <= 210) ? meshes.at(206) : m;
    if (!geometry.word(18))
      throw std::runtime_error("No model frames");
    const size_t verts =
        geometry.num(geometry.num(28) + 16 * (frame % geometry.word(18)));
    int w = id >= 380 ? 384 : 160, h = 160;
    NSBitmapImageRep *rep =
        [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:nil
                                                pixelsWide:w
                                                pixelsHigh:h
                                             bitsPerSample:8
                                           samplesPerPixel:4
                                                  hasAlpha:YES
                                                  isPlanar:NO
                                            colorSpaceName:NSDeviceRGBColorSpace
                                               bytesPerRow:0
                                              bitsPerPixel:32];
    memset(rep.bitmapData, 0, h * rep.bytesPerRow);
    std::vector<double> depth(w * h, -1e8);
    std::vector<Point> pts;
    double x0 = 1e8, x1 = -1e8, y0 = 1e8, y1 = -1e8;
    for (int i = 0; i < m.word(20); i++) {
      size_t p = verts + 8 * i;
      double x = int16_t(geometry.word(p)), y = int16_t(geometry.word(p + 2)),
             z = int16_t(geometry.word(p + 4));
      if (direction) {
        double a = x;
        x = direction * z;
        z = -direction * a;
      }
      double screenY = -.91 * z + .415 * y;
      pts.push_back({x, screenY, -.91 * y - .415 * z, 0, 0});
      x0 = std::min(x0, x);
      x1 = std::max(x1, x);
      y0 = std::min(y0, screenY);
      y1 = std::max(y1, screenY);
    }
    if (x1 <= x0 || y1 <= y0)
      throw std::runtime_error("Invalid model bounds");
    for (auto &a : pts) {
      a.x = 1 + (a.x - x0) * (w - 2) / (x1 - x0);
      a.y = 1 + (a.y - y0) * (h - 2) / (y1 - y0);
    }
    size_t p = m.num(32);
    for (int left = m.word(24); left > 0;) {
      int type = m.word(p), count = m.word(p + 2);
      p += 4;
      if (type > 7 || count <= 0 || count > left)
        throw std::runtime_error("Bad face group");
      left -= count;
      static constexpr int stride[] = {12, 16, 24, 28, 16, 20, 28, 36};
      static constexpr int texOffset[] = {0, 0, 18, 10, 0, 0, 22, 28};
      for (int j = 0; j < count; j++, p += stride[type]) {
        Point v[4];
        int tex = (type & 2) ? m.word(p + texOffset[type]) : -1;
        auto image = textures.find(tex);
        for (int k = 0; k < 3 + (type & 1); k++) {
          v[k] = pts.at(m.word(p + 2 * k));
          if (tex >= 0) {
            size_t uv = p +
                        (type == 2   ? 8
                         : type == 7 ? 16
                                     : 12) +
                        (k == 3 ? 10 : 4 * k);
            v[k].u = m.at(uv);
            v[k].v = m.at(uv + 1);
          }
        }
        auto triangle = [&](Point a, Point b, Point c) {
          double dx = b.x - a.x, dy = b.y - a.y, ex = c.x - a.x, ey = c.y - a.y,
                 det = dx * ey - dy * ex;
          if (std::abs(det) < .0001)
            return;
          // Undo the viewport scaling before computing the face normal.
          double nx =
              (dy * (c.z - a.z) - ey * (b.z - a.z)) * (w - 2) / (x1 - x0) / det;
          double ny =
              (ex * (b.z - a.z) - dx * (c.z - a.z)) * (h - 2) / (y1 - y0) / det;
          double light =
              .52 + .58 * std::max(0., (.84 - .34 * nx - .42 * ny) /
                                           std::sqrt(1 + nx * nx + ny * ny));
          for (int y = int(std::min({a.y, b.y, c.y}));
               y <= std::max({a.y, b.y, c.y}); y++)
            for (int x = int(std::min({a.x, b.x, c.x}));
                 x <= std::max({a.x, b.x, c.x}); x++) {
              double s = ((x - a.x) * ey - (y - a.y) * ex) / det,
                     t = ((y - a.y) * dx - (x - a.x) * dy) / det, r = 1 - s - t;
              if (std::min({r, s, t}) < -.0001)
                continue;
              double z = r * a.z + s * b.z + t * c.z;
              if (z < depth[y * w + x])
                continue;
              auto pixel = rep.bitmapData + y * rep.bytesPerRow + 4 * x;
              size_t col = p + stride[type] - 4;
              if (image != textures.end()) {
                auto &tx = image->second;
                int u =
                    1 +
                    int((r * a.u + s * b.u + t * c.u) * (tx.w - 3) / 255 + .5);
                int q =
                    1 +
                    int((r * a.v + s * b.v + t * c.v) * (tx.h - 3) / 255 + .5);
                auto src = tx.file->data() + tx.offset + 4 * (q * tx.w + u);
                if (!(src[1] | src[2] | src[3]))
                  continue;
                for (int ch = 0; ch < 3; ch++)
                  pixel[ch] = src[3 - ch];
              } else
                for (int ch = 0; ch < 3; ch++)
                  pixel[ch] = std::min(255, int(m.at(col + ch) * 1.22));
              for (int ch = 0; ch < 3; ch++)
                pixel[ch] = std::min(255, int(pixel[ch] * light));
              pixel[3] = 255;
              depth[y * w + x] = z;
            }
        };
        triangle(v[0], v[1], v[2]);
        if (type & 1)
          triangle(v[0], v[2], v[3]);
      }
    }
    NSImage *img = [[NSImage alloc] initWithSize:NSMakeSize(w, h)];
    [img addRepresentation:rep];
    return img;
  }
};
