cmake_minimum_required(VERSION 3.16)
project(qblocks NONE)

find_program(GO_EXECUTABLE NAMES go)
if(NOT GO_EXECUTABLE)
    message(FATAL_ERROR "Go is required to build qrlb.")
endif()
get_filename_component(REPO_DIR "${CMAKE_CURRENT_SOURCE_DIR}/.." ABSOLUTE)

set(QRLB_NAME "qrlb")
if(WIN32)
    set(QRLB_NAME "qrlb.exe")
endif()

add_subdirectory(other/install)

add_custom_target(qrlb ALL
    COMMAND "${CMAKE_COMMAND}" -E make_directory "${REPO_DIR}/bin"
    COMMAND "${GO_EXECUTABLE}" build -o "${REPO_DIR}/bin/${QRLB_NAME}" .
    WORKING_DIRECTORY "${REPO_DIR}/qrlb"
    VERBATIM)

find_program(BASH_EXECUTABLE NAMES bash)
if(BASH_EXECUTABLE)
    add_custom_target(test-all
        COMMAND "${BASH_EXECUTABLE}" "${REPO_DIR}/scripts/test-all.sh"
        VERBATIM)
endif()
