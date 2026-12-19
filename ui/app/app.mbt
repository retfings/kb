///|
fn poll_timer_source() -> @services.TimerSource {
  @services.TimerSource::from_native_timer(
    start=poll_timer_start_ffi,
    cancel=poll_timer_cancel_ffi,
  )
}

///|
fn subscriptions(_model : Model) -> @moui.Subscription[Msg] {
  poll_timer_source().subscription(
    interval_ms=50.0,
    map=_frame => AgentPoll,
    key="kb.realtime.poll",
    label="Realtime agent/voice poll",
  )
}

///|
pub fn program() -> @moui.Program[Model, Msg] {
  @moui.Program::simple(init=Model::new(), update~, view~, subscriptions~)
}
