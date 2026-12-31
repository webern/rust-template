//! The command-line arguments.

use clap::{Parser, ValueEnum};
use tracing::level_filters::LevelFilter;

/// The arguments of the `proj` program.
// The help text comes from `about` rather than from the doc comment, which is for library users.
#[derive(Debug, Clone, PartialEq, Eq, Parser)]
#[command(version, about = "Adds up whole numbers", long_about = None)]
#[non_exhaustive]
pub struct Args {
    /// The least severe log messages to show, on stderr.
    #[arg(long, value_enum, value_name = "LEVEL", default_value_t)]
    pub log_level: LogLevel,

    /// The whole numbers to add up.
    // TODO: placeholder; replace with real arguments.
    #[arg(value_name = "NUMBER", allow_negative_numbers = true)]
    pub numbers: Vec<String>,
}

/// How much to log. Each level includes the ones before it.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, Hash, ValueEnum)]
pub enum LogLevel {
    /// Log nothing.
    Off,
    /// Failures.
    Error,
    /// Things that look wrong but do not stop the program.
    Warn,
    /// The main steps of the program.
    #[default]
    Info,
    /// Details that help to find a problem.
    Debug,
    /// Everything.
    Trace,
}

impl From<LogLevel> for LevelFilter {
    fn from(level: LogLevel) -> Self {
        match level {
            LogLevel::Off => Self::OFF,
            LogLevel::Error => Self::ERROR,
            LogLevel::Warn => Self::WARN,
            LogLevel::Info => Self::INFO,
            LogLevel::Debug => Self::DEBUG,
            LogLevel::Trace => Self::TRACE,
        }
    }
}

#[cfg(test)]
mod test {
    use super::*;
    use clap::CommandFactory;
    use clap::error::ErrorKind;

    #[test]
    fn command_definition_is_valid() {
        Args::command().debug_assert();
    }

    #[test]
    fn log_level_defaults_to_info() {
        let args = Args::try_parse_from(["proj"]).expect("no argument is required");
        assert_eq!(args.log_level, LogLevel::Info);
    }

    #[test]
    fn log_level_and_negative_numbers_are_parsed() {
        let args = Args::try_parse_from(["proj", "--log-level", "debug", "1", "-2"]);
        let args = args.expect("the arguments are valid");
        assert_eq!(args.log_level, LogLevel::Debug);
        assert_eq!(args.numbers, ["1", "-2"]);
    }

    #[test]
    fn unknown_log_level_is_rejected() {
        let error = Args::try_parse_from(["proj", "--log-level", "loud"]).expect_err("not a level");
        assert_eq!(error.kind(), ErrorKind::InvalidValue);
    }
}
