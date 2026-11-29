cmake_minimum_required(VERSION 3.22.1)
project(mp3encoder C)

# 只编编码器所需的部分。解码（mpglib）我们不用，MediaCodec 负责解 AAC。
set(LAME_DIR ${CMAKE_CURRENT_SOURCE_DIR}/lame)

add_library(mp3lame STATIC
        ${LAME_DIR}/bitstream.c
        ${LAME_DIR}/encoder.c
        ${LAME_DIR}/fft.c
        ${LAME_DIR}/gain_analysis.c
        ${LAME_DIR}/id3tag.c
        ${LAME_DIR}/lame.c
        ${LAME_DIR}/newmdct.c
        ${LAME_DIR}/presets.c
        ${LAME_DIR}/psymodel.c
        ${LAME_DIR}/quantize.c
        ${LAME_DIR}/quantize_pvt.c
        ${LAME_DIR}/reservoir.c
        ${LAME_DIR}/set_get.c
        ${LAME_DIR}/tables.c
        ${LAME_DIR}/takehiro.c
        ${LAME_DIR}/util.c
        ${LAME_DIR}/vbrquantize.c
        ${LAME_DIR}/VbrTag.c
        ${LAME_DIR}/version.c)

target_include_directories(mp3lame PUBLIC
        ${LAME_DIR}
        ${CMAKE_CURRENT_SOURCE_DIR}/include)

# 整数运算 + O3，手机上转一首 4 分钟的歌几秒钟就够
# LAME 用这套宏判断「有标准 C 库」，不定义的话会把 memcpy 换成 bcopy
target_compile_definitions(mp3lame PUBLIC
        STDC_HEADERS=1 HAVE_STRCHR=1 HAVE_MEMCPY=1
        HAVE_STDINT_H=1 HAVE_INTTYPES_H=1 HAVE_ERRNO_H=1
        # glibc 的 <ieee754.h> 才有这个类型，bionic 没有，等价于 float
        ieee754_float32_t=float)

# LAME 是 90 年代的代码，默认靠隐式声明拿到 malloc/memset，新版 Clang 直接报错，
# 这里强制补上标准库头文件
target_compile_options(mp3lame PRIVATE
        -O3 -ffast-math -fno-strict-aliasing
        "SHELL:-include stdlib.h -include string.h -include math.h")

add_library(mp3jni SHARED native_mp3.c)
target_link_libraries(mp3jni mp3lame)
target_compile_options(mp3jni PRIVATE -O2)
