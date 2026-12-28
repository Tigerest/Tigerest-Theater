# The native pages without the client: a tool for whoever works on them, and what their tests run on.
qt_add_executable(native_pages_preview main.cpp FakeHost.cpp FakeHost.h Pictures.cpp Pictures.h Player.cpp Player.h Meter.h)
set_target_properties(native_pages_preview PROPERTIES CXX_STANDARD 20 CXX_STANDARD_REQUIRED ON WIN32_EXECUTABLE OFF MACOSX_BUNDLE OFF)
target_link_libraries(native_pages_preview PRIVATE tigerest_native)
target_compile_definitions(native_pages_preview PRIVATE NOMINMAX NATIVE_QML_DIR="${CMAKE_SOURCE_DIR}/src/ui/native" PREVIEW_DIR="${CMAKE_CURRENT_SOURCE_DIR}")
if(MSVC)
  target_compile_options(native_pages_preview PRIVATE /utf-8)
endif()
if(APPLE)
  target_link_libraries(native_pages_preview PRIVATE "-framework ApplicationServices")
endif()
file(GLOB _shaders CONFIGURE_DEPENDS ${CMAKE_SOURCE_DIR}/resources/shaders/*.qsb)
qt_add_resources(native_pages_preview native_shaders PREFIX /shaders BASE ${CMAKE_SOURCE_DIR}/resources/shaders FILES ${_shaders})
file(GLOB _art CONFIGURE_DEPENDS ${CMAKE_SOURCE_DIR}/native/home-art/*)
qt_add_resources(native_pages_preview native_art PREFIX /web-client/extension BASE ${CMAKE_SOURCE_DIR}/native FILES ${_art})
# Finds Qt's plugins and QML modules when it is started by hand; its libraries have to be in the PATH.
# A system's own Qt needs no such file, and an empty prefix would mean the folder of the program.
if(NOT "${QTROOT}" STREQUAL "")
  file(GENERATE OUTPUT $<TARGET_FILE_DIR:native_pages_preview>/qt.conf CONTENT "[Paths]\nPrefix=${QTROOT}\n")
endif()
# Without graphics: no script error, and what the parts do when they are used.
add_test(NAME test_native_pages_kit COMMAND native_pages_preview --packed --page kit --size 1600x1000 --api null --works --script ${CMAKE_CURRENT_SOURCE_DIR}/kit.json)
add_test(NAME test_native_pages_stage COMMAND native_pages_preview --packed --samples ${CMAKE_CURRENT_SOURCE_DIR}/stage --size 1600x900 --api null --works --script ${CMAKE_CURRENT_SOURCE_DIR}/stage.json)
add_test(NAME test_native_pages_focus COMMAND native_pages_preview --packed --page ${CMAKE_CURRENT_SOURCE_DIR}/Behind.qml --samples ${CMAKE_CURRENT_SOURCE_DIR}/stage --size 1600x900 --api null --works --script ${CMAKE_CURRENT_SOURCE_DIR}/stage-focus.json)
add_test(NAME test_native_pages_tour COMMAND native_pages_preview --packed --samples ${CMAKE_SOURCE_DIR}/tests/fixtures/native-pages/home --size 1600x700 --api null --works --script ${CMAKE_CURRENT_SOURCE_DIR}/stage-tour.json)
# Libraries without an index, which lie over the page of the web page: what they read and play, deleted and unloved items, and every way out of them and back.
add_test(NAME test_native_pages_library COMMAND native_pages_preview --packed --samples ${CMAKE_CURRENT_SOURCE_DIR}/library --size 1440x860 --latency 30 --api null --works --script ${CMAKE_CURRENT_SOURCE_DIR}/library.json)
# As narrow as a phone: a list whose later part cannot be read, where a directory begins and how it is found again, and the photos of an album under a finger, the keys and the mouse.
foreach(_name library-torn library-places library-photos)
  if(NOT (APPLE AND _name STREQUAL library-photos))      # a Mac has no touch screen
    add_test(NAME test_native_pages_${_name} COMMAND native_pages_preview --packed --samples ${CMAKE_CURRENT_SOURCE_DIR}/library --size 420x860 --latency 30 --api null --works --script ${CMAKE_CURRENT_SOURCE_DIR}/${_name}.json)
    set_tests_properties(test_native_pages_${_name} PROPERTIES TIMEOUT 60 ENVIRONMENT "QT_QPA_PLATFORM=offscreen")
  endif()
endforeach()
set_tests_properties(test_native_pages_kit test_native_pages_stage test_native_pages_focus test_native_pages_tour test_native_pages_library PROPERTIES TIMEOUT 60 ENVIRONMENT "QT_QPA_PLATFORM=offscreen")
# Steps that are misspelt have to fail, or a test would check less than it says.
foreach(_wrong mistyped-key mistyped-word)
  add_test(NAME test_native_pages_${_wrong} COMMAND native_pages_preview --packed --page kit --size 800x600 --api null --script ${CMAKE_CURRENT_SOURCE_DIR}/${_wrong}.json)
  set_tests_properties(test_native_pages_${_wrong} PROPERTIES WILL_FAIL TRUE TIMEOUT 60 ENVIRONMENT "QT_QPA_PLATFORM=offscreen")
endforeach()
# With the garbage collector at every allocation: code compiled by qmlcachegen never came back from it (src/ui/native/CMakeLists.txt).
add_test(NAME test_native_pages_collected COMMAND native_pages_preview --packed --samples ${CMAKE_SOURCE_DIR}/tests/fixtures/native-pages/work/journey --size 1600x900 --latency 30 --api null --works --script ${CMAKE_CURRENT_SOURCE_DIR}/collected.json)
set_tests_properties(test_native_pages_collected PROPERTIES TIMEOUT 120 ENVIRONMENT "QT_QPA_PLATFORM=offscreen;QV4_MM_AGGRESSIVE_GC=1")
# The poster wall: what the mouse does, what the keys do, its states, from the posters to the list and back, somebody quick and careless, and a narrow window; its list, the panel of the filters, also on a phone held sideways, the schedule;
# its menus where every answer takes a second and a half, and what the marks on the posters say; double clicks while the page changes. wall-again, home-again and work-again: where the keys are, and whether it is seen, on the way back to a page and when something was read after all.
foreach(_steps wall:1440x860 wall-keys:1440x860 wall-states:1440x860 wall-turn:1440x860 wall-careless:1440x860 wall-narrow:420x860 wall-low:1280x480 wall-list:1600x900 wall-filter:1600x900 wall-filter-low:640x360 wall-schedule:1600x900
    wall-menus:1440x860:--latency:1500 wall-marks:1440x860 wall-doubled:1440x860 wall-again:1440x860 wall-pointer:1440x860)
  string(REPLACE ":" ";" _steps ${_steps})
  list(GET _steps 0 _name)
  list(GET _steps 1 _size)
  list(REMOVE_AT _steps 0 1)      # what is left: further options
  add_test(NAME test_native_pages_${_name} COMMAND native_pages_preview --packed --samples ${CMAKE_SOURCE_DIR}/tests/fixtures/native-pages/wall --size ${_size} ${_steps} --api null --works --script ${CMAKE_CURRENT_SOURCE_DIR}/${_name}.json)
  set_tests_properties(test_native_pages_${_name} PROPERTIES TIMEOUT 120 ENVIRONMENT "QT_QPA_PLATFORM=offscreen")
endforeach()
# Newer data while the panel of the filters is open: its options and what is chosen follow. The films, whose studios are others once the backend has answered.
add_test(NAME test_native_pages_wall-newer COMMAND native_pages_preview --packed --samples ${CMAKE_SOURCE_DIR}/tests/fixtures/native-pages/wall/films --size 1600x900 --api null --works --script ${CMAKE_CURRENT_SOURCE_DIR}/wall-newer.json)
set_tests_properties(test_native_pages_wall-newer PROPERTIES TIMEOUT 120 ENVIRONMENT "QT_QPA_PLATFORM=offscreen")
# The home: what the mouse does, what is broadcast today told once and then changed, also with the motion off (home-still), a day without anything and who keeps its place (home-quiet), who sleeps beside the buttons and never on them (home-nap), what the keys do, its ways to a work and back with its states, the big picture that
# turns by itself and comes to rest, a library chosen while the upper row is read again, a work that goes while it has the focus, another program in front for a while, a narrow window and a very wide one, and
# somebody quick and careless, also where every answer takes a second and a half, and the menus there. Then what changes under way: the width of the window, a page and a row
# that get shorter while they glide, works and banners in another order (home-changes), and what is told late, all at once or while the pages are covered (home-told).
foreach(_steps home:1600x900 home-today:1600x900 home-quiet:1600x900 home-nap:1600x900 home-today-off:1600x900:--motion:off home-still:1600x900 home-changes:1600x900 home-told:1600x900 home-keys:1600x900 home-states:1600x900 home-turning:1600x900 home-chosen:1600x900 home-gone:1000x900 home-returned:1000x900 home-again:1600x900 home-narrow:420x860 home-careless:1600x900 home-slow:1600x900:--latency:1500 home-menus:1600x900:--latency:1500 home-wide:3840x2160 home-pointer:1600x900)
  string(REPLACE ":" ";" _steps ${_steps})
  list(GET _steps 0 _name)
  list(GET _steps 1 _size)
  list(REMOVE_AT _steps 0 1)
  add_test(NAME test_native_pages_${_name} COMMAND native_pages_preview --packed --samples ${CMAKE_SOURCE_DIR}/tests/fixtures/native-pages/home --size ${_size} ${_steps} --api null --works --script ${CMAKE_CURRENT_SOURCE_DIR}/${_name}.json)
  set_tests_properties(test_native_pages_${_name} PROPERTIES TIMEOUT 180 ENVIRONMENT "QT_QPA_PLATFORM=offscreen")
endforeach()
# The work page and the episode page: with the pointer, with the keyboard and the remote, and a touchpad that goes on
# running when the page changes. Then somebody in a hurry: opening and going back at once, everything pressed again
# and again, keys held down, the window resized while something flies, answers that take 1.5 s (with the menus, which
# open before Emby has answered), answers that do not come, a work of which nothing is ever heard, and a narrow window.
# The same work in more than one visit (work-visits); a way back over more works than are kept (work-deep); several things told in one message, and a logo that is not there (work-told); a button that the maid lies over (work-maid);
# the poster that turns into the large picture on its way, at every opening, and goes when that page is left (work-flight).
foreach(_steps work:journey:30 work-keys:journey:30 work-wheel:journey:30 work-careless:journey:30 work-hammered:journey:30 work-held:journey:30 work-resized:journey:30
    work-slow:journey:1500 work-menus:journey:1500 work-failed:failed:30 work-lost:journey:30 work-again:journey:30 work-narrow:season:30 work-pointer:journey:30 work-bare:bare:30
    work-visits:journey:30 work-deep:journey:30 work-told:journey:30 work-layout:journey:30 work-maid:movie:30 work-flight:journey:30)
  string(REPLACE ":" ";" _steps ${_steps})
  list(GET _steps 0 _name)
  list(GET _steps 1 _sample)
  list(GET _steps 2 _latency)
  add_test(NAME test_native_pages_${_name} COMMAND native_pages_preview --packed --samples ${CMAKE_SOURCE_DIR}/tests/fixtures/native-pages/work/${_sample} --size 1600x900 --latency ${_latency} --api null --works --script ${CMAKE_CURRENT_SOURCE_DIR}/${_name}.json)
  set_tests_properties(test_native_pages_${_name} PROPERTIES TIMEOUT 120 ENVIRONMENT "QT_QPA_PLATFORM=offscreen")
endforeach()
if(NOT APPLE)
  # A touchpad that tells no phase but parts of a notch, as on Windows, and wheels that tilt: over a row, over the schedule, and while the page changes.
  # Then a touch screen, which a Mac has not: two fingers zoom over all that scrolls, one still scrolls. In a window as narrow as a phone: what a finger
  # chose in the home stays, and one that is held asks for the menu; the words of the schedule and of a season in the strip, and how they go again.
  foreach(_steps home-wheel:home:1600x900 wall-wheel:wall:700x860 home-pinch:home:1600x900 wall-pinch:wall:1440x860 work-pinch:work/journey:1600x900 home-touch:home:420x860 schedule-touch:wall:360x700 strip-touch:wall:1440x900)
    string(REPLACE ":" ";" _steps ${_steps})
    list(GET _steps 0 _name)
    list(GET _steps 1 _sample)
    list(GET _steps 2 _size)
    add_test(NAME test_native_pages_${_name} COMMAND native_pages_preview --packed --samples ${CMAKE_SOURCE_DIR}/tests/fixtures/native-pages/${_sample} --size ${_size} --api null --works --script ${CMAKE_CURRENT_SOURCE_DIR}/${_name}.json)
    set_tests_properties(test_native_pages_${_name} PROPERTIES TIMEOUT 120 ENVIRONMENT "QT_QPA_PLATFORM=offscreen")
  endforeach()
endif()
if(APPLE)
  # A touchpad as macOS sends it: whose a stroke is, notches after one, rows, the days of the schedule.
  add_test(NAME test_native_pages_mac_touchpad COMMAND native_pages_preview --packed --samples ${CMAKE_SOURCE_DIR}/tests/fixtures/native-pages/home --size 1000x1100 --api null --works --script ${CMAKE_CURRENT_SOURCE_DIR}/mac-touchpad.json)
  add_test(NAME test_native_pages_mac_touchpad_schedule COMMAND native_pages_preview --packed --samples ${CMAKE_SOURCE_DIR}/tests/fixtures/native-pages/wall --size 700x860 --api null --works --script ${CMAKE_CURRENT_SOURCE_DIR}/mac-touchpad-schedule.json)
  set_tests_properties(test_native_pages_mac_touchpad test_native_pages_mac_touchpad_schedule PROPERTIES TIMEOUT 60 ENVIRONMENT "QT_QPA_PLATFORM=offscreen")
endif()
