cmake_minimum_required(VERSION 3.16)
project(fw-hello VERSION 0.1.0 LANGUAGES C)

set(CMAKE_C_STANDARD 11)
set(CMAKE_C_STANDARD_REQUIRED ON)

add_executable(fw-hello main.c)
target_compile_options(fw-hello PRIVATE -Wall -Wextra -O2)

include(GNUInstallDirs)
install(TARGETS fw-hello RUNTIME DESTINATION ${CMAKE_INSTALL_BINDIR})
