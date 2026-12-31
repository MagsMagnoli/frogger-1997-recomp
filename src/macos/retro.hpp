#pragma once
#include "archive.hpp"
#include <array>
#include <cmath>

struct Mover {
  int row, type;
  double start, span, distance, speed, width;
  double x(double t) const {
    return start + std::copysign(
                       std::fmod(distance + t * std::abs(speed), span), speed);
  }
};

struct Retro {
  std::vector<Mover> traffic;
  std::vector<int> homes;
  int grid[14][20] = {};
  int spawn, base, limit;
  explicit Retro(const Bytes &m) {
    auto gen = m.num(76), paths = m.num(96), entities = m.num(88);
    auto g = m.num(m.num(80) + 20);
    if (m.num(0) != 0x474f5246 || m.word(g + 4) != 20 || m.word(g + 6) != 16 ||
        m.word(paths + 4) > 11 || m.word(entities + 8) > 256)
      throw std::runtime_error("Expected Retro level");
    spawn = m.word(gen + 4);
    base = m.word(gen + 6);
    limit = m.word(gen + 12);
    if (spawn != 10 || base != 1 || !limit)
      throw std::runtime_error("Invalid spawn");
    for (int z = 0; z < 14; z++)
      for (int x = 0; x < 20; x++) {
        size_t stack = g + 12 + 4 * (z * 20 + x);
        if (m.at(stack))
          grid[z][x] = m.word(g + 12 + 320 * 4 + 8 * m.word(stack + 2));
      }
    for (int i = 0; i < m.word(entities + 8); i++) {
      size_t e = m.num(entities + 12 + 4 * i);
      auto type = m.word(e + 4);
      if (type >= 0x8000 && type < 0x8005) {
        int col = int(std::floor(int32_t(m.num(e + 44)) / 256.0 + 10));
        if (col >= 3 && col <= 17)
          homes.push_back(col);
      }
      if (type > 10 && type != 20 && type != 21)
        continue;
      int lane = m.word(e + 24);
      if (lane >= m.word(paths + 4))
        throw std::runtime_error("Invalid path");
      size_t s = m.num(m.num(paths + 8 + 4 * lane) + 8);
      double start = int16_t(m.word(s + 8)) / 256.0 + 9.5;
      double speed = m.word(e + 32) * 25.0 / 256;
      double span = m.num(s + 4) / 256.0;
      int row;
      if (m.num(s) == 2) {
        row = std::lround(int16_t(m.word(s + 12)) / 256.0 + 7.5);
        if (int16_t(m.word(s + 16)) < int16_t(m.word(s + 8)))
          speed = -speed;
      } else {
        // Approximate spline motion by its lane and arc length.
        row = type == 21   ? 8
              : type == 20 ? 11
              : type == 5  ? 10
              : type == 7  ? 6
                           : 7;
        if (row != 10)
          speed = -speed;
        start = 9.5 - std::copysign(span / 2, speed);
      }
      double width = row == 7   ? 1.6
                     : row <= 6 ? (type == 7 ? 2.1 : 1.35)
                                : (row == 10   ? 4.7
                                   : row == 11 ? 1.9
                                   : row == 12 ? 3.35
                                               : 2.8);
      if (row < 2 || row > 12 || span <= 0)
        throw std::runtime_error("Bad path dimensions");
      traffic.push_back(
          {row, type, start, span, m.word(e + 28) / 256.0, speed, width});
    }
    std::sort(homes.begin(), homes.end());
    if (homes.size() != 5)
      throw std::runtime_error("Missing checkpoints");
  }
};

struct Play {
  const Retro &level;
  double time = 0, x = 0, seconds = 0, from = 0, hop = 0, delay = 0;
  int row = 1, prev = 1, lives = 5, saved = 0, facing = 0, ride = -1;
  bool paused = false;
  explicit Play(const Retro &l) : level(l) { reset(); }
  bool over() const { return saved == 31 || !lives; }
  void reset() {
    x = from = level.spawn;
    row = prev = level.base;
    seconds = level.limit;
    hop = 0;
    ride = -1;
    facing = 0;
  }
  void move(int dx, int dz) {
    if (over() || paused || hop > 0 || delay > 0)
      return;
    int next = row + dz;
    double dest = x + dx;
    if (next < 1 || next > 13 || dest < 2.5 || dest >= 17.5)
      return;
    if (!(level.grid[next][int(std::round(dest))] & 1))
      return;
    prev = row;
    from = x;
    row = next;
    x = next >= 8 && next <= 12 ? dest : std::round(dest);
    ride = -1;
    hop = 0.14;
    facing = dx ? dx : dz < 0 ? 2 : 0;
  }
  void die() {
    lives--;
    reset();
    delay = .55;
  }
  void step(double dt) {
    if (over() || paused)
      return;
    time += dt;
    if (delay > 0) {
      delay -= dt;
      return;
    }
    seconds -= dt;
    if (seconds <= 0) {
      die();
      return;
    }
    if (hop > 0) {
      hop = std::max(0., hop - dt);
      if (hop > 0)
        return;
    }
    if (row == 13) {
      for (int i = 0; i < 5; i++)
        if (level.homes[i] == x && !(saved & (1 << i))) {
          saved |= 1 << i;
          reset();
          delay = .32;
          return;
        }
      die();
      return;
    }
    if (ride >= 0)
      x += level.traffic[ride].speed * dt;
    if (x < 2.5 || x >= 17.5) {
      die();
      return;
    }
    bool water = level.grid[row][int(std::round(x))] & 8;
    ride = -1;
    for (int i = 0; i < int(level.traffic.size()); i++) {
      auto &m = level.traffic[i];
      if (m.row != row)
        continue;
      if (std::abs(x - m.x(time)) < m.width * .5 + (water ? .05 : .1)) {
        if (!water || (m.type == 10 && (x - m.x(time)) * m.speed > 0.8)) {
          die();
          return;
        }
        ride = i;
        break;
      }
    }
    if (water && ride < 0)
      die();
  }
};
