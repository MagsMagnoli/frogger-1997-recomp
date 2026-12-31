#include "retro.hpp"
#include "campaign.hpp"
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
  for (int i = 1; i <= 5; i++) {
    Retro level(a.load("ORG" + std::to_string(i) + ".MAP"));
    printf("Retro %d: %zu movers\n", i, level.traffic.size());
    fflush(stdout);
    Play win =
        rescue(rescue(rescue(rescue(rescue(Play(level), 0), 1), 2), 3), 4);
    check(win.over() && win.saved == 31 && win.lives == 5);
    printf("All five rescues completed at %.2fs\n", win.time);
  }
  for (int k = 5; k < int(stages.size()); k++) {
    auto key = std::string(stages[k].code) + ".MAP";
    Field f(a.load(key), a.remaps.at(key));
    Quest q(f);
    int bridges = 0;
    for (auto c : f.terrain)
      bridges += c.kind == Field::Bridge;
    printf("%s %zu patrols, %d pads ", key.c_str(), f.patrols.size(), bridges);
    fflush(stdout);
    for (int round = 0; round < 5; round++) {
      int goal = 0;
      while (q.saved & (1 << goal))
        goal++;
      auto dist = f.distances(f.goals[goal], false);
      check(dist[f.spawn] < 10000000);
      // Try each legal hop and wait on a time grid, retaining the nearest
      // states. All simulated moves use the same collision code as the app.
      std::vector<Quest> active{q};
      bool found = false;
      for (int tick = 0; tick < 6 * f.limit && !found; tick++) {
        std::map<int, Quest> next;
        for (auto state : active) {
          for (int dir = 0; dir < 5; dir++) {
            auto g = state;
            if (dir < 4) {
              int j = f.neighbors(g.pos)[dir];
              if (!f.safe(j))
                continue;
              g.move(j % f.w - g.pos % f.w, j / f.w - g.pos / f.w);
            }
            for (int r = 0; r < 17; r++)
              g.step(.01);
            if (g.lives < 5)
              continue;
            if (g.saved != q.saved) {
              q.saved = g.saved;
              q.time = g.time;
              q.delay = g.delay;
              found = true;
              break;
            }
            next.emplace(g.pos, g);
          }
          if (found)
            break;
        }
        active.clear();
        std::vector<std::pair<int, int>> rank;
        for (auto &p : next)
          rank.push_back({dist[p.first], p.first});
        std::sort(rank.begin(), rank.end());
        for (auto &p : rank) {
          active.push_back(next.at(p.second));
          if (active.size() == 12)
            break;
        }
      }
      check(found);
    }
    printf("mask %d\n", q.saved);
    check(q.saved == 31);
    fflush(stdout);
  }
}
