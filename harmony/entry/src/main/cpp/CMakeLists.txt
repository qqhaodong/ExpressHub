cmake_minimum_required(VERSION 3.18)
project(expressocr LANGUAGES CXX)
add_library(expressocr SHARED recognizer.cpp)
target_compile_features(expressocr PRIVATE cxx_std_17)
target_compile_definitions(expressocr PRIVATE HAVE_CONFIG_H)
target_compile_options(expressocr PRIVATE -fexceptions -fvisibility=hidden -fstack-protector-strong)
target_include_directories(expressocr PRIVATE "${OCR_DIR}/tesseract" "${OCR_DIR}/tesseract/include"
    "${OCR_DIR}/tesseract-5.5.1/include" "${OCR_DIR}/out/include")
target_link_libraries(expressocr PRIVATE "${OCR_DIR}/tesseract/libtesseract.a"
    "${OCR_DIR}/out/lib/libleptonica.a" libace_napi.z.so)
target_link_options(expressocr PRIVATE -Wl,--exclude-libs,ALL -Wl,-z,relro,-z,now -Wl,-z,max-page-size=16384 -Wl,--no-undefined -s)
