#pragma once
#include "archive.hpp"
#include <array>
#include <cmath>
#include <functional>
#include <queue>

// Retail arcade order from SELECT.C. Suffixes are internal map identifiers.
struct Stage {
  const char *code, *world;
  int number, color;
};
inline const std::vector<Stage> stages = [] {
  std::vector<Stage> out;
  auto world = [&](const char *title, int color,
                   std::initializer_list<const char *> names) {
    int index = 0;
    for (auto code : names)
      out.push_back({code, title, ++index, color});
  };
  world("Retro", 0xa9eb56, {"ORG1", "ORG2", "ORG3", "ORG4", "ORG5"});
  world("Suburbia", 0x53d3b3, {"SUB1", "SUB2", "SUB3", "SUB4", "SUB5"});
  world("Forest", 0x80c858, {"FOR1", "FOR2"});
  world("Volcano", 0xff814c, {"VOL1", "VOL3", "VOL2"});
  world("Caves", 0xc693eb, {"CAV1", "CAV3", "CAV4"});
  world("Sky", 0x79c6ff, {"SKY1", "SKY3", "SKY4", "SKY2"});
  world("Swamp", 0xb2bd60, {"SWP1", "SWP4", "SWP3", "SWP2", "SWP5"});
  world("Desert", 0xffc970, {"DES1", "DES2", "DES3", "DES4", "DES5"});
  world("Jungle", 0x54d788, {"JUN1"});
  return out;
}();

struct Patrol {
  double x, z, dx, dz, speed, phase;
  std::pair<double, double> at(double t) const {
    double f = std::abs(fmod(speed * t + phase, 2.) - 1.);
    return {x + dx * f, z + dz * f};
  }
};

struct Field {
  enum Kind { Void, Land, Hazard, Bridge };
  struct Cell {
    Kind kind = Void;
    int texture = -1;
  };
  int w, h, spawn, limit;
  std::vector<Cell> terrain;
  std::vector<int> goals;
  std::vector<Patrol> patrols;
  int index(int x, int z) const {
    return x >= 0 && z >= 0 && x < w && z < h ? z * w + x : -1;
  }
  bool safe(int i) const {
    return i >= 0 && (terrain[i].kind == Land || terrain[i].kind == Bridge);
  }
  std::array<int, 4> neighbors(int i) const {
    int x = i % w, z = i / w;
    return {index(x - 1, z), index(x + 1, z), index(x, z - 1), index(x, z + 1)};
  }
  // The overhead adaptation collapses stacked surfaces. Where the original
  // requires a scripted lift or moving platform, connect islands with pads.
  std::vector<int> distances(int source, bool adapt) const {
    std::vector<int> d(w * h, 10000000);
    using Entry = std::pair<int, int>;
    std::priority_queue<Entry, std::vector<Entry>, std::greater<Entry>> q;
    d.at(source) = 0;
    q.push({0, source});
    while (!q.empty()) {
      auto [cost, p] = q.top();
      q.pop();
      if (cost != d[p])
        continue;
      for (int j : neighbors(p)) {
        if (j < 0 || (!adapt && !safe(j)))
          continue;
        int n = cost + (safe(j) ? 1 : terrain[j].kind == Hazard ? 45 : 85);
        if (n < d[j]) {
          d[j] = n;
          q.push({n, j});
        }
      }
    }
    return d;
  }
  Field(const Bytes &m, const std::vector<int> &textures) {
    size_t gen = m.num(76), g = m.num(m.num(80) + 20), e = m.num(88),
           paths = m.num(96);
    w = m.word(g + 4);
    h = m.word(g + 6);
    limit = m.word(gen + 12);
    if (!w || !h || w > 256 || h > 256 || !limit)
      throw std::runtime_error("Bad field");
    spawn = index(m.word(gen + 4), m.word(gen + 6));
    terrain.resize(w * h);
    for (int i = 0; i < w * h; i++) {
      size_t stack = g + 12 + 4 * i;
      for (int k = 0; k < m.at(stack); k++) {
        size_t sq = g + 12 + w * h * 4 + 8 * (m.word(stack + 2) + k);
        int flags = m.word(sq);
        size_t poly = m.num(sq + 4);
        if (!(flags & 1))
          continue;
        int t = m.word(poly + 18);
        terrain[i] = {flags & (4 | 8 | 4096) ? Hazard : Land,
                      t < int(textures.size()) ? textures[t] : -1};
        if (safe(i))
          break;
      }
    }
    for (int j = 0; j < m.word(e + 8); j++) {
      size_t a = m.num(e + 12 + j * 4);
      int type = m.word(a + 4);
      if (type >= 32768 && type < 32773) {
        int p = index(int(std::floor(int32_t(m.num(a + 44)) / 256. + w * .5)),
                      int(std::floor(int32_t(m.num(a + 52)) / 256. + h * .5)));
        goals.push_back(p);
        terrain.at(p).kind = Land;
      }
    }
    if (goals.size() != 5)
      throw std::runtime_error("Expected five goals");
    terrain.at(spawn).kind = Land;
    for (int target : goals) {
      auto d = distances(spawn, true);
      for (int j = target; j != spawn;) {
        if (!safe(j))
          terrain[j].kind = Bridge;
        auto adj = neighbors(j);
        int next = j;
        for (int k : adj)
          if (k >= 0 && d[k] < d[next])
            next = k;
        if (next == j)
          throw std::runtime_error("No route");
        j = next;
      }
    }
    // Patrol along straight segments from the original PATH table.
    for (int j = 0; j < m.word(paths + 4); j++) {
      size_t path = m.num(paths + 8 + 4 * j);
      for (int k = 0; k < m.word(path + 4); k++) {
        size_t s = m.num(path + 8 + 4 * k);
        if (m.num(s) != 2)
          continue;
        double x = int16_t(m.word(s + 8)) / 256. + w * .5 - .5,
               z = int16_t(m.word(s + 12)) / 256. + h * .5 - .5;
        double dx = int16_t(m.word(s + 16)) / 256. + w * .5 - .5 - x,
               dz = int16_t(m.word(s + 20)) / 256. + h * .5 - .5 - z;
        double length = std::hypot(dx, dz);
        if (length < 2)
          continue;
        patrols.push_back(
            {x, z, dx, dz, (1.6 + .35 * (j % 4)) / length, j * .39});
        break;
      }
    }
  }
};

