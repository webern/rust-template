//! proj: TODO describe what this library does.

#![cfg_attr(test, expect(clippy::disallowed_macros, reason = "tests assert"))]

mod cli;
mod error;
#[cfg(test)]
mod tests;

use anyhow::Context;

pub use cli::{Args, LogLevel};
pub use error::{Error, ErrorKind, Location, Result};
use error::{Traced, error};

/// Adds up the whole numbers in `text`, which are separated by whitespace.
///
/// # Errors
///
/// Fails with [`ErrorKind::InvalidInput`] if there are no numbers, if a word is not a whole number,
/// or if the sum does not fit in an `i64`.
// TODO: placeholder that shows the error handling; replace with real code.
pub fn sum(text: &str) -> Result<i64> {
    if text.trim().is_empty() {
        return Err(error!(InvalidInput, "there are no numbers to add"));
    }
    tracing::debug!(text, "adding up numbers");
    add_words(text).map_err(|e| error!(InvalidInput, source = e, "cannot add up '{text}'"))
}

fn add_words(text: &str) -> Result<i64, Traced> {
    let mut total: i64 = 0;
    for word in text.split_whitespace() {
        let number: i64 = word
            .parse()
            .with_context(|| format!("'{word}' is not a whole number"))?;
        total = total.checked_add(number).context("the sum is too large")?;
    }
    Ok(total)
}

#[cfg(test)]
mod test {
    use super::*;

    #[test]
    fn sum_adds_the_numbers() {
        assert_eq!(sum("1 2\n-4").ok(), Some(-1));
    }

    #[test]
    fn sum_rejects_bad_input() {
        for text in ["", "1 two", "9223372036854775807 1"] {
            let kind = sum(text).err().map(|e| e.kind());
            assert_eq!(kind, Some(ErrorKind::InvalidInput), "{text}");
        }
    }
}
