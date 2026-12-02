CXX ?= g++
CXXFLAGS ?= -std=c++17 -Wall -Wextra -Werror -I../../lib/nucleo
SRC = teste_nucleo.cpp $(wildcard ../../lib/nucleo/*.cpp)

teste: $(SRC)
	$(CXX) $(CXXFLAGS) -o teste_nucleo $(SRC)
	./teste_nucleo

.PHONY: teste
