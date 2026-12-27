cmake_minimum_required(VERSION 3.22)
project(TigerestPages LANGUAGES C CXX OBJC OBJCXX)
if(NOT IOS)
    message(FATAL_ERROR "Configure with the iOS kit's bin/qt-cmake")
endif()

find_package(Qt6 6.9 REQUIRED COMPONENTS Core Gui Network Qml QmlModels QmlWorkerScript Quick QuickTemplates2)
if(QT6_IS_SHARED_LIBS_BUILD OR NOT TARGET Qt6::QIOSIntegrationPlugin)
    message(FATAL_ERROR "TigerestPages needs a static Qt for iOS kit with QIOSIntegrationPlugin")
endif()
qt_standard_project_setup(REQUIRES 6.9)
add_subdirectory(../../mobile mobile)

# UIKit owns main() and the run loop. Build the Qt portion as a separate
# framework so its static plugins never change the Swift app's entry point.
qt_add_library(TigerestPages SHARED TigerestPages.h TigerestPages.mm PageRelay.h)
if(TIGEREST_PAGES_SOURCES)
    # Xcode copies this resource to the root of the flat iOS framework. It
    # follows the binary through Embed Frameworks, including Release builds.
    set(stamp "${CMAKE_CURRENT_BINARY_DIR}/TigerestSources.sha256")
    file(GENERATE OUTPUT "${stamp}" CONTENT "${TIGEREST_PAGES_SOURCES}\n")
    set_source_files_properties("${stamp}" PROPERTIES GENERATED TRUE MACOSX_PACKAGE_LOCATION Resources)
    target_sources(TigerestPages PRIVATE "${stamp}")
endif()
# Static linking leaves the privacy manifests of Qt's own frameworks behind.
set_source_files_properties(PrivacyInfo.xcprivacy PROPERTIES MACOSX_PACKAGE_LOCATION Resources)
target_sources(TigerestPages PRIVATE PrivacyInfo.xcprivacy)
if(TIGEREST_PAGES_OUTPUT)
    # Do not override the build directories of the static Qt/QML targets.
    set_property(TARGET TigerestPages PROPERTY XCODE_ATTRIBUTE_CONFIGURATION_BUILD_DIR "${TIGEREST_PAGES_OUTPUT}")
endif()
target_link_libraries(TigerestPages PRIVATE tigerest_mobile "-framework UIKit")
set_target_properties(TigerestPages PROPERTIES
    FRAMEWORK TRUE
    OBJCXX_STANDARD 20
    OBJCXX_STANDARD_REQUIRED TRUE
    MACOSX_FRAMEWORK_IDENTIFIER top.tigerest.theater.pages
    MACOSX_FRAMEWORK_SHORT_VERSION_STRING 1.0
    MACOSX_FRAMEWORK_BUNDLE_VERSION 1
    PUBLIC_HEADER TigerestPages.h
    # The Xcode generator drops options that depend on the language of a file.
    XCODE_ATTRIBUTE_CLANG_ENABLE_OBJC_ARC YES
    XCODE_ATTRIBUTE_DEFINES_MODULE YES
    XCODE_ATTRIBUTE_CLANG_ENABLE_MODULES YES
    XCODE_ATTRIBUTE_TARGETED_DEVICE_FAMILY "1,2"
    XCODE_ATTRIBUTE_PRODUCT_BUNDLE_IDENTIFIER top.tigerest.theater.pages
    XCODE_ATTRIBUTE_DYLIB_INSTALL_NAME_BASE "@rpath"
    BUILD_WITH_INSTALL_RPATH TRUE
    INSTALL_NAME_DIR "@rpath"
    BUILD_WITH_INSTALL_NAME_DIR TRUE
)
target_link_options(TigerestPages PRIVATE "LINKER:-ObjC")
qt_import_plugins(TigerestPages INCLUDE Qt6::QIOSIntegrationPlugin)
# The entry point and its pages live outside this target's source directory.
# Scan their actual imports too, including transitive Qt plugin dependencies.
set_property(TARGET TigerestPages PROPERTY QT_QML_IMPORT_SCANNER_EXTRA_ROOT_PATHS
    "${CMAKE_CURRENT_SOURCE_DIR}/../../mobile" "${CMAKE_CURRENT_SOURCE_DIR}/../../src/ui/native")
qt_add_resources(TigerestPages qt_imports PREFIX /imports FILES Imports.qml)
qt_import_qml_plugins(TigerestPages)
# Qt can silently skip the scan when the host tools are missing. Don't ship
# a framework that cannot instantiate the first Item or a template control.
get_target_property(page_libraries TigerestPages LINK_LIBRARIES)
foreach(plugin Qt6::qtquick2plugin Qt6::qtquicktemplates2plugin
               Qt6::qmlplugin Qt6::modelsplugin Qt6::workerscriptplugin)
    if(NOT plugin IN_LIST page_libraries)
        message(FATAL_ERROR "Missing ${plugin} in TigerestPages. Check Qt for iOS and its matching host qmlimportscanner.")
    endif()
endforeach()
