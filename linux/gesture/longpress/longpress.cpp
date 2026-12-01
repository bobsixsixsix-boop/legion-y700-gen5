#include "longpress.h"

#include "effect/effecthandler.h"
#include "input_event.h"
#include "main.h"
#include "pointer_input.h"
#include "touch_input.h"
#include "wayland/seat.h"
#include "wayland_server.h"
#include "window.h"

#include <KConfigGroup>
#include <QDBusConnection>
#include <QDBusMessage>
#include <chrono>
#include <linux/input-event-codes.h>
#include <time.h>

namespace KWin
{

static constexpr int HoldMs = 500;
static constexpr qreal Slop = 10;   // logical px

// the dock comes up while something is dragged, so it can be dropped on an app (y700-shellbar dragging(); owner,
// 11-13: 「长按的时候 dock 栏也出现，这样选目标应用比较好」). Asynchronous: no shellbar = nothing happens
static void shellDragging(bool on)
{
    QDBusMessage m = QDBusMessage::createMethodCall(QStringLiteral("fyi.y700.Shellbar"), QStringLiteral("/Shellbar"),
                                                    QStringLiteral("fyi.y700.Shellbar"), QStringLiteral("dragging"));
    m << on;
    QDBusConnection::sessionBus().send(m);   // no reply wanted
}

static std::chrono::microseconds nowUs()
{
    timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);   // KWin's input timestamps are CLOCK_MONOTONIC
    return std::chrono::microseconds(qint64(ts.tv_sec) * 1000000 + ts.tv_nsec / 1000);
}

LongPressFilter::LongPressFilter(LongPressEffect *effect)
    : InputEventFilter(InputFilterOrder::InputMethod)   // inserted after InternalWindow, before Forward
    , m_effect(effect)
{
    m_timer.setSingleShot(true);
    m_timer.setInterval(HoldMs);
    QObject::connect(&m_timer, &QTimer::timeout, [this] { fire(); });
}

void LongPressFilter::reset()
{
    m_timer.stop();
}

bool LongPressFilter::touchDown(TouchDownEvent *event)
{
    // the first finger starts afresh: an earlier filter (edge swipe, gesture) can eat a touchUp, and stale points
    // would block every later long press (wuji 11-13). KWin counts the new point before the filters run.
    if (!input()->touch() || input()->touch()->touchPointCount() <= 1) {
        reset();
        m_points.clear();
        m_spoiled = false;
        m_first = event->id;
    }
    m_points.insert(event->id, event->pos);
    reset();
    if (m_points.size() == 2 && !m_spoiled) {
        m_timer.start();
    } else if (m_points.size() > 2) {
        m_spoiled = true;
    }
    return false;
}

bool LongPressFilter::touchMotion(TouchMotionEvent *event)
{
    const auto it = m_points.constFind(event->id);
    if (it != m_points.cend() && (event->pos - *it).manhattanLength() > Slop) {
        reset();
        m_spoiled = true;   // a two finger scroll or pinch
    }
    return false;
}

bool LongPressFilter::touchUp(TouchUpEvent *event)
{
    reset();
    m_points.remove(event->id);
    if (event->id == m_first) {
        m_first = m_points.isEmpty() ? -1 : m_points.cbegin().key();
    }
    if (m_points.isEmpty()) {
        m_spoiled = false;
    }
    return false;
}

bool LongPressFilter::touchCancel()
{
    reset();
    m_points.clear();
    m_spoiled = false;
    return false;
}

void LongPressFilter::fire()
{
    const QPointF pos = m_points.value(m_first, m_points.isEmpty() ? QPointF() : m_points.cbegin().value());
    m_spoiled = true;   // one click per hold
    if (effects->hasActiveFullScreenEffect() || !input()->touch() || !input()->pointer()) {
        return;
    }
    Window *w = input()->findToplevel(pos);
    if (!w || w->isInternal() || w->isFullScreen() || m_effect->ignored(w->resourceClass())) {
        return;
    }
    input()->touch()->cancel();   // calls our touchCancel too
    PointerInputRedirection *p = input()->pointer();
    const auto t = nowUs();
    p->processMotionAbsolute(pos, t);
    p->processFrame();
    p->processButton(BTN_RIGHT, PointerButtonState::Pressed, t);
    p->processFrame();
    p->processButton(BTN_RIGHT, PointerButtonState::Released, t);
    p->processFrame();
}

LongPressEffect::LongPressEffect()
{
    reconfigure(ReconfigureAll);
    m_filter = std::make_unique<LongPressFilter>(this);
    input()->installInputEventFilter(m_filter.get());
    // with only the touch screen, KWin takes the seat's pointer capability away: clients then have no wl_pointer
    // and the right click goes nowhere (wuji 11-13; it worked on 11-12 only because a test mouse was plugged in).
    // Keep it on; connected after KWin's own handler, so this runs last. Tablet mode is decided apart from it.
    if (waylandServer()) {
        waylandServer()->seat()->setHasPointer(true);
        connect(input(), &InputRedirection::hasPointerChanged, this, [](bool) {
            waylandServer()->seat()->setHasPointer(true);
        });
        connect(waylandServer()->seat(), &SeatInterface::dragStarted, this, [] { shellDragging(true); });
        connect(waylandServer()->seat(), &SeatInterface::dragEnded, this, [] { shellDragging(false); });
    }
}

LongPressEffect::~LongPressEffect()
{
    if (input()) {
        input()->uninstallInputEventFilter(m_filter.get());
        if (waylandServer()) {
            waylandServer()->seat()->setHasPointer(input()->hasPointer());
        }
    }
}

void LongPressEffect::reconfigure(ReconfigureFlags)
{
    // browsers and Kirigami-style apps do their own long press; the y700 shell surfaces have their own (dock pin);
    // wiliwili is touch-first
    static const QString defaults = QStringLiteral(
        "google-chrome,chromium*,firefox*,org.mozilla.firefox,y700-*,wiliwili,dev.f-io.livi,org.kde.plasma.mobile*");
    const KConfigGroup g = kwinApp()->config()->group(QStringLiteral("Effect-y700_longpress"));
    m_ignore = g.readEntry("IgnoreClasses", defaults).split(QLatin1Char(','), Qt::SkipEmptyParts);
}

bool LongPressEffect::ignored(const QString &resourceClass) const
{
    for (const QString &c : m_ignore) {
        const QString e = c.trimmed();
        if (e.endsWith(QLatin1Char('*')) ? resourceClass.startsWith(e.chopped(1)) : resourceClass == e) {
            return true;
        }
    }
    return false;
}

} // namespace KWin
