#include "retro.hpp"
#include <cstdio>
#include <cstdlib>
#include <set>

static void check(bool ok) {
  if (!ok)
    std::abort();
}

// Search legal input sequences on the actual map, keeping one state per
// eighth of a tile each frame. Each decision covers 0.2 seconds.
static Play rescue(Play start, int goal) {
  std::vector<Play> states{start};
  for (int tick = 0; tick < 120; tick++) {
    std::set<std::pair<int, int>> seen;
    std::vector<Play> next;
    for (auto &s : states)
      for (int action = 0; action < 4; action++) {
        Play g = s;
        if (action == 0)
          g.move(0, 1);
        if (action == 1)
          g.move(1, 0);
        if (action == 2)
          g.move(-1, 0);
        for (int j = 0; j < 20; j++)
          g.step(.01);
        if (g.lives != start.lives)
          continue;
        if (g.saved != start.saved) {
          if (g.saved == (start.saved | (1 << goal)))
            return g;
          continue;
        }
        if (seen.emplace(g.row, int(std::round(g.x * 8))).second)
          next.push_back(g);
      }
    states.swap(next);
  }
  throw std::runtime_error("No route to checkpoint");
}
int main(int argc, char **argv) {
  if (argc != 2)
    return 2;
  Archive a(argv[1]);
  Retro level(a.load("ORG1.MAP"));
  check(level.traffic.size() == 49);
  Play g(level);
  g.paused = true;
  g.move(0, 1);
  g.step(.1);
  check(g.time == 0 && g.row == 1);
  g.paused = false;
  g.row = 3;
  g.step(.01);
  check(g.lives == 4);
  g.delay = 0;
  g.seconds = .001;
  g.step(.01);
  check(g.lives == 3);
  for (auto &m : level.traffic)
    if (m.row == 8) {
      g.delay = 0;
      g.row = 8;
      g.x = 10;
      while (g.x < 17 && std::any_of(
                             level.traffic.begin(), level.traffic.end(),
                             [&](const Mover &v) {
                               return v.row == 8 &&
                                      std::abs(v.x(g.time) - g.x) <
                                          v.width / 2 + .1;
                             }))
        g.x += .1;
      g.step(.01);
      check(g.lives == 2);
      break;
    }
  Play win = rescue(rescue(rescue(rescue(rescue(Play(level), 0), 1), 2), 3), 4);
  check(win.over() && win.saved == 31 && win.lives == 5);
  printf("All five rescues completed at %.2fs\n", win.time);
}
