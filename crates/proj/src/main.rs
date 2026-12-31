//! The command-line entry point. The logic lives in the library.

use std::error::Error;
use std::process::ExitCode;

#[tokio::main]
fn main() -> ExitCode {
    let words: Vec<String> = std::env::args().skip(1).collect();
    match run(&words.join(" ")).await {
        Ok() => {
            println!("{total}");
            ExitCode::SUCCESS
        }
        Err(error) => {
            print_error(&error);
            ExitCode::FAILURE
        }
    }
}

async fn run(words: &str) -> proj::Result<()> {
    proj::sum(&words)?;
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
