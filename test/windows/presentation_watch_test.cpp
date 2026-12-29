// From a Visual Studio x64 developer shell at the repository root, run
// cl /std:c++17 /EHsc /Iwindows/runner test/windows/presentation_watch_test.cpp
// then run presentation_watch_test.exe.
#include "presentation_watch.h"

#include <cassert>

int main() {
  using namespace pilidesk;
  PresentationWatch healthy;
  assert(healthy.Observe(Sample::kOther) == Action::kStop);
  assert(healthy.Observe(Sample::kWhite) == Action::kStop);
  PresentationWatch interrupted;
  assert(interrupted.Observe(Sample::kWhite) == Action::kSample);
  assert(interrupted.Observe(Sample::kUnknown) == Action::kStop);
  PresentationWatch transient;
  assert(transient.Observe(Sample::kWhite) == Action::kSample);
  assert(transient.Observe(Sample::kOther) == Action::kStop);
  PresentationWatch stuck;
  assert(stuck.Observe(Sample::kWhite) == Action::kSample);
  assert(stuck.Observe(Sample::kWhite) == Action::kOffer);
  assert(stuck.Observe(Sample::kWhite) == Action::kStop);
  stuck.RedrawRequested();
  assert(stuck.Observe(Sample::kWhite) == Action::kExplain);
  assert(stuck.Observe(Sample::kWhite) == Action::kStop);
  stuck.RedrawRequested();
  assert(stuck.Observe(Sample::kOther) == Action::kStop);
  assert(stuck.Observe(Sample::kWhite) == Action::kStop);
  // A powered-off desktop can have a paused compositor. It is not evidence
  // that a visible window is broken. Only a pending check resumes on wake.
  PresentationWatch sleeping;
  assert(!sleeping.SetDisplay(false));
  assert(sleeping.Observe(Sample::kWhite) == Action::kStop);
  assert(sleeping.SetDisplay(true));
  assert(!sleeping.SetDisplay(true));
  assert(sleeping.Observe(Sample::kWhite) == Action::kSample);
  assert(!sleeping.SetDisplay(false));
  assert(sleeping.SetDisplay(true));
  assert(sleeping.Observe(Sample::kWhite) == Action::kSample);
  assert(sleeping.Observe(Sample::kOther) == Action::kStop);
  assert(!sleeping.SetDisplay(false));
  assert(!sleeping.SetDisplay(true));
  sleeping.RedrawRequested();
  assert(!sleeping.SetDisplay(false));
  assert(sleeping.Observe(Sample::kWhite) == Action::kStop);
  assert(sleeping.SetDisplay(true));
  assert(sleeping.Observe(Sample::kOther) == Action::kStop);
  return 0;
}
