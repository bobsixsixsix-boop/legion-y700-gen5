// y700-longpress effect factory. Wayland only.
#include "longpress.h"

#include "wayland_server.h"

namespace KWin
{
KWIN_EFFECT_FACTORY_SUPPORTED(LongPressEffect, "metadata.json", return waylandServer() != nullptr;)
}

#include "main.moc"
