# y700-longpress: KWin effect plugin, touch long-press = right click. See longpress.h. Build on the tablet against the
# installed kwin-dev (must match the running KWin exactly; rerun install.sh after every KWin upgrade). Same recipe as
# y700-osk/kwin-gate.
cmake_minimum_required(VERSION 3.24)
project(y700-longpress LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 23)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)
list(APPEND CMAKE_AUTOMOC_MACRO_NAMES KWIN_EFFECT_FACTORY_SUPPORTED)

find_package(ECM 6.0 REQUIRED NO_MODULE)
set(CMAKE_MODULE_PATH ${ECM_MODULE_PATH})
include(KDEInstallDirs)
include(KDECMakeSettings)   # without it kcoreaddons_add_plugin builds a static plugin (no .so)
find_package(Qt6 6.8 REQUIRED COMPONENTS Core Gui DBus Widgets OpenGL)
find_package(KF6 REQUIRED COMPONENTS CoreAddons Config)
find_package(KWin REQUIRED COMPONENTS kwineffects)

kcoreaddons_add_plugin(y700_longpress SOURCES main.cpp longpress.cpp INSTALL_NAMESPACE "kwin/effects/plugins")
target_compile_definitions(y700_longpress PRIVATE QT_NO_KEYWORDS)
target_link_libraries(y700_longpress PRIVATE KWin::kwin Qt6::Core Qt6::Gui Qt6::DBus KF6::CoreAddons KF6::ConfigCore)
