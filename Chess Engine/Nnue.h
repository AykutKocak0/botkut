#pragma once
#include <cstdint>
#include <string>
#include "Types.h"

// NNUE evaluation: a (768 -> HIDDEN)x2 -> 1 perspective network with SCReLU, trained
// with bullet (github.com/jw1912/bullet, examples/botkut.rs) and stored in bullet's
// quantised format. The output is in centipawns from the side to move's point of view.
namespace Nnue {

constexpr int HIDDEN = 256;
constexpr int FEATURES = 768;
constexpr int QA = 255;
constexpr int QB = 64;
constexpr int SCALE = 400;

// Hidden layer before activation, one half per perspective (index = Color).
struct alignas(64) Accumulator {
    int16_t v[2][HIDDEN];
};

// Up to two pieces added and two removed by one move; pieces are PieceType values.
struct Delta {
    int addPiece[2], addSq[2];
    int subPiece[2], subSq[2];
    int nAdd = 0, nSub = 0;
    void add(int piece, int sq) { addPiece[nAdd] = piece; addSq[nAdd++] = sq; }
    void sub(int piece, int sq) { subPiece[nSub] = piece; subSq[nSub++] = sq; }
};

// Loads a network file. On failure the previous network (if any) stays in use.
bool load(const std::string& path, std::string& error);
// Loads the network compiled into the executable (see embed_net.py); without one,
// DEFAULT_FILE from the executable's folder, else from the working directory.
bool loadDefault(const char* argv0, std::string& error);
constexpr const char* DEFAULT_FILE = "botkut.nnue";
bool isLoaded();
const std::string& loadedPath();

// The engine evaluates with the network when one is loaded and this is on
// (UCI option "UseNNUE"); otherwise the hand-written evaluation is used.
extern bool enabled;
inline bool active() { return enabled && isLoaded(); }

void refresh(Accumulator& acc, const uint64_t pieces[12]);
void update(Accumulator& dst, const Accumulator& src, const Delta& delta);
int evaluate(const Accumulator& acc, Color sideToMove);

}  // namespace Nnue
