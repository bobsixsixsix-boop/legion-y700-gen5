// y700-screentransform effect factory (from KWin's screentransform, GPL-2.0-or-later).
#include "screentransform.h"

namespace KWin
{
KWIN_EFFECT_FACTORY_SUPPORTED(Y700ScreenTransformEffect, "metadata.json", return Y700ScreenTransformEffect::supported();)
}

#include "main.moc"
