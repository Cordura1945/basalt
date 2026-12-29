#!/usr/bin/env python3
"""Tests the part of bootanimation that waits for the audio service and plays the boot sound.

Compiles the class from audioplay.cpp with a simulated audio service and a simulated thread, which
only runs when complete() or join() is called. That proves the order of the steps, not that the
tablet plays the sound. Written by ChatGPT for a review (December 2026), with small additions.

Usage: BASE=<frameworks/base with the patches> python3 -m unittest tests/test_boot_sound.py
"""
import os
import subprocess
import tempfile
import unittest
from pathlib import Path

STUBS = r"""
#include <cstdint>
#include <cstdio>
#include <memory>
#include <vector>
#include <string>
using namespace std;
#define ALOGD(...)
#define ALOGW(...)
#define PRIORITY_NORMAL 0
static bool allowed=true, ready=false, broken=false, player=false, playing=false, crashed=false;
static int waited=0, active=0;
bool playSoundsAllowed(){ return allowed; }
void simulatedSleep(int usec){ waited+=usec/1000; }
#define usleep simulatedSleep
using String16 = string;
struct Manager {
    void* checkService(const String16&) { return ready ? this : nullptr; }
};
Manager* defaultServiceManager() { static Manager instance; return &instance; }
struct Thread {
    inline static Thread* current=nullptr;
    bool running=false, stopping=false;
    Thread(bool){}
    virtual ~Thread() = default;
    virtual bool threadLoop()=0;
    int run(const char*,int) { current=this; running=true; ++active; return 0; }
    void requestExit() { stopping=true; }
    bool exitPending() const { return stopping; }
    bool isRunning() const { return running; }
    void complete() { if (running) { threadLoop(); running=false; --active; } }
    int join() { complete(); return 0; }
    int requestExitAndWait() { requestExit(); return join(); }
};
template<class T> struct sp : shared_ptr<T> {
    using shared_ptr<T>::shared_ptr;
    using shared_ptr<T>::operator=;
    sp& operator=(T* p) { this->reset(p); return *this; }
    void clear(){this->reset();}
};
template<class T> using Vector=vector<T>;
namespace android {
    struct BootAnimation {
        struct Animation { struct Part { uint8_t* audioData=nullptr; int audioLength=0; }; };
        struct Callbacks {
            virtual void init(const Vector<Animation::Part>&) {}
            virtual void playPart(int,const Animation::Part&,int) {}
            virtual bool finishPart(int) { return false; }
            virtual void shutdown() {}
        };
    };
}
namespace audioplay {
    // A player that could not be created completely is there, but using it would crash.
    bool create(const uint8_t*,int) { player=true; return !broken; }
    bool playClip(const uint8_t*,int) { crashed|=player && broken; playing=player; return player; }
    void setPlaying(bool val) { playing=val; }
    void destroy() { crashed|=active>1 || (active && !broken); player=false; }
}
"""

MAIN = r"""
int main(int argc,char** argv){
    if(argc!=2) return 2;
    string mode=argv[1];
    AudioAnimationCallbacks cb;
    uint8_t b=0;
    Vector<Animation::Part> parts(3);
    parts[1]={&b,1};
    if(mode=="muted") allowed=false;
    cb.init(parts);
    if(mode=="muted") return Thread::current==nullptr && cb.finishPart(0) ? 0 : 11;
    auto* thread=Thread::current;
    if(!thread || cb.finishPart(0)) return 12;
    if(mode=="ready" || mode=="timeout") {
        ready=mode=="ready";
        thread->complete();
        if(!cb.finishPart(0) || cb.finishPart(2)) return 13;
        if(!ready && waited!=30000) return 14;
        cb.playPart(1,parts[1],0);
        if(playing!=ready) return 15;
        cb.shutdown();
        return 0;
    }
    if(mode=="broken") {
        ready=broken=true;
        thread->complete();
        if(!cb.finishPart(0)) return 17;
        cb.playPart(1,parts[1],0);
        cb.shutdown();
        return crashed || playing || player ? 18 : 0;
    }
    // The boot ends during part 0. No thread may be left, also when the sound was turned off
    // in the meantime or part 1 isn't played.
    if(mode=="changed") allowed=false;
    if(mode!="skipped") cb.playPart(1,parts[1],0);
    cb.shutdown();
    bool still_running=active!=0;
    printf("active_after_shutdown=%d, playing=%d\n",int(still_running),int(playing));
    return still_running || playing || crashed ? 16 : 0;
}
"""


@unittest.skipUnless("BASE" in os.environ, "BASE is not set")
class BootSound(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        tmp = tempfile.TemporaryDirectory()
        cls.addClassCleanup(tmp.cleanup)
        source = (Path(os.environ["BASE"]) / "cmds/bootanimation/audioplay.cpp").read_text()
        start = source.index("class InitAudioThread : public Thread")
        code = source[start:source.index("} // namespace", start)]
        program = Path(tmp.name) / "test.cpp"
        program.write_text(STUBS + code + MAIN)
        cls.program = program.with_suffix("")
        subprocess.run(["g++", "-std=c++17", program, "-o", cls.program], check=True, timeout=60)

    def test_cases(self):
        for case in ("ready", "muted", "timeout", "exit", "changed", "skipped", "broken"):
            with self.subTest(case):
                result = subprocess.run([self.program, case], capture_output=True, text=True, timeout=10)
                self.assertEqual(result.returncode, 0, result.stdout + result.stderr)


if __name__ == "__main__":
    unittest.main()
