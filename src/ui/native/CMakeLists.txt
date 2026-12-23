# The native pages as a library of their own: the client, native_pages_preview and the tests link it.
# It knows nothing of the rest of the client.
#
# The pages (kit/, home/, wall/, work/) are picked up by their names, so a new .qml file needs no change
# here. They reach each other by folder (import "../kit"), so that the preview can load them from the
# disk; the C++ types come from `import Tigerest.Native`.
file(GLOB NATIVE_SRCS CONFIGURE_DEPENDS ${CMAKE_CURRENT_SOURCE_DIR}/*.cpp ${CMAKE_CURRENT_SOURCE_DIR}/*.h)
file(GLOB_RECURSE NATIVE_QML CONFIGURE_DEPENDS RELATIVE ${CMAKE_CURRENT_SOURCE_DIR} ${CMAKE_CURRENT_SOURCE_DIR}/*.qml)
file(GLOB_RECURSE NATIVE_JS CONFIGURE_DEPENDS RELATIVE ${CMAKE_CURRENT_SOURCE_DIR} ${CMAKE_CURRENT_SOURCE_DIR}/*.js)

set_source_files_properties(kit/Theme.qml kit/Ui.qml PROPERTIES QT_QML_SINGLETON_TYPE TRUE)
# Names like HomePage would otherwise be types of the module, beside the ones found by folder.
set_source_files_properties(${NATIVE_QML} PROPERTIES QT_QML_SKIP_QMLDIR_ENTRY TRUE)

qt_add_qml_module(tigerest_native STATIC
  URI Tigerest.Native
  VERSION 1.0
  NO_PLUGIN
  RESOURCE_PREFIX /
  TARGET_PATH native
  QML_FILES ${NATIVE_QML} ${NATIVE_JS}
  RESOURCES kit/qmldir
  SOURCES ${NATIVE_SRCS}
  OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/native-module
  DEPENDENCIES QtQuick
)
# Byte code only, no C++ for the bindings. Qt 6.9.3 never comes back from marking a value in compiled code when it is
# a map or a list that holds another one (QQmlPrivate::AOTCompiledContext::mark), and that is what all our data looks
# like: once the garbage collector ran in such a moment, the whole client stood still. Test: test_native_pages_collected.
set_target_properties(tigerest_native PROPERTIES CXX_STANDARD 20 CXX_STANDARD_REQUIRED ON QT_QMLCACHEGEN_ARGUMENTS "--only-bytecode")
target_include_directories(tigerest_native PUBLIC ${CMAKE_CURRENT_SOURCE_DIR} PRIVATE ${CMAKE_SOURCE_DIR}/src)
# GuiPrivate: rhi/qrhi.h, for the textures and materials.
target_link_libraries(tigerest_native PUBLIC Qt6::Core Qt6::Gui Qt6::GuiPrivate Qt6::Network Qt6::Qml Qt6::Quick)
if(MSVC)
  target_compile_options(tigerest_native PRIVATE /utf-8)
  target_compile_definitions(tigerest_native PRIVATE NOMINMAX _USE_MATH_DEFINES)
endif()
