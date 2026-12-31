//! The command-line entry point. The logic lives in the library.

use std::error::Error;
use std::io::{self, IsTerminal};
use std::process::ExitCode;

use clap::Parser;
use proj::{Args, LogLevel};
use tracing::level_filters::LevelFilter;

#[tokio::main]
async fn main() -> ExitCode {
    let args = Args::parse();
    init_logging(args.log_level);
    match run(&args).await {
        Ok(()) => ExitCode::SUCCESS,
        Err(error) => {
            print_error(&error);
            ExitCode::FAILURE
        }
    }
}

// Logs go to stderr so that stdout holds nothing but the program's output.
fn init_logging(level: LogLevel) {
    tracing_subscriber::fmt()
        .with_max_level(LevelFilter::from(level))
        .with_writer(io::stderr)
        .with_ansi(io::stderr().is_terminal())
        .init();
}

#[expect(clippy::unused_async, reason = "TODO: await the real work here")]
async fn run(args: &Args) -> proj::Result<()> {
    let total = proj::sum(&args.numbers.join(" "))?;
    println!("{total}");
    Ok(())
}

fn print_error(error: &proj::Error) {
    eprintln!("error: {error}");
    let mut source = error.source();
    while let Some(cause) = source {
        eprintln!("  caused by: {cause}");
        source = cause.source();
    }
    eprintln!("  at {}", error.location());
}
