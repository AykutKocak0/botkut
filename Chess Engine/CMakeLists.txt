cmake_minimum_required(VERSION 3.10)
project(Botkut)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

add_executable(Botkut
    main.cpp 
    Board.cpp 
    Search.cpp 
    GenerateMoves.cpp 
    Constants.cpp
    EngineEval.cpp
    EvalParams.cpp
    Datagen.cpp
    Tuner.cpp
    TranspositionTable.cpp
    TimeManagement.cpp
    Notation.cpp
    Nnue.cpp
)

# The NNUE evaluation has an AVX2 path (and a plain fallback without it).
if(MSVC)
    target_compile_options(Botkut PRIVATE /arch:AVX2)
else()
    target_compile_options(Botkut PRIVATE -mavx2)
endif()