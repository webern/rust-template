//! The error type for private functions, and the way out of it into the public [`Error`].

#[cfg(doc)]
use crate::error::Error;
use crate::error::Location;

/// Any error, plus the place where `?` first turned it into a `Traced`.
///
/// Private functions return `Result<T, Traced>` when their callers do not care what kind of failure
/// it was. There is deliberately no conversion from this to [`Error`]: a public function has to
/// pick an [`ErrorKind`](crate::ErrorKind), which it does with [`error!`].
#[derive(Debug)]
pub(crate) struct Traced {
    pub(crate) error: anyhow::Error,
    pub(crate) location: Location,
}

impl<E: Into<anyhow::Error>> From<E> for Traced {
    #[track_caller]
    fn from(error: E) -> Self {
        Self {
            error: error.into(),
            location: Location::caller(),
        }
    }
}

/// Creates a public [`Error`] from the name of an [`ErrorKind`](crate::ErrorKind) and a format
/// string.
///
/// With `source = error` the new error holds `error` as its source. If that is a [`Traced`], the
/// new error also takes over its location, so that it says where the failure began.
///
/// ```ignore
/// return Err(error!(NotFound, "no user named '{name}'"));
/// read(path).map_err(|e| error!(Unavailable, source = e, "cannot read '{path}'"))?;
/// ```
macro_rules! error {
    ($kind:ident, source = $source:expr, $($message:tt)+) => {
        $crate::Error::from_traced($crate::ErrorKind::$kind, format!($($message)+), $source.into())
    };
    ($kind:ident, $($message:tt)+) => {
        $crate::Error::new($crate::ErrorKind::$kind, format!($($message)+))
    };
}
pub(crate) use error;

#[cfg(test)]
mod test {
    use super::*;
    use crate::ErrorKind;
    use anyhow::Context;
    use std::error::Error as _;
    use std::num::ParseIntError;

    fn parse(text: &str) -> Result<(i64, u32), Traced> {
        let line = line!() + 1;
        let number = text.parse::<i64>().context("bad number")?;
        Ok((number, line))
    }

    fn parse_line() -> u32 {
        parse("1").map(|(_, line)| line).unwrap_or_default()
    }

    #[test]
    fn location_is_the_first_question_mark() {
        fn outer() -> Result<(), Traced> {
            parse("x")?;
            Ok(())
        }
        let location = outer().err().map(|e| e.location);
        assert_eq!(location.map(|l| l.line), Some(parse_line()));
        assert!(location.is_some_and(|l| l.file.ends_with("src/error/traced.rs")));
    }

    #[test]
    fn error_macro_keeps_the_traced_location_and_source_chain() {
        let error =
            parse("x").map_err(|e| error!(InvalidInput, source = e, "cannot add '{}'", "x"));
        let error = error.expect_err("x is not a number");
        assert_eq!(error.kind(), ErrorKind::InvalidInput);
        assert_eq!(error.to_string(), "invalid input: cannot add 'x'");
        assert_eq!(error.location().line, parse_line());
        let context = error.source().expect("has a source");
        assert_eq!(context.to_string(), "bad number");
        let cause = context.source().expect("the context has a source");
        assert!(cause.is::<ParseIntError>());
    }

    #[test]
    fn error_macro_accepts_a_plain_error_as_the_source() {
        let cause = "x".parse::<i64>().expect_err("x is not a number");
        let (error, line) = (error!(InvalidInput, source = cause, "no"), line!());
        assert_eq!(error.location().line, line);
        assert!(error.source().is_some());
    }

    #[test]
    fn error_macro_without_a_source_uses_its_own_location() {
        let (error, line) = (error!(NotFound, "no"), line!());
        assert_eq!(error.location().line, line);
        assert!(error.source().is_none());
    }
}
