// Reproduce the live Wizard sprint and search the timing of its last two
// inputs. Build with Headless/game.h and libkungfu.a. See WizardSprint.md.
#include "game.h"

#include <array>
#include <cstdint>
#include <cstdio>
#include <fcntl.h>
#include <fstream>
#include <iostream>
#include <map>
#include <stdexcept>
#include <string>
#include <unistd.h>
#include <vector>

#ifdef __APPLE__
#include <CommonCrypto/CommonDigest.h>
#else
#include <openssl/sha.h>
#endif

namespace {
using Pads = std::vector<uint8_t>;
constexpr uint8_t right = 128, left = 64, down = 32, up = 16;
constexpr unsigned load = 13239;
constexpr auto original =
    "97dce51ecbafd4dc807ff930daf20d704e9387c184af5834993299a56f59918f";
constexpr auto sprint =
    "57a818c5cc6c26d2c88f80cc86469865da21692c48b6e6b4e5b536f57d949026";

std::string digest(const Pads &pads) {
  std::array<uint8_t, 32> hash{};
#ifdef __APPLE__
  if (!CC_SHA256(pads.data(), static_cast<CC_LONG>(pads.size()), hash.data()))
#else
  if (!SHA256(pads.data(), pads.size(), hash.data()))
#endif
    throw std::runtime_error("cannot hash input");
  std::string result;
  for (auto v : hash) {
    constexpr char alphabet[] = "0123456789abcdef";
    result += alphabet[v >> 4];
    result += alphabet[v & 15];
  }
  return result;
}

Pads route(const char *path) {
  Pads source(14256);
  std::ifstream file(path, std::ios::binary);
  if (!file.read(reinterpret_cast<char *>(source.data()), source.size()) ||
      file.peek() != EOF || digest(source) != original)
    throw std::runtime_error("expected the two-knife 3:29.738 P1 input");
  Pads p(source.begin(), source.begin() + 9755);
  p.resize(9800, right);
  p.resize(9850, down);
  p.resize(9880, 0); // Let the missile hit now to spend less time on bonus HP.
  p.resize(11139, down);
  p.resize(11244, left);
  p.resize(11380, down);
  p.resize(11386, right);
  p.resize(11412, left);
  p.resize(11615, right);
  p.resize(11728, 0);
  p.resize(11790, right);
  p.push_back(up | right);
  p.resize(11890, right);
  p.resize(load, 0);
  // Resume the last floor on the row after its own load.
  p.insert(p.end(), source.begin() + 11468, source.end());
  if (digest(p) != sprint)
    throw std::runtime_error("reconstructed input changed");
  return p;
}

void step(const KfImage &game, KfState &state, uint8_t pad) {
  if (kf_step(&game, &state, pad) != 0)
    throw std::runtime_error("game step failed at row " +
                             std::to_string(state.row));
}

void check(const KfState &s, int address, int value) {
  if (s.ram[address] == value)
    return;
  char message[128];
  std::snprintf(message, sizeof message, "row %u at $%04X: expected %d, got %d",
                s.row, address, value, s.ram[address]);
  throw std::runtime_error(message);
}

// Fixed checkpoints are read from a new power-on replay, never written into it.
void verify(const KfImage &game, const Pads &p) {
  KfState s;
  kf_reset(&s);
  for (auto pad : p) {
    step(game, s, pad);
    if (s.row >= 9755 && s.row <= 15597)
      check(s, 0x5c, 4);
    if (s.row >= 9755 && s.row <= 11890) {
      check(s, 0x4a5, 48);
      check(s, 0x51, s.row == 11890 ? 3 : 2);
      if (s.row >= 9870)
        check(s, 0x4a6, 1);
    }
    switch (s.row) {
    case 9700:
      check(s, 0x3c, 156);
      break;
    case 9869:
      check(s, 0x4a6, 19);
      break;
    case 11380:
    case 11728:
      check(s, 0x25, 32);
      break;
    case 11407:
      check(s, 0x3c, 0);
      break;
    case 11412:
      check(s, 0x39b, 1);
      check(s, 0x38, 32);
      break;
    case 11787:
      check(s, 0x39c, 2);
      check(s, 0x90, 255);
      check(s, 0x93, 183);
      break;
    case 11790:
      check(s, 0x39b, 0);
      break;
    case 11890:
      check(s, 0xd4, 176);
      check(s, 0xe5, 6);
      break;
    case load - 1:
      check(s, 0x5f, 3);
      break;
    case load:
      check(s, 0x5f, 4);
      check(s, 0x51, 1);
      break;
    case 14699:
      check(s, 0x4a5, 255);
      break;
    case 14861:
      check(s, 0x51, 3);
      break;
    case 15597:
      check(s, 0x51, 6);
      break;
    }
  }
}

// Try all 180 schedules. Stop a losing trial at the first life loss, and
// do not infer what happens after the supplied input. Only grade floor 4.
void sweep(const KfImage &game, const Pads &p) {
  KfState root;
  kf_reset(&root);
  while (root.row < 9850)
    step(game, root, p[root.row]);
  for (bool hit : {true, false}) {
    KfState prior = root;
    while (prior.row < 11724)
      step(game, prior, !hit && prior.row < 9880 ? down : p[prior.row]);
    check(prior, 0x51, 2);
    check(prior, 0x5c, 4);
    check(prior, 0x4a6, hit ? 1 : 19);
    std::map<unsigned, unsigned> loads;
    unsigned lost = 0, other = 0;
    for (unsigned run = 11725; run <= 11733; ++run) {
      for (unsigned jump : {0u, 11787u, 11788u, 11789u, 11790u, 11791u, 11792u,
                            11793u, 11794u, 11795u}) {
        KfState s = prior;
        unsigned stairs = 0;
        while (s.row < p.size() && s.ram[0x5f] == 3 && s.ram[0x5c] == 4) {
          unsigned row = s.row + 1;
          uint8_t pad = (!stairs && row >= run) ? right : 0;
          // A zero jump row means never press Up.
          if (row == jump)
            pad |= up;
          step(game, s, pad);
          if (!stairs && s.ram[0x51] == 3 && s.ram[0x4a5] == 48)
            stairs = row;
        }
        if (s.ram[0x5c] < 4)
          ++lost;
        else if (stairs && s.ram[0x5f] == 4 && s.ram[0x51] == 1)
          ++loads[s.row];
        else
          ++other;
        if (run == 11729 && jump == 11791 && hit) {
          if (stairs != 11890 || s.row != load || s.ram[0x5f] != 4)
            throw std::runtime_error(
                "fork missed the cold replay on rows 11890 and 13239");
        }
        if (run == 11729 && (jump == 11791 || jump == 0))
          std::cout << (hit ? "take" : "avoid") << " early hit, "
                    << (jump == 11791 ? "jump" : "walk") << ": stairs "
                    << stairs << ", stopped at " << s.row << ", lives "
                    << +s.ram[0x5c] << "\n";
      }
    }
    std::cout << (hit ? "Take" : "Avoid") << " the early hit: ";
    for (auto [row, n] : loads)
      std::cout << n << (n == 1 ? " load on row " : " loads on row ") << row
                << ", ";
    std::cout << lost << " lost lives, " << other << " other outcomes\n";
  }
}

void save(const char *name, const Pads &p) {
  int fd = open(name, O_WRONLY | O_CREAT | O_EXCL, 0600);
  if (fd < 0)
    throw std::runtime_error("cannot create new private output file");
  auto n = write(fd, p.data(), p.size());
  if (close(fd) != 0 || n != static_cast<ssize_t>(p.size()))
    throw std::runtime_error("incomplete output, discard the partial file");
}
} // namespace

int main(int argc, char **argv) {
  try {
    if (argc != 3 && argc != 4)
      throw std::runtime_error(
          "usage: wizard-sprint IMAGE TWO-KNIVES.pads [NEW.pads]");
    KfImage game;
    if (kf_load(&game, argv[1]))
      throw std::runtime_error("expected the pinned US image");
    auto p = route(argv[2]);
    verify(game, p);
    std::cout << "Replayed " << p.size()
              << " rows and checked game events. P1 SHA-256 " << digest(p)
              << "\n";
    sweep(game, p);
    if (argc == 4)
      save(argv[3], p);
  } catch (const std::exception &e) {
    std::cerr << e.what() << "\n";
    return 1;
  }
}
