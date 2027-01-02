// Independently enumerate two timed Kung Fu input windows without a console.
// Build beside the private libkungfu.a. See AttackWindows.md.
#include "game.h"

#include <array>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <fstream>
#include <iostream>
#include <map>
#include <stdexcept>
#include <string>
#include <string_view>
#include <tuple>
#include <unordered_map>
#include <vector>

#ifdef __APPLE__
#include <CommonCrypto/CommonDigest.h>
#else
#include <openssl/sha.h>
#endif

namespace {
using Count = __uint128_t; // 36^22 fits in 114 bits.
using Reading = std::array<uint8_t, 9>;
struct Study {
  unsigned opening, end, deadline, floor;
  std::string_view prefix;
};
constexpr Study staff{
    1734, 1756, 1959, 0,
    "81935e6b7a46eeed42cf1b0ac791c5a135dcaa98b032b47bb56cce42bd70cb20"};
constexpr Study wizard{
    9875, 9895, 10075, 3,
    "fdbb556495341ba753ac7d23c7b84cdc21fc2c453033b2b04af4dba12b1d8709"};

std::string decimal(Count v) {
  std::string digits;
  do {
    digits.push_back(static_cast<char>('0' + v % 10));
    v /= 10;
  } while (v != 0);
  return {digits.rbegin(), digits.rend()};
}

struct Hash {
  size_t operator()(const KfState &s) const {
    // Equal RAM only identifies candidates for the full comparison below.
    return std::hash<std::string_view>{}(
        std::string_view(reinterpret_cast<const char *>(s.ram), sizeof s.ram));
  }
};
auto registers(const KfState &s) {
  return std::tie(s.row, s.pc, s.sp, s.a, s.x, s.y, s.p);
}
struct Equal {
  bool operator()(const KfState &a, const KfState &b) const {
    return registers(a) == registers(b) &&
           std::memcmp(a.ram, b.ram, sizeof a.ram) == 0;
  }
};
using Frontier = std::unordered_map<KfState, Count, Hash, Equal>;

void step(const KfImage &image, KfState &state, uint8_t pad) {
  if (kf_step(&image, &state, pad) != 0)
    throw std::runtime_error("step failed near row " +
                             std::to_string(state.row));
}

KfState boot(const Study &trial, const KfImage &image, const char *filename) {
  std::ifstream input(filename, std::ios::binary);
  std::vector<uint8_t> pads(trial.opening);
  if (!input.read(reinterpret_cast<char *>(pads.data()), pads.size()))
    throw std::runtime_error("recording ends before the window");
  uint8_t digest[32];
#ifdef __APPLE__
  CC_SHA256(pads.data(), static_cast<CC_LONG>(pads.size()), digest);
#else
  SHA256(pads.data(), pads.size(), digest);
#endif
  char hex[65];
  for (unsigned i = 0; i < 32; ++i)
    std::snprintf(hex + 2 * i, 3, "%02x", unsigned(digest[i]));
  if (trial.prefix != hex)
    throw std::runtime_error("wrong P1 prefix");
  KfState state{};
  kf_reset(&state);
  for (auto pad : pads)
    step(image, state, pad);
  return state;
}

void run(const Study &trial, const KfImage &image, const char *filename) {
  Frontier states{{boot(trial, image, filename), 1}};
  Count rejected = 0, schedules = 1;
  uint64_t steps = 0;

  for (unsigned frame = trial.opening + 1; frame <= trial.end; ++frame) {
    Frontier next;
    std::map<Reading, Count> distribution;
    rejected *= 36;
    schedules *= 36;
    for (const auto &[state, paths] : states) {
      for (unsigned horizontal : {0, 64, 128})
        for (unsigned vertical : {0, 16, 32})
          for (unsigned buttons = 0; buttons < 4; ++buttons) {
            KfState child = state;
            step(image, child,
                 static_cast<uint8_t>(horizontal | vertical | buttons));
            ++steps;
            const auto &r = child.ram;
            unsigned x = unsigned(r[0xd4]) + 256 * unsigned(r[0xe5]);
            if (child.row != frame || r[0x50] != 1 || r[0x51] != 2 ||
                r[0x5f] != trial.floor || x < 80 || x > 1712)
              throw std::runtime_error(
                  "inspect an unexpected transition on row " +
                  std::to_string(frame));
            distribution[{r[0xd4], r[0xe5], r[0x49e], r[0x67], r[0x23],
                          r[0x4a6], r[0x4a5], r[0x69], r[0x68]}] += paths;
            // Check the farthest permitted position instead of rounding time.
            unsigned oriented = trial.floor == 0 ? 1792 - x : x;
            if (oriented * 256 + r[0x49e] + 288 * (trial.deadline - frame) <
                1713 * 256)
              rejected += paths;
            else
              next[child] += paths;
          }
    }
    Count total = rejected;
    for (const auto &item : next)
      total += item.second;
    if (total != schedules)
      throw std::runtime_error("lost a controller prefix on row " +
                               std::to_string(frame));
    for (const auto &[fields, count] : distribution) {
      std::cout << frame;
      for (auto field : fields)
        std::cout << ',' << unsigned(field);
      std::cout << ',' << decimal(count) << '\n';
    }
    std::cerr << "row " << frame << ": " << next.size() << " states after "
              << steps << " transitions\n";
    states.swap(next);
  }
  if (!states.empty())
    throw std::runtime_error("a continuation still fits the deadline");
  std::cerr << decimal(rejected)
            << " schedules excluded under ordinary continuation rules\n";
}
} // namespace

int main(int argc, char **argv) {
  try {
    if (argc != 3)
      throw std::runtime_error("usage: native-windows ROM INPUT.pads");
    KfImage image;
    if (kf_load(&image, argv[1]) != 0)
      throw std::runtime_error("expected the pinned US cartridge");
    std::cout
        << "row,x_lo,x_hi,fraction,walk,lock,health,boss,action,pose,paths\n";
    run(staff, image, argv[2]);
    run(wizard, image, argv[2]);
    return 0;
  } catch (const std::exception &e) {
    std::cerr << e.what() << '\n';
    return 1;
  }
}
