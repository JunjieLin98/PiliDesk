#ifndef PILIDESK_PRESENTATION_WATCH_H_
#define PILIDESK_PRESENTATION_WATCH_H_

namespace pilidesk {

// A white sample is only a symptom. No budget, frame callback, or elapsed
// time on its own should ever cause a warning or restart a running player.
enum class Sample { kUnknown, kWhite, kOther };
enum class Action { kStop, kSample, kOffer, kExplain };

class PresentationWatch {
 public:
  // Ignore queued timers while Windows suspends presentation. Two samples
  // separated by display sleep cannot confirm a continuously white client.
  bool SetDisplay(bool on) {
    if (on == display_on_) return false;
    display_on_ = on;
    if (!on && phase_ == Phase::kConfirm) phase_ = Phase::kFirst;
    return on && phase_ != Phase::kIdle;
  }
  bool active() const { return display_on_ && phase_ != Phase::kIdle; }

  Action Observe(Sample sample) {
    if (!display_on_) return Action::kStop;
    const Phase current = phase_;
    phase_ = Phase::kIdle;
    if (sample != Sample::kWhite) return Action::kStop;
    switch (current) {
      case Phase::kFirst:
        phase_ = Phase::kConfirm;
        return Action::kSample;
      case Phase::kConfirm:
        return Action::kOffer;
      case Phase::kAfterRedraw:
        return Action::kExplain;
      case Phase::kIdle:
        return Action::kStop;
    }
    return Action::kStop;
  }

  void RedrawRequested() { phase_ = Phase::kAfterRedraw; }

 private:
  enum class Phase { kFirst, kConfirm, kAfterRedraw, kIdle };
  bool display_on_ = true;
  Phase phase_ = Phase::kFirst;
};

}  // namespace pilidesk
#endif
