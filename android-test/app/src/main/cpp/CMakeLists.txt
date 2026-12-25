cmake_minimum_required(VERSION 3.22.1)

project(napoleon_webrtc_jni)

find_package(LibDataChannel CONFIG REQUIRED)

add_library(
    napoleon_webrtc_jni
    SHARED
    native-lib.cpp
    lan-client.cpp
)

target_link_options(
    napoleon_webrtc_jni
    PRIVATE
    "-Wl,-z,max-page-size=16384"
)

target_link_libraries(
    napoleon_webrtc_jni
    PRIVATE
    LibDataChannel::LibDataChannel
    android
    log
)
