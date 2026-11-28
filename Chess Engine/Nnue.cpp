#include "Nnue.h"
#include <cstring>
#include <fstream>
#include <memory>
#include <vector>

#if defined(__AVX2__)
#include <immintrin.h>
#endif
#if defined(_WIN32)
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#endif

namespace Nnue {

namespace {

// Layout of bullet's quantised.bin, in file order. The file is padded with zeros up to
// a multiple of 64 bytes.
struct alignas(64) Network {
    int16_t featureWeights[FEATURES][HIDDEN];   // one row per input feature, quantised by QA
    int16_t featureBias[HIDDEN];                // QA
    int16_t outputWeights[2 * HIDDEN];          // side to move first, then the opponent; QB
    int16_t outputBias;                         // QA * QB
};
constexpr size_t NETWORK_BYTES = sizeof(int16_t) * (FEATURES * HIDDEN + HIDDEN + 2 * HIDDEN + 1);

std::unique_ptr<Network> net;
std::string netPath;

// bullet's Chess768 input, written for a fixed perspective: the perspective's own
// pieces come first, and Black sees the board mirrored vertically.
inline int featureIndex(int perspective, int piece, int sq) {
    const int color = piece >= 6 ? BLACK : WHITE;
    const int type = piece % 6;
    return (color == perspective ? 0 : 384) + 64 * type + (perspective == WHITE ? sq : sq ^ 56);
}

}  // namespace

bool enabled = true;

bool load(const std::string& path, std::string& error) {
    std::ifstream in(path, std::ios::binary);
    if (!in) {
        error = "cannot open " + path;
        return false;
    }
    std::vector<char> bytes((std::istreambuf_iterator<char>(in)), std::istreambuf_iterator<char>());
    // Exact size, or the size rounded up to 64 bytes as bullet writes it.
    const size_t padded = (NETWORK_BYTES + 63) / 64 * 64;
    if (bytes.size() != NETWORK_BYTES && bytes.size() != padded) {
        error = path + " has " + std::to_string(bytes.size()) + " bytes, expected " +
                std::to_string(padded) + " (768->" + std::to_string(HIDDEN) + "x2->1)";
        return false;
    }

    auto fresh = std::make_unique<Network>();
    const char* p = bytes.data();
    auto take = [&p](void* dst, size_t n) { std::memcpy(dst, p, n); p += n; };
    take(fresh->featureWeights, sizeof(fresh->featureWeights));
    take(fresh->featureBias, sizeof(fresh->featureBias));
    take(fresh->outputWeights, sizeof(fresh->outputWeights));
    take(&fresh->outputBias, sizeof(fresh->outputBias));

    net = std::move(fresh);
    netPath = path;
    return true;
}

bool loadDefault(const char* argv0, std::string& error) {
    std::string exe = argv0 ? argv0 : "";
#if defined(_WIN32)
    char buffer[4096];
    const unsigned long n = GetModuleFileNameA(nullptr, buffer, sizeof(buffer));
    if (n > 0 && n < sizeof(buffer)) exe.assign(buffer, n);
#endif
    const size_t slash = exe.find_last_of("/\\");
    if (slash != std::string::npos) {
        std::string ignored;
        if (load(exe.substr(0, slash + 1) + DEFAULT_FILE, ignored)) return true;
    }
    return load(DEFAULT_FILE, error);
}

bool isLoaded() { return net != nullptr; }

const std::string& loadedPath() { return netPath; }

void refresh(Accumulator& acc, const uint64_t pieces[12]) {
    for (int persp = 0; persp < 2; persp++) {
        int16_t* out = acc.v[persp];
        std::memcpy(out, net->featureBias, sizeof(acc.v[persp]));
        for (int piece = 0; piece < 12; piece++) {
            uint64_t bb = pieces[piece];
            while (bb) {
                const int sq = getLS1B(bb);
                bb &= bb - 1;
                const int16_t* w = net->featureWeights[featureIndex(persp, piece, sq)];
                for (int i = 0; i < HIDDEN; i++) out[i] += w[i];
            }
        }
    }
}

void update(Accumulator& dst, const Accumulator& src, const Delta& d) {
    for (int persp = 0; persp < 2; persp++) {
        const int16_t* s = src.v[persp];
        int16_t* o = dst.v[persp];
        const int16_t* a0 = net->featureWeights[featureIndex(persp, d.addPiece[0], d.addSq[0])];
        const int16_t* s0 = net->featureWeights[featureIndex(persp, d.subPiece[0], d.subSq[0])];
        // Every move adds one piece and removes one; captures remove a second one and
        // castling moves the rook as well. One fused pass per case lets the compiler
        // vectorise the loop.
        if (d.nAdd == 1 && d.nSub == 1) {
            for (int i = 0; i < HIDDEN; i++) o[i] = s[i] + a0[i] - s0[i];
        } else if (d.nAdd == 1 && d.nSub == 2) {
            const int16_t* s1 = net->featureWeights[featureIndex(persp, d.subPiece[1], d.subSq[1])];
            for (int i = 0; i < HIDDEN; i++) o[i] = s[i] + a0[i] - s0[i] - s1[i];
        } else {   // 2 added, 2 removed: castling
            const int16_t* a1 = net->featureWeights[featureIndex(persp, d.addPiece[1], d.addSq[1])];
            const int16_t* s1 = net->featureWeights[featureIndex(persp, d.subPiece[1], d.subSq[1])];
            for (int i = 0; i < HIDDEN; i++) o[i] = s[i] + a0[i] + a1[i] - s0[i] - s1[i];
        }
    }
}

namespace {

#if defined(__AVX2__)
// sum over i of clamp(x[i], 0, QA)^2 * w[i]. clamp(x)*w fits in 16 bits because bullet
// clips the weights to [-1.98, 1.98] (|w| <= 127 after quantising by QB), so the
// product can be formed with 16-bit multiplies and the square finished by madd.
inline __m256i screluDot(const int16_t* x, const int16_t* w, __m256i sum) {
    const __m256i zero = _mm256_setzero_si256();
    const __m256i qa = _mm256_set1_epi16(QA);
    for (int i = 0; i < HIDDEN; i += 16) {
        __m256i v = _mm256_load_si256(reinterpret_cast<const __m256i*>(x + i));
        v = _mm256_min_epi16(_mm256_max_epi16(v, zero), qa);
        const __m256i weights = _mm256_loadu_si256(reinterpret_cast<const __m256i*>(w + i));
        sum = _mm256_add_epi32(sum, _mm256_madd_epi16(_mm256_mullo_epi16(v, weights), v));
    }
    return sum;
}

inline int horizontalSum(__m256i v) {
    __m128i s = _mm_add_epi32(_mm256_castsi256_si128(v), _mm256_extracti128_si256(v, 1));
    s = _mm_add_epi32(s, _mm_shuffle_epi32(s, 0x4E));
    s = _mm_add_epi32(s, _mm_shuffle_epi32(s, 0xB1));
    return _mm_cvtsi128_si32(s);
}
#else
inline int screluDot(const int16_t* x, const int16_t* w) {
    int sum = 0;
    for (int i = 0; i < HIDDEN; i++) {
        int v = x[i] < 0 ? 0 : x[i] > QA ? QA : x[i];
        sum += v * v * w[i];
    }
    return sum;
}
#endif

}  // namespace

int evaluate(const Accumulator& acc, Color sideToMove) {
    const int16_t* us = acc.v[sideToMove];
    const int16_t* them = acc.v[sideToMove == WHITE ? BLACK : WHITE];
#if defined(__AVX2__)
    __m256i sum = _mm256_setzero_si256();
    sum = screluDot(us, net->outputWeights, sum);
    sum = screluDot(them, net->outputWeights + HIDDEN, sum);
    int output = horizontalSum(sum);
#else
    int output = screluDot(us, net->outputWeights) + screluDot(them, net->outputWeights + HIDDEN);
#endif
    // Same integer steps as bullet's reference inference (examples/simple.rs).
    output /= QA;
    output += net->outputBias;
    output *= SCALE;
    output /= QA * QB;
    return output;
}

}  // namespace Nnue
