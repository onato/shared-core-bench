use std::fs;
use std::path::Path;

use serde_json::{json, Map, Value};

/// One method per contract step, each taking the step's `args` and returning its result.
pub trait ContractCore {
    fn ingest(&mut self, args: &Value) -> Value;
    fn page(&mut self, args: &Value) -> Value;
    fn next_fetch(&mut self, args: &Value) -> Value;
    fn detail(&mut self, args: &Value) -> Value;
    fn stats(&mut self, args: &Value) -> Value;
    fn refresh(&mut self, args: &Value) -> Value;
    fn categories(&mut self, args: &Value) -> Value;
}

/// Runs every case in `cases_dir` on a fresh core, checking `detail` products against the
/// `shapes.json` beside it. A case named in `pending` may fail, but must not pass.
pub fn run_all<C: ContractCore>(
    cases_dir: &Path,
    pending: &Path,
    mut open: impl FnMut(&Path) -> Value,
    mut new_core: impl FnMut() -> C,
) -> Result<(), String> {
    let shapes = read_shapes(
        &cases_dir
            .parent()
            .expect("cases sit in a directory")
            .join("shapes.json"),
    );
    let pending = fs::read_to_string(pending).expect("readable contract-pending");
    let pending: Vec<&str> = pending.lines().collect();
    let mut cases: Vec<_> = fs::read_dir(cases_dir)
        .expect("readable cases directory")
        .map(|entry| entry.expect("readable case entry").path())
        .filter(|path| {
            path.extension()
                .is_some_and(|extension| extension == "json")
        })
        .collect();
    cases.sort();
    let failures: Vec<String> = cases
        .iter()
        .filter_map(|path| {
            let name = path.file_stem().expect("case has a name").to_string_lossy();
            let result = run_open(path, &read_case(path), &mut open)
                .unwrap_or_else(|| run_case(path, &mut new_core(), &shapes));
            match (pending.contains(&name.as_ref()), result) {
                (false, Err(failure)) => Some(failure),
                (true, Ok(())) => Some(format!("{name} passes: delete it from contract-pending")),
                _ => None,
            }
        })
        .collect();
    if failures.is_empty() {
        Ok(())
    } else {
        Err(failures.join("\n"))
    }
}

fn read_shapes(path: &Path) -> Vec<String> {
    let shapes: Value =
        serde_json::from_str(&fs::read_to_string(path).expect("readable shapes.json"))
            .expect("shapes.json is JSON");
    shapes["detail"]
        .as_array()
        .expect("shapes.json lists detail fields")
        .iter()
        .map(|field| field.as_str().expect("a field name").to_string())
        .collect()
}

/// For a case with `open`, hands `open` a path no core can create a database at (its parent is a
/// regular file) and compares the result with `expectOpen`; `None` for a case with steps.
fn run_open(
    path: &Path,
    case: &Value,
    open: &mut dyn FnMut(&Path) -> Value,
) -> Option<Result<(), String>> {
    case.get("open")?;
    let expected = &case["expectOpen"];
    let file = tempfile::NamedTempFile::new().expect("a temporary file");
    let actual = open(&file.path().join("products.db"));
    if actual == *expected {
        return Some(Ok(()));
    }
    Some(Err(format!(
        "{} open returned a different result\nexpected:\n{}\nactual:\n{}",
        path.file_name()
            .expect("case has a file name")
            .to_string_lossy(),
        pretty(expected),
        pretty(&actual)
    )))
}

fn read_case(path: &Path) -> Value {
    serde_json::from_str(&fs::read_to_string(path).expect("readable case")).expect("case is JSON")
}

/// Sends each step of the case at `path` to `core`, checking `detail` products against `shapes`.
pub fn run_case(path: &Path, core: &mut dyn ContractCore, shapes: &[String]) -> Result<(), String> {
    let case: Value = serde_json::from_str(&fs::read_to_string(path).expect("readable case"))
        .expect("case is JSON");
    let file = path
        .file_name()
        .expect("case has a file name")
        .to_string_lossy();
    for (index, step) in case["steps"]
        .as_array()
        .expect("case has steps")
        .iter()
        .enumerate()
    {
        let args = step.get("args").cloned().unwrap_or_else(|| json!({}));
        let kind = step["step"].as_str().expect("step names its type");
        let Some(actual) = call(core, kind, &args) else {
            return Err(format!("{file} step {index}: unknown step type \"{kind}\""));
        };
        if let ("detail", Some(product)) = (kind, product(&actual)) {
            check_shape(product, shapes)
                .map_err(|unlike| format!("{file} step {index} ({kind}) returned {unlike}"))?;
        }
        let expected = &step["expect"];
        let actual = compared(kind, expected, actual);
        if actual != *expected {
            return Err(format!(
                "{file} step {index} ({kind}) returned a different result\nexpected:\n{}\nactual:\n{}",
                pretty(expected),
                pretty(&actual)
            ));
        }
    }
    Ok(())
}

fn check_shape(product: &Map<String, Value>, shapes: &[String]) -> Result<(), String> {
    let missing: Vec<&String> = shapes
        .iter()
        .filter(|field| !product.contains_key(*field))
        .collect();
    let extra: Vec<&String> = product
        .keys()
        .filter(|field| !shapes.contains(field))
        .collect();
    if missing.is_empty() && extra.is_empty() {
        Ok(())
    } else {
        Err(format!(
            "a product unlike shapes.json: missing {missing:?}, extra {extra:?}"
        ))
    }
}

/// A `detail` product is compared on the fields `expect` lists; every other result whole.
fn compared(kind: &str, expected: &Value, actual: Value) -> Value {
    match (kind, product(expected), actual) {
        ("detail", Some(listed), Value::Object(product)) => Value::Object(
            product
                .into_iter()
                .filter(|(field, _)| listed.contains_key(field))
                .collect(),
        ),
        (_, _, actual) => actual,
    }
}

/// A `detail` result other than `null` and `{"error": …}`.
fn product(result: &Value) -> Option<&Map<String, Value>> {
    result
        .as_object()
        .filter(|object| !object.contains_key("error"))
}

fn pretty(value: &Value) -> String {
    serde_json::to_string_pretty(value).expect("a Value serialises")
}

fn call(core: &mut dyn ContractCore, step: &str, args: &Value) -> Option<Value> {
    Some(match step {
        "ingest" => core.ingest(args),
        "page" => core.page(args),
        "nextFetch" => core.next_fetch(args),
        "detail" => core.detail(args),
        "stats" => core.stats(args),
        "refresh" => core.refresh(args),
        "categories" => core.categories(args),
        _ => return None,
    })
}
