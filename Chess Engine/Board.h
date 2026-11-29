#pragma once
#include <stdint.h>
#include "Types.h"
#include "Nnue.h"
#include <string>
#include <vector>

class Board{
public:
    Board();
    void clear();
    void setupStartingBoard();
    void parseFEN(const std::string& fen);
    // FEN of the current position. The board does not track the move number, so
    // the last field counts moves since the position was set up (startpos: exact).
    std::string toFEN() const;
    // Fast setup for the tuner: sets pieces, side to move, castling and en passant
    // only. The hash keys and the move history are NOT set, so the board can be
    // evaluated (with the pawn hash disabled) but not searched.
    void loadForEval(const uint64_t pieces[12], Color stm, int castling, int ep);

    Color sideToMove;
    int enPassantSq;
    int castlingRights;

    // Makes a pseudo-legal move. Returns false (with the move already taken back)
    // if it leaves the own king in check.
    bool makeMove(Move move);
    void unmakeMove(Move move);
    void makeNullMove();
    void unmakeNullMove();
    bool isLegalMove(Move move);
    uint64_t perft(int depth);

    uint64_t getOccupancy(Color color) const;
    uint64_t getPieceBB(PieceType pT) const;
    int getPieceType(int sq) const;
    int getKingSquare(Color color) const;
    uint64_t getZobristKey() const;
    uint64_t getPawnKey() const;
    // Half-moves since the last capture or pawn move (the fifty-move rule counter).
    int getFiftyMoveClock() const { return movesWithoutHalf; }

    bool isInCheck() const;
    // True if the current position has occurred `occurrences` times in total since
    // the last irreversible move. The search uses 2 (the first repetition counts as
    // a draw: waiting for the third lets a winning side walk into a threefold it
    // cannot see in time); game adjudication uses 3.
    bool isRepetition(int occurrences = 2) const;
    bool isZugzwang() const;
    bool isEndGame() const;
    int getPhase() const;
    // Static exchange evaluation of a move: true if, after the best sequence of
    // recaptures on its target square (either side may stop), it wins >= threshold.
    bool seeGE(const Move& move, int threshold) const;

    // Side to move's point of view: NNUE when a network is active, else the hand-written eval.
    int evaluate() const;
    // Recomputes the NNUE accumulator of the current position from scratch (no-op
    // while the network is not active). The search calls it at the root, so the
    // incremental updates below it always start from a correct accumulator.
    void refreshAccumulator();
    // K+B+N vs K: evaluated by the hand-written eval even when the network is active.
    bool isBishopKnightVsKing() const;
    // Debug: true if the incrementally updated accumulator equals a fresh one.
    bool accumulatorMatchesRefresh() const;

private:
    int movesWithoutHalf;
    uint64_t zobristKey;
    uint64_t pawnKey;

    // One entry per position since setup: the position's key, and the state needed
    // to take back the move that left it.
    int historyCount;
    uint64_t historyStack[1024];
    GameState stateStack[1024];
    GameState gameState;

    int whiteKingSq;
    int blackKingSq;
    int boardArray[64];
    uint64_t piecesBB[12];
    uint64_t colorBB[3];
    void updateOccupancy();
    void setupBoardArray();
    void updateCastlingRights(int fromSq, int toSq);
    void updateKingSquares(Color color, int sq);
    void initZobristKey();
    void initPawnKey();

    // NNUE accumulators, one per ply since setup (same indexing limits as historyStack).
    // Allocated on the first refresh, so boards that never use the network (tuner,
    // perft) stay small and cheap to copy. accTop moves with every make/unmake.
    static constexpr int ACC_STACK_SIZE = 1024;
    std::vector<Nnue::Accumulator> accStack;
    int accTop = 0;
    void pushAccumulator(const Move& move);
};
