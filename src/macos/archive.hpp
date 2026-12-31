#pragma once
#include <algorithm>
#include <cstdint>
#include <fstream>
#include <map>
#include <stdexcept>
#include <string>
#include <vector>

struct Bytes : std::vector<uint8_t> {
  using vector::vector;
  uint16_t word(size_t p) const { return at(p) | (at(p + 1) << 8); }
  uint32_t num(size_t p) const {
    return word(p) | (uint32_t(word(p + 2)) << 16);
  }
  std::string name(size_t p) const {
    std::string n;
    while (at(p) && n.size() < 128)
      n += char(at(p++));
    if (at(p))
      throw std::runtime_error("Invalid resource name");
    return n.substr(n.find_last_of("/\\") + 1);
  }
};

inline Bytes readFile(const std::string &path, size_t limit) {
  std::ifstream f(path, std::ios::binary | std::ios::ate);
  if (!f || size_t(f.tellg()) > limit)
    throw std::runtime_error("Cannot read " + path);
  Bytes b(size_t(f.tellg()));
  f.seekg(0);
  if (!f.read((char *)b.data(), b.size()))
    throw std::runtime_error("Short read");
  return b;
}

// PowerPacker streams are consumed from the end, least significant bit first.
inline Bytes unpack(const Bytes &b) {
  if (b.size() < 12 || b.num(0) != 0x30325050)
    throw std::runtime_error("Missing PP20 header");
  size_t p = b.size() - 4, bit = b.back();
  Bytes out((b[p] << 16) | (b[p + 1] << 8) | b[p + 2]);
  size_t pos = out.size();
  auto bits = [&](unsigned n) {
    if (n > 24 || bit + n > (p - 8) * 8)
      throw std::runtime_error("Bad PP20 stream");
    unsigned v = 0;
    while (n--) {
      v = (v << 1) | ((b[p - 1 - bit / 8] >> (bit % 8)) & 1);
      ++bit;
    }
    return v;
  };
  auto run = [&](unsigned n, size_t len) {
    unsigned k;
    do {
      k = bits(n);
      len += k;
    } while (k == (1u << n) - 1);
    return len;
  };
  while (pos) {
    if (!bits(1)) {
      size_t n = run(2, 1);
      if (n > pos)
        throw std::runtime_error("Bad literal count");
      while (n--)
        out[--pos] = bits(8);
      if (!pos)
        break;
    }
    unsigned i = bits(2);
    size_t off = bits(i == 3 && !bits(1) ? 7 : b[4 + i]);
    size_t n = i == 3 ? run(3, 5) : i + 2;
    if (n > pos || off >= out.size() - pos)
      throw std::runtime_error("Bad match");
    while (n--) {
      out[pos - 1] = out[pos + off];
      --pos;
    }
  }
  return out;
}

struct Archive {
  Bytes data;
  std::map<std::string, std::vector<int>> remaps;
  std::map<std::string, std::pair<size_t, size_t>> entries;
  explicit Archive(const std::string &dir)
      : data(readFile(dir + "/frogpsx.mwd", 64 << 20)) {
    auto exe = readFile(dir + "/frogger.exe", 4 << 20);
    constexpr size_t table = 746 * 32;
    size_t base = 0;
    for (size_t i = 0; i + table + 128 < exe.size(); i += 4)
      if (exe.num(i) == table && exe.name(i + table) == "FIXE_VRAM.VLO") {
        base = i;
        break;
      }
    if (!base)
      throw std::runtime_error("Unsupported PC resource index");
    for (size_t i = base; i < base + table; i += 32) {
      size_t offset = size_t(exe.num(i + 12)) * 2048, length = exe.num(i + 24);
      if (!offset || !length)
        continue; // WAD children have no independent sectors
      if (offset + length > data.size())
        throw std::runtime_error("Truncated MWD");
      auto name = exe.name(base + exe.num(i));
      entries[name] = {offset, length};
      // November 1997 PC executable, Map_library entries are 36 bytes.
      if (base == 0x86dc0 && name.size() == 8 && name.substr(4) == ".MAP") {
        for (size_t j = 0x7c478 - 24 * 36; j <= 0x7c478 + 35 * 36; j += 36) {
          if (exe.num(j) != (i - base) / 32)
            continue;
          size_t raw = exe.num(j + 8) - 0x401a00u;
          if (raw + 512 <= exe.size())
            for (int t = 0; t < 256; t++)
              remaps[name].push_back(exe.word(raw + 2 * t));
          break;
        }
      }
    }
  }
  Bytes load(const std::string &key) const {
    auto r = entries.at(key);
    Bytes b(data.begin() + r.first, data.begin() + r.first + r.second);
    return b.num(0) == 0x30325050 ? unpack(b) : b;
  }
};
