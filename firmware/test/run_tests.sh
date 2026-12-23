#!/usr/bin/env bash
# Host test suite for the glove firmware logic. Works from any directory.
set -euo pipefail
cd "$(dirname "$0")"
python3 ../../protocol/gen_cpp_vectors.py > generated_vectors.h
g++ -std=gnu++17 -Wall -I. -DGLOVE_ENABLE_WIFI=1 -o sim sim_glove.cpp
./sim
