//! The public error type, and in [`traced`] the error type for private functions.

mod traced;

use std::error::Error as StdError;
use std::fmt;

pub(crate) use traced::{Traced, error};

/// The result returned by public functions in this crate.
pub type Result<T, E = Error> = std::result::Result<T, E>;

/// The error returned by public functions in this crate.
///
/// Decide what to do about an error with [`Error::kind`]. The message is for people to read and its
/// wording is not stable. The underlying cause, if there is one, is available from
/// [`source`](StdError::source), and its type is not stable either.
///
/// Errors can be constructed freely, for example to mock a failure in a test:
///
/// ```
/// use proj::{Error, ErrorKind};
///
/// let error = Error::new(ErrorKind::NotFound, "no user named 'ada'");
/// assert_eq!(error.kind(), ErrorKind::NotFound);
/// assert_eq!(error.to_string(), "not found: no user named 'ada'");
/// ```
#[derive(Debug)]
pub struct Error {
    kind: ErrorKind,
    message: String,
    source: Option<Box<dyn StdError + Send + Sync>>,
    location: Location,
}

/// A place in the source code.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
#[non_exhaustive]
pub struct Location {
    /// The path of the file. For code in this crate it is relative to the root of the crate, or to
    /// the root of the workspace when built from there.
    pub file: &'static str,
    /// The line number, starting at 1.
    pub line: u32,
}

/// What went wrong, in terms of what a caller can do about it.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
#[non_exhaustive]
pub enum ErrorKind {
    /// The caller passed something invalid. Retrying with the same input will fail again.
    InvalidInput,
    /// The thing that was asked for does not exist.
    NotFound,
    /// Something this crate depends on failed, such as the filesystem or the network. Retrying may
    /// succeed.
    Unavailable,
    /// A defect in this crate. Please report it.
    Bug,
}

impl Error {
    /// Creates an error without an underlying cause, located where this is called.
    #[track_caller]
    pub fn new(kind: ErrorKind, message: impl Into<String>) -> Self {
        Self {
            kind,
            message: message.into(),
            source: None,
            location: Location::caller(),
        }
    }

    /// Creates an error that takes over the location of `traced` and has its error as the source.
    pub(crate) fn from_traced(kind: ErrorKind, message: String, traced: Traced) -> Self {
        Self {
            kind,
            message,
            source: Some(traced.error.into()),
            location: traced.location,
        }
    }

    /// Sets the underlying cause, which is then returned by [`source`](StdError::source).
    #[must_use]
    pub fn with_source(mut self, source: impl Into<Box<dyn StdError + Send + Sync>>) -> Self {
        self.source = Some(source.into());
        self
    }

    /// What went wrong, in terms of what a caller can do about it.
    #[must_use]
    pub fn kind(&self) -> ErrorKind {
        self.kind
    }

    /// Where in the source code the error began. This is for diagnostics and is not stable.
    #[must_use]
    pub fn location(&self) -> Location {
        self.location
    }
}

impl Location {
    /// The place that called the current `#[track_caller]` function.
    #[track_caller]
    pub(crate) fn caller() -> Self {
        let caller = std::panic::Location::caller();
        let file = caller.file();
        // Cargo compiles dependencies by absolute path, which would show the home directory of
        // whoever built the program.
        let file = file
            .strip_prefix(env!("CARGO_MANIFEST_DIR"))
            .map_or(file, |rest| rest.trim_start_matches(['/', '\\']));
        Self {
            file,
            line: caller.line(),
        }
    }
}

impl fmt::Display for Location {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "{}:{}", self.file, self.line)
    }
}

// The source is left out of the message because error reporters print the whole source chain, and
// would otherwise print it twice.
impl fmt::Display for Error {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "{}: {}", self.kind, self.message)
    }
}

impl StdError for Error {
    fn source(&self) -> Option<&(dyn StdError + 'static)> {
        self.source
            .as_deref()
            .map(|source| source as &(dyn StdError + 'static))
    }
}

impl fmt::Display for ErrorKind {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(match self {
            Self::InvalidInput => "invalid input",
            Self::NotFound => "not found",
            Self::Unavailable => "unavailable",
            Self::Bug => "bug",
        })
    }
}

#[cfg(test)]
mod test {
    use super::*;
    use std::io;

    #[test]
    fn source_returns_the_held_error() {
        let cause = io::Error::new(io::ErrorKind::TimedOut, "timed out");
        let error = Error::new(ErrorKind::Unavailable, "cannot load users").with_source(cause);
        let source = error.source().and_then(|s| s.downcast_ref::<io::Error>());
        assert_eq!(source.map(io::Error::kind), Some(io::ErrorKind::TimedOut));
    }

    #[test]
    fn source_is_none_without_a_cause() {
        assert!(Error::new(ErrorKind::Bug, "oops").source().is_none());
    }

    #[test]
    fn display_leaves_out_the_source() {
        let error =
            Error::new(ErrorKind::Unavailable, "cannot load users").with_source("timed out");
        assert_eq!(error.to_string(), "unavailable: cannot load users");
    }

    #[test]
    fn error_is_send_sync_and_static() {
        fn check<T: Send + Sync + 'static>() {}
        check::<Error>();
    }
}
