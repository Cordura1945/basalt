#pragma once
#include "graphics.h"
extern "C" GRSurface* fake_front();
class FakeB : public MinuiBackend { public:
 GRSurface* Init() override; GRSurface* Flip() override; void Blank(bool) override {} void Blank(bool,DrmConnector) override {}
 bool HasMultipleConnectors() override {return false;} };
