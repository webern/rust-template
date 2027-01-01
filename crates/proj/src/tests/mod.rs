//! Tests that cross modules, and so belong to no one of them, and what the tests of several
//! modules share. A test of one module is beside it, in its `mod test`.
//!
//! When this file grows, it becomes one file per subject: `tests/<subject>.rs`, each a `mod` here.

use clap::Parser;

use crate::{Args, ErrorKind, sum};

// TODO: placeholder that shows a test of more than one module; replace with real tests.
#[test]
fn the_numbers_on_the_command_line_add_up() {
    let args = Args::try_parse_from(["proj", "3", "-5"]).expect("the arguments are valid");
    assert_eq!(sum(&args.numbers.join(" ")).ok(), Some(-2));
}

#[test]
fn an_argument_that_is_not_a_number_is_invalid_input() {
    let args = Args::try_parse_from(["proj", "3", "four"]).expect("the arguments are valid");
    let kind = sum(&args.numbers.join(" ")).err().map(|e| e.kind());
    assert_eq!(kind, Some(ErrorKind::InvalidInput));
}
