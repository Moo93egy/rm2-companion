//! When the sleep dashboard is drawn again.
//!
//! Nothing runs while the tablet sleeps, and ordinary timers don't count that
//! time. So the wall clock is looked at every few seconds, and the dashboard is
//! drawn again soon after the tablet wakes, when midnight or noon has passed,
//! and otherwise every ten minutes.

use chrono::{DateTime, NaiveDate, Timelike};
use chrono_tz::Tz;
use std::time::{Duration, SystemTime};

/// How often the clock is looked at, in time spent awake.
pub const CHECK_EVERY: Duration = Duration::from_secs(10);
/// Seconds between drawings while nothing else happens.
const REGULAR: i64 = 10 * 60;
/// The wall clock running this many seconds ahead of the time spent awake
/// means the tablet slept (or the clock was changed).
const SLEPT: i64 = 30;
/// Quick tries when something could not be fetched, as Wi-Fi takes a while to
/// come back after waking.
const QUICK_TRIES: u8 = 12;

/// When something was fetched or made, by the wall clock, which goes on during
/// sleep.
#[derive(Clone, Copy)]
pub struct Made {
    pub at: SystemTime,
    expired: bool,
}

impl Made {
    pub fn now() -> Made {
        Made { at: SystemTime::now(), expired: false }
    }

    /// Whether it is younger than the limit and not marked as old. A clock that
    /// was set back makes everything old.
    pub fn fresh(&self, limit: Duration) -> bool {
        !self.expired && self.at.elapsed().is_ok_and(|age| age < limit)
    }

    /// Mark as old, so it is fetched again. It stays usable if that fails.
    pub fn expire(&mut self) {
        self.expired = true;
    }
}

#[derive(Debug, PartialEq)]
pub enum Due {
    /// Draw, using what is held if it is still fresh
    Draw,
    /// Fetch weather and appointments anew, then draw
    Fetch,
}

/// The date and the half of the day, which change at midnight and at noon.
type Half = (NaiveDate, bool);

#[derive(Default)]
pub struct Schedule {
    /// Wall clock seconds at the last look
    looked: i64,
    /// Wall clock seconds at the last drawing
    drawn: i64,
    half: Option<Half>,
    quick_tries: u8,
}

impl Schedule {
    /// Whether to draw now. `awake` is the time spent awake since the last look.
    pub fn look(&mut self, now: DateTime<Tz>, awake: Duration) -> Option<Due> {
        let time = now.timestamp();
        let half = (now.date_naive(), now.hour() >= 12);
        let before = self.half.replace(half);
        let asleep = time - self.looked - awake.as_secs() as i64;
        self.looked = time;
        let Some(before) = before else {
            self.quick_tries = QUICK_TRIES;
            return Some(Due::Draw);
        };
        if before != half || asleep.abs() > SLEPT {
            self.quick_tries = QUICK_TRIES;
            return Some(Due::Fetch);
        }
        (self.quick_tries > 0 || time - self.drawn >= REGULAR).then_some(Due::Draw)
    }

    /// Note a drawing. `complete` is false if something could not be fetched.
    pub fn drew(&mut self, time: i64, complete: bool) {
        self.drawn = time;
        self.quick_tries = if complete { 0 } else { self.quick_tries.saturating_sub(1) };
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use chrono::TimeZone;
    use chrono_tz::Europe::Oslo;

    const TICK: Duration = CHECK_EVERY;

    fn at(day: u32, hour: u32, minute: u32, second: u32) -> DateTime<Tz> {
        Oslo.with_ymd_and_hms(2026, 11, day, hour, minute, second).unwrap()
    }

    /// A schedule that drew successfully at the given moment.
    fn drawn_at(now: DateTime<Tz>) -> Schedule {
        let mut schedule = Schedule::default();
        assert_eq!(schedule.look(now, Duration::ZERO), Some(Due::Draw));
        schedule.drew(now.timestamp(), true);
        schedule
    }

    #[test]
    fn draws_every_ten_minutes_while_awake() {
        let mut schedule = drawn_at(at(27, 9, 0, 0));
        assert_eq!(schedule.look(at(27, 9, 0, 10), TICK), None);
        let mut drawings = 0;
        for second in (20..=1200).step_by(10) {
            let now = at(27, 9, 0, 0) + chrono::Duration::seconds(second);
            if schedule.look(now, TICK) == Some(Due::Draw) {
                schedule.drew(now.timestamp(), true);
                drawings += 1;
            }
        }
        assert_eq!(drawings, 2);
    }

    #[test]
    fn fetches_when_midnight_or_noon_passes() {
        let mut schedule = drawn_at(at(27, 11, 59, 55));
        assert_eq!(schedule.look(at(27, 12, 0, 5), TICK), Some(Due::Fetch));
        let mut schedule = drawn_at(at(27, 23, 59, 55));
        assert_eq!(schedule.look(at(28, 0, 0, 5), TICK), Some(Due::Fetch));
    }

    #[test]
    fn fetches_soon_after_waking() {
        // A night asleep: ten seconds awake, eleven hours on the wall clock
        let mut schedule = drawn_at(at(27, 19, 0, 0));
        assert_eq!(schedule.look(at(28, 6, 0, 0), TICK), Some(Due::Fetch));
        // A short sleep within the same half of the day counts too
        let mut schedule = drawn_at(at(27, 9, 0, 0));
        assert_eq!(schedule.look(at(27, 9, 5, 0), TICK), Some(Due::Fetch));
    }

    #[test]
    fn a_slow_drawing_is_not_taken_for_sleep() {
        let mut schedule = drawn_at(at(27, 9, 0, 0));
        assert_eq!(schedule.look(at(27, 9, 2, 0), Duration::from_secs(120)), None);
    }

    #[test]
    fn tries_again_soon_but_not_for_ever() {
        let mut schedule = drawn_at(at(27, 19, 0, 0));
        let mut now = at(28, 6, 0, 0);
        assert_eq!(schedule.look(now, TICK), Some(Due::Fetch));
        let mut tries = 0;
        loop {
            schedule.drew(now.timestamp(), false);
            now += chrono::Duration::seconds(10);
            if schedule.look(now, TICK).is_none() {
                break;
            }
            tries += 1;
            assert!(tries < 100);
        }
        assert_eq!(tries, usize::from(QUICK_TRIES) - 1);
        // Success ends the quick tries at once
        let mut schedule = drawn_at(at(27, 19, 0, 0));
        assert_eq!(schedule.look(at(28, 6, 0, 0), TICK), Some(Due::Fetch));
        schedule.drew(at(28, 6, 0, 0).timestamp(), true);
        assert_eq!(schedule.look(at(28, 6, 0, 10), TICK), None);
    }

    #[test]
    fn age_is_counted_by_the_wall_clock() {
        let mut made = Made { at: SystemTime::now() - Duration::from_secs(3600), expired: false };
        assert!(!made.fresh(Duration::from_secs(900)));
        assert!(made.fresh(Duration::from_secs(7200)));
        made.expire();
        assert!(!made.fresh(Duration::from_secs(7200)));
        let ahead = Made { at: SystemTime::now() + Duration::from_secs(3600), expired: false };
        assert!(!ahead.fresh(Duration::from_secs(900)));
    }
}
