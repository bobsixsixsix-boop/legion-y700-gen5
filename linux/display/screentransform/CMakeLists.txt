# y700-screentransform: a copy of KWin 6.6's built-in screentransform effect (rotation crossfade), changed for wuji where
# the original draws the whole screen black (11-13). Built on the tablet against the installed kwin-dev, same recipe as
# y700-rotate. Rerun install.sh after every KWin upgrade.
cmake_minimum_required(VERSION 3.24)
project(y700-screentransform LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 23)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)
set(CMAKE_AUTORCC ON)
list(APPEND CMAKE_AUTOMOC_MACRO_NAMES KWIN_EFFECT_FACTORY_SUPPORTED)

find_package(ECM 6.0 REQUIRED NO_MODULE)
set(CMAKE_MODULE_PATH ${ECM_MODULE_PATH})
include(KDEInstallDirs)
include(KDECMakeSettings)
find_package(Qt6 6.8 REQUIRED COMPONENTS Core Gui DBus Widgets OpenGL)
find_package(KF6 REQUIRED COMPONENTS CoreAddons Config)
find_package(KWin REQUIRED COMPONENTS kwineffects)

kcoreaddons_add_plugin(y700_screentransform SOURCES main.cpp screentransform.cpp y700screentransform.qrc INSTALL_NAMESPACE "kwin/effects/plugins")
target_compile_definitions(y700_screentransform PRIVATE QT_NO_KEYWORDS)
target_link_libraries(y700_screentransform PRIVATE KWin::kwin Qt6::Core Qt6::Gui KF6::CoreAddons)
