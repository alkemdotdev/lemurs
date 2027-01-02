//! Read the public parser itself. A normal test verifies the committed catalog.
//! LEMURS_UPDATE_CLI=1 cargo test --locked --workspace --bins cli_reference
//! Each adapter writes one file. The publishing host needs neither Lean nor an emulator.

use clap::{Arg, ArgAction, Command};
use serde_json::{Value, json};
use std::{fs, path::Path};

fn argument(command: &Command, arg: &Arg) -> Value {
    let mut item = json!({
        "label": arg.to_string(),
        "id": arg.get_long().unwrap_or(arg.get_id().as_str()),
        "hint": arg.get_long_help().or(arg.get_help()).map(ToString::to_string).unwrap_or_default(),
    });
    if arg.is_required_set() {
        item["required"] = true.into();
    }
    if arg.is_positional() {
        item["positional"] = true.into();
    }
    if matches!(arg.get_action(), ArgAction::Append | ArgAction::Count) {
        item["repeatable"] = true.into();
    }
    let aliases: Vec<_> = arg
        .get_short_and_visible_aliases()
        .unwrap_or_default()
        .iter()
        .map(|name| format!("-{name}"))
        .chain(
            arg.get_visible_aliases()
                .unwrap_or_default()
                .iter()
                .map(|name| format!("--{name}")),
        )
        .collect();
    if !aliases.is_empty() {
        item["aliases"] = json!(aliases);
    }
    let options: Vec<_> = arg
        .get_possible_values()
        .iter()
        .filter(|v| !v.is_hide_set())
        .flat_map(|v| v.get_name_and_aliases().map(str::to_owned))
        .collect();
    if !arg.is_hide_possible_values_set() && !options.is_empty() {
        item["values"] = json!(options);
    }
    if arg.get_action().takes_values()
        && !arg.is_hide_default_value_set()
        && !arg.get_default_values().is_empty()
    {
        let values: Vec<_> = arg
            .get_default_values()
            .iter()
            .map(|v| v.to_string_lossy())
            .collect();
        item["defaults"] = json!(values);
    }
    let conflicts: Vec<_> = command
        .get_arg_conflicts_with(arg)
        .iter()
        .filter_map(|a| a.get_long())
        .collect();
    if !conflicts.is_empty() {
        item["conflicts"] = json!(conflicts);
    }
    item
}

fn collect(command: &mut Command, path: &str, output: &mut Vec<Value>) {
    // The two command-line pass-throughs are indexed by their owning binaries.
    if command.get_arguments().any(Arg::is_trailing_var_arg_set) {
        return;
    }
    let usage = command.render_usage().to_string();
    let args: Vec<_> = command
        .get_arguments()
        .filter(|arg| !arg.is_hide_set() && arg.get_id() != "help")
        .map(|arg| argument(command, arg))
        .collect();
    output.push(json!({
        "name": path,
        "summary": command.get_long_about().or(command.get_about()).map(ToString::to_string).unwrap_or_default(),
        "usage": usage.trim_start_matches("Usage: "),
        "aliases": command.get_visible_aliases().collect::<Vec<_>>(),
        "args": args,
    }));
    for child in command
        .get_subcommands_mut()
        .filter(|sub| !sub.is_hide_set() && sub.get_name() != "help")
    {
        let name = format!("{path} {}", child.get_name());
        collect(child, &name, output);
    }
}

pub fn check(command: Command, path: &'static str) {
    let mut command = command.bin_name(path);
    command.build();
    let mut pages = Vec::new();
    collect(&mut command, path, &mut pages);
    let root = Path::new(env!("CARGO_MANIFEST_DIR"))
        .ancestors()
        .find(|p| p.join("lakefile.toml").is_file())
        .unwrap();
    let folder = root.join("site/src/lib/cli");
    let file = folder.join(format!("{}.json", path.rsplit(' ').next().unwrap()));
    // A recipe contributes only arguments. Never evaluate a shell or run a movie here.
    let examples: Value =
        serde_json::from_str(&fs::read_to_string(folder.join("examples.json")).unwrap()).unwrap();
    for page in &pages {
        let name = page["name"].as_str().unwrap();
        let Some(recipes) = examples[name].as_array() else {
            // A new command remains discoverable until its first worked example.
            continue;
        };
        for example in recipes {
            let args = example["run"].as_str().unwrap();
            let route = name.strip_prefix(path).unwrap().split_whitespace();
            command
                .clone()
                .try_get_matches_from(
                    std::iter::once(path)
                        .chain(route)
                        .chain(args.split_whitespace()),
                )
                .unwrap_or_else(|error| panic!("invalid example for {name}: {args}\n{error}"));
        }
    }
    let contents = format!(
        "[\n{}\n]\n",
        pages
            .iter()
            .map(ToString::to_string)
            .collect::<Vec<_>>()
            .join(",\n")
    );
    if std::env::var_os("LEMURS_UPDATE_CLI").as_deref() == Some(std::ffi::OsStr::new("1")) {
        fs::write(&file, &contents).unwrap();
    }
    assert!(
        fs::read_to_string(&file).is_ok_and(|current| current == contents),
        "{} changed. Run LEMURS_UPDATE_CLI=1 cargo test --locked --workspace --bins cli_reference",
        path
    );
}
