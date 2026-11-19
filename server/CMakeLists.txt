cmake_minimum_required(VERSION 3.16)
project(zhongnan_server LANGUAGES CXX)

find_package(SQLite3 REQUIRED)
find_package(Threads REQUIRED)
find_package(Python3 REQUIRED COMPONENTS Interpreter)
find_path(JSON_INCLUDE_DIR nlohmann/json.hpp HINTS "${CMAKE_CURRENT_SOURCE_DIR}/../.local/include")
if(NOT JSON_INCLUDE_DIR)
    message(FATAL_ERROR "Place the nlohmann/json header in .local/include or supply JSON_INCLUDE_DIR")
endif()

get_filename_component(ROOT "${CMAKE_CURRENT_SOURCE_DIR}/.." ABSOLUTE)
set(RPC_PREFIX "${ROOT}/.local/grpc/usr" CACHE PATH "Extracted Ubuntu gRPC toolchain")
set(RPC_LIB "${RPC_PREFIX}/lib/x86_64-linux-gnu")
if(NOT EXISTS "${RPC_PREFIX}/bin/grpc_cpp_plugin")
    message(FATAL_ERROR "gRPC dependencies missing. Run scripts/rpc-setup.sh in Ubuntu 22.04")
endif()
set(PROTO "${ROOT}/proto/agent.proto")
set(GENERATED "${CMAKE_CURRENT_BINARY_DIR}/generated")
set(RPC_PYTHON "${ROOT}/build/rpc-python")
set(CPP_SOURCES "${GENERATED}/agent.pb.cc" "${GENERATED}/agent.grpc.pb.cc")
set(CPP_HEADERS "${GENERATED}/agent.pb.h" "${GENERATED}/agent.grpc.pb.h")
set(PYTHON_OUTPUTS "${RPC_PYTHON}/agent_pb2.py" "${RPC_PYTHON}/agent_pb2_grpc.py")
add_custom_command(
    OUTPUT ${CPP_SOURCES} ${CPP_HEADERS} ${PYTHON_OUTPUTS}
    COMMAND ${CMAKE_COMMAND} -E make_directory "${GENERATED}" "${RPC_PYTHON}"
    COMMAND ${CMAKE_COMMAND} -E env "LD_LIBRARY_PATH=${RPC_LIB}" "${RPC_PREFIX}/bin/protoc"
        "--proto_path=${ROOT}/proto" "--cpp_out=${GENERATED}" "--grpc_out=${GENERATED}"
        "--plugin=protoc-gen-grpc=${RPC_PREFIX}/bin/grpc_cpp_plugin"
        "--python_out=${RPC_PYTHON}" "--grpc_python_out=${RPC_PYTHON}"
        "--plugin=protoc-gen-grpc_python=${RPC_PREFIX}/bin/grpc_python_plugin" "${PROTO}"
    DEPENDS "${PROTO}"
    VERBATIM)

add_executable(zhongnan_server src/main.cpp src/reactor.cpp src/quest.cpp src/agent_client.cpp
    ${CPP_SOURCES} ${CPP_HEADERS} ${PYTHON_OUTPUTS})
target_compile_features(zhongnan_server PRIVATE cxx_std_17)
set_target_properties(zhongnan_server PROPERTIES CXX_EXTENSIONS OFF)
target_include_directories(zhongnan_server SYSTEM PRIVATE "${JSON_INCLUDE_DIR}" "${RPC_PREFIX}/include" "${GENERATED}")
target_link_options(zhongnan_server PRIVATE "LINKER:-rpath-link,${RPC_LIB}")
target_link_libraries(zhongnan_server PRIVATE SQLite::SQLite3 Threads::Threads
    "${RPC_LIB}/libgrpc++.so" "${RPC_LIB}/libgrpc.so" "${RPC_LIB}/libgpr.so" "${RPC_LIB}/libprotobuf.so")
target_compile_options(zhongnan_server PRIVATE -Wall -Wextra -Wpedantic)
# Match the mutex layout of the prebuilt, non-ASan Ubuntu gRPC libraries.
# Project sources remain instrumented when built with -fsanitize=address.
target_compile_definitions(zhongnan_server PRIVATE GRPC_ASAN_SUPPRESSED)

include(CTest)
if(BUILD_TESTING)
    add_test(NAME backend_smoke COMMAND "${Python3_EXECUTABLE}" -B
        "${ROOT}/scripts/backend-smoke.py" "$<TARGET_FILE:zhongnan_server>")
    add_test(NAME legacy_ping COMMAND "${Python3_EXECUTABLE}" -B
        "${ROOT}/scripts/smoke.py" "$<TARGET_FILE:zhongnan_server>")
    add_test(NAME model_adapter COMMAND "${CMAKE_COMMAND}" -E env "PYTHONPATH=${ROOT}/agent"
        "${Python3_EXECUTABLE}" -B -m unittest discover -s "${ROOT}/agent/tests" -p rpc_model_test.py)
    set_tests_properties(backend_smoke legacy_ping PROPERTIES TIMEOUT 35 ENVIRONMENT
        "LD_LIBRARY_PATH=${RPC_LIB};PYTHONPATH=${ROOT}/.local/grpc-wheel:${RPC_PYTHON}:${RPC_PREFIX}/lib/python3/dist-packages;ZHONGNAN_AGENT_TIMEOUT_MS=500")
endif()
