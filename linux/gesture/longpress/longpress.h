/*
    y700-longpress (wuji, 2026-11-12, owner: 「长按右键」): two fingers held still for 500 ms = a right click under the
    first one (11-13, owner: 「双指长按出右键」: one finger's long press is the app's own again, e.g. Dolphin's
    press-and-hold then drag for drag and drop between split windows).
    Most Qt Widgets and GTK apps open no context menu on a touch long press; Chrome, Firefox and some Kirigami apps
    do (they are left alone, see IgnoreClasses).

    An input filter just ahead of the one that forwards to clients (after the lock screen, screen edges, effects,
    popups, decorations and KWin's internal windows, which all see the touch first and may take it). It never
    takes a touch itself until the timer fires: the app gets the touch down and any motion live. Then:
      - TouchInputRedirection::cancel(): the app gets wl_touch.cancel (so the press is not a tap or a drag when the
        finger lifts) and KWin ignores the rest of that sequence itself;
      - a pointer move to the finger and a right button press + release, through KWin's normal pointer path.
    Not when: a third finger came down, a finger moved more than 10 logical px, a fullscreen effect is up (the
    task cards), the window is KWin's own, fullscreen (games, CarPlay) or its class is listed in
    kwinrc [Effect-y700_longpress] IgnoreClasses (comma list; prefixes ending in "*").
    A crash here takes the session down: keep it small.
*/
#pragma once

#include "effect/effect.h"
#include "input.h"

#include <QHash>
#include <QPointF>
#include <QStringList>
#include <QTimer>
#include <memory>

namespace KWin
{

class LongPressEffect;

class LongPressFilter : public InputEventFilter
{
public:
    explicit LongPressFilter(LongPressEffect *effect);
    bool touchDown(TouchDownEvent *event) override;
    bool touchMotion(TouchMotionEvent *event) override;
    bool touchUp(TouchUpEvent *event) override;
    bool touchCancel() override;

private:
    void fire();
    void reset();

    LongPressEffect *m_effect;
    QTimer m_timer;
    QHash<qint32, QPointF> m_points;   // fingers down now -> where each came down
    qint32 m_first = -1;               // the first of them: the click goes under it
    bool m_spoiled = false;            // moved, or a third finger: nothing until all are up
};

class LongPressEffect : public Effect
{
    Q_OBJECT

public:
    LongPressEffect();
    ~LongPressEffect() override;
    bool isActive() const override
    {
        return false;
    }
    void reconfigure(ReconfigureFlags flags) override;
    bool ignored(const QString &resourceClass) const;

private:
    QStringList m_ignore;
    std::unique_ptr<LongPressFilter> m_filter;
};

} // namespace KWin
