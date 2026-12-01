// status-probe (2026-11-15): src/status.cpp alone, no window, for tests/status/run.sh. Prints the status bar's
// values once at start and again on every changed():
//   state b=83 c=0 wifi=3 wired=0 bt=1 kbd=55 kc=0 mouse=-1 mc=0
#include "status.h"
#include <QCoreApplication>
#include <cstdio>

int main(int argc, char **argv)
{
    QCoreApplication app(argc, argv);
    Status s;
    auto print = [&s] {
        std::printf("state b=%d c=%d wifi=%d wired=%d bt=%d kbd=%d kc=%d mouse=%d mc=%d\n", s.battery(), s.charging(),
                    s.wifi(), s.wired(), s.bt(), s.kbdBattery(), s.kbdCharging(), s.mouseBattery(), s.mouseCharging());
        std::fflush(stdout);
    };
    QObject::connect(&s, &Status::changed, print);
    print();
    return app.exec();
}