struct Quest {
  const Field &field;
  int pos, prev, lives = 5, saved = 0, facing = 0;
  double seconds, time = 0, hop = 0, delay = 0;
  bool paused = false;
  explicit Quest(const Field &f)
      : field(f), pos(f.spawn), prev(pos), seconds(f.limit) {}
  bool over() const { return !lives || saved == 31; }
  void reset() {
    pos = prev = field.spawn;
    hop = 0;
    seconds = field.limit;
    delay = .42;
  }
  void move(int dx, int dz) {
    if (paused || over() || hop > 0 || delay > 0)
      return;
    int to = field.index(pos % field.w + dx, pos / field.w + dz);
    if (to < 0 || field.terrain[to].kind == Field::Void)
      return;
    facing = dx ? dx : dz < 0 ? 2 : 0;
    prev = pos;
    pos = to;
    hop = .13;
  }
  void step(double dt) {
    if (paused || over())
      return;
    time += dt;
    if (delay > 0) {
      delay -= dt;
      return;
    }
    seconds -= dt;
    if (seconds <= 0) {
      --lives;
      reset();
      return;
    }
    hop = std::max(0., hop - dt);
    if (hop > 0)
      return;
    if (!field.safe(pos)) {
      --lives;
      reset();
      return;
    }
    for (int j = 0; j < 5; j++)
      if (pos == field.goals[j] && !(saved & (1 << j))) {
        saved |= 1 << j;
        reset();
        return;
      }
    if (pos == field.spawn)
      return;
    for (auto &pat : field.patrols) {
      auto [x, z] = pat.at(time);
      if (std::hypot(x - pos % field.w, z - pos / field.w) < .53) {
        --lives;
        reset();
        return;
      }
    }
  }
};
