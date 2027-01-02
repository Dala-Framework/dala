#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum StartupPhase {
    Idle,
    Preparing,
    Starting,
    Started,
    Failed,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum StartDecision {
    Start,
    AlreadyStarted,
    AlreadyFailed(String),
    InProgress,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct StartupState {
    pub phase: StartupPhase,
    pub error: Option<String>,
}

impl StartupState {
    pub fn new() -> Self { Self { phase: StartupPhase::Idle, error: None } }

    pub fn begin(&mut self) -> StartDecision {
        match self.phase {
            StartupPhase::Idle => { self.phase = StartupPhase::Preparing; self.error = None; StartDecision::Start }
            StartupPhase::Preparing | StartupPhase::Starting => StartDecision::InProgress,
            StartupPhase::Started => StartDecision::AlreadyStarted,
            StartupPhase::Failed => StartDecision::AlreadyFailed(self.error.clone().unwrap_or_else(|| "unknown".to_string())),
        }
    }

    pub fn mark_starting(&mut self) -> Result<(), String> {
        if self.phase != StartupPhase::Preparing { return Err(format!("invalid transition from {:?}", self.phase)); }
        self.phase = StartupPhase::Starting; Ok(())
    }
    pub fn mark_started(&mut self) -> Result<(), String> {
        if self.phase != StartupPhase::Starting { return Err(format!("invalid transition from {:?}", self.phase)); }
        self.phase = StartupPhase::Started; Ok(())
    }
    pub fn mark_failed(&mut self, err: String) -> Result<(), String> {
        if self.phase != StartupPhase::Preparing && self.phase != StartupPhase::Starting { return Err(format!("invalid transition from {:?}", self.phase)); }
        self.error = Some(err); self.phase = StartupPhase::Failed; Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn single_shot_and_idempotent() {
        let mut s = StartupState::new();
        assert_eq!(s.begin(), StartDecision::Start);
        assert_eq!(s.begin(), StartDecision::InProgress);
        s.mark_starting().unwrap();
        s.mark_started().unwrap();
        assert_eq!(s.begin(), StartDecision::AlreadyStarted);
    }
    #[test]
    fn failure_is_reported() {
        let mut s = StartupState::new();
        assert_eq!(s.begin(), StartDecision::Start);
        s.mark_failed("boom".to_string()).unwrap();
        assert_eq!(s.begin(), StartDecision::AlreadyFailed("boom".to_string()));
    }
}
