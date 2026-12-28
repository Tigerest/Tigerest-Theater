cmake_minimum_required(VERSION 3.22)
project(TigerestQuick LANGUAGES CXX)
find_package(Qt6 6.9 REQUIRED COMPONENTS Quick QuickTemplates2 Network)
qt_standard_project_setup(REQUIRES 6.9)
set(repo "${CMAKE_CURRENT_SOURCE_DIR}/../..")
add_subdirectory("${repo}/mobile" mobile)

# QtQuickView loads the application library once and owns its QQuickView.
qt_add_executable(tigerestquick main.cpp FramePacer.cpp FramePacer.h)
target_link_libraries(tigerestquick PRIVATE tigerest_mobile)
# NDK release objects also contain debug data. Keep the upstream binaries
# byte-identical and strip the app's debug sections and symbol table before
# verification. Qt and JNI find main() and the rest in .dynsym.
target_link_options(tigerestquick PRIVATE -Wl,--strip-all)
set_target_properties(tigerestquick PROPERTIES
    QT_ANDROID_MIN_SDK_VERSION 35
    QT_ANDROID_TARGET_SDK_VERSION 36
    QT_ANDROID_COMPILE_SDK_VERSION 36
    QT_QML_ROOT_PATH "${repo}/mobile;${repo}/src/ui/native")
