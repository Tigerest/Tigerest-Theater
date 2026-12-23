# The native pages without the client: a tool for whoever works on them, and what their tests run on.
qt_add_executable(native_pages_preview main.cpp FakeHost.cpp FakeHost.h Pictures.cpp Pictures.h Player.cpp Player.h Meter.h)
set_target_properties(native_pages_preview PROPERTIES CXX_STANDARD 20 CXX_STANDARD_REQUIRED ON WIN32_EXECUTABLE OFF MACOSX_BUNDLE OFF)
target_link_libraries(native_pages_preview PRIVATE tigerest_native)
target_compile_definitions(native_pages_preview PRIVATE NOMINMAX NATIVE_QML_DIR="${CMAKE_SOURCE_DIR}/src/ui/native" PREVIEW_DIR="${CMAKE_CURRENT_SOURCE_DIR}")
if(MSVC)
  target_compile_options(native_pages_preview PRIVATE /utf-8)
endif()
file(GLOB _shaders CONFIGURE_DEPENDS ${CMAKE_SOURCE_DIR}/resources/shaders/*.qsb)
qt_add_resources(native_pages_preview native_shaders PREFIX /shaders BASE ${CMAKE_SOURCE_DIR}/resources/shaders FILES ${_shaders})
file(GLOB _art CONFIGURE_DEPENDS ${CMAKE_SOURCE_DIR}/native/home-art/*)
qt_add_resources(native_pages_preview native_art PREFIX /web-client/extension BASE ${CMAKE_SOURCE_DIR}/native FILES ${_art})
# Finds Qt's plugins and QML modules when it is started by hand; its libraries have to be in the PATH.
file(GENERATE OUTPUT $<TARGET_FILE_DIR:native_pages_preview>/qt.conf CONTENT "[Paths]\nPrefix=${QTROOT}\n")
# Without graphics: no script error, and what the parts do when they are used.
add_test(NAME test_native_pages_kit COMMAND native_pages_preview --packed --page kit --size 1600x1000 --api null --works --script ${CMAKE_CURRENT_SOURCE_DIR}/kit.json)
add_test(NAME test_native_pages_stage COMMAND native_pages_preview --packed --samples ${CMAKE_CURRENT_SOURCE_DIR}/stage --size 1600x900 --api null --works --script ${CMAKE_CURRENT_SOURCE_DIR}/stage.json)
add_test(NAME test_native_pages_focus COMMAND native_pages_preview --packed --page ${CMAKE_CURRENT_SOURCE_DIR}/Behind.qml --samples ${CMAKE_CURRENT_SOURCE_DIR}/stage --size 1600x900 --api null --works --script ${CMAKE_CURRENT_SOURCE_DIR}/stage-focus.json)
set_tests_properties(test_native_pages_kit test_native_pages_stage test_native_pages_focus PROPERTIES TIMEOUT 60 ENVIRONMENT "QT_QPA_PLATFORM=offscreen")
# The poster wall: what the mouse does, what the keys do, its states, and a narrow window; its list, the panel of the filters, the schedule.
foreach(_steps wall:1440x860 wall-keys:1440x860 wall-states:1440x860 wall-narrow:420x860 wall-list:1600x900 wall-filter:1600x900 wall-schedule:1600x900)
  string(REPLACE ":" ";" _steps ${_steps})
  list(GET _steps 0 _name)
  list(GET _steps 1 _size)
  add_test(NAME test_native_pages_${_name} COMMAND native_pages_preview --packed --samples ${CMAKE_SOURCE_DIR}/tests/fixtures/native-pages/wall --size ${_size} --api null --works --script ${CMAKE_CURRENT_SOURCE_DIR}/${_name}.json)
  set_tests_properties(test_native_pages_${_name} PROPERTIES TIMEOUT 120 ENVIRONMENT "QT_QPA_PLATFORM=offscreen")
endforeach()
# The home: what the mouse does, what the keys do, its ways to a work and back with its states, the big picture that
# turns by itself and comes to rest, a library chosen while the upper row is read again, and a narrow window.
foreach(_steps home:1600x900 home-keys:1600x900 home-states:1600x900 home-turning:1600x900 home-chosen:1600x900 home-narrow:420x860)
  string(REPLACE ":" ";" _steps ${_steps})
  list(GET _steps 0 _name)
  list(GET _steps 1 _size)
  add_test(NAME test_native_pages_${_name} COMMAND native_pages_preview --packed --samples ${CMAKE_SOURCE_DIR}/tests/fixtures/native-pages/home --size ${_size} --api null --works --script ${CMAKE_CURRENT_SOURCE_DIR}/${_name}.json)
  set_tests_properties(test_native_pages_${_name} PROPERTIES TIMEOUT 120 ENVIRONMENT "QT_QPA_PLATFORM=offscreen")
endforeach()
# The work page and the episode page: with the pointer, with the keyboard and the remote, and a touchpad that goes on
# running when the page changes.
foreach(_steps work work-keys work-wheel)
  add_test(NAME test_native_pages_${_steps} COMMAND native_pages_preview --packed --samples ${CMAKE_SOURCE_DIR}/tests/fixtures/native-pages/work/journey --size 1600x900 --api null --works --script ${CMAKE_CURRENT_SOURCE_DIR}/${_steps}.json)
  set_tests_properties(test_native_pages_${_steps} PROPERTIES TIMEOUT 90 ENVIRONMENT "QT_QPA_PLATFORM=offscreen")
endforeach()
