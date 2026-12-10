use std::fs;
use std::path::{Path, PathBuf};

use contract_runner::{run_all, run_case, ContractCore};
use serde_json::{json, Value};
use tempfile::TempDir;

/// Answers every step with the step's name and the arguments it was given.
struct FakeCore;

fn echo(step: &str, args: &Value) -> Value {
    json!({ "step": step, "args": args })
}

impl ContractCore for FakeCore {
    fn ingest(&mut self, args: &Value) -> Value {
        echo("ingest", args)
    }
    fn page(&mut self, args: &Value) -> Value {
        echo("page", args)
    }
    fn next_fetch(&mut self, args: &Value) -> Value {
        echo("nextFetch", args)
    }
    fn detail(&mut self, args: &Value) -> Value {
        echo("detail", args)
    }
    fn stats(&mut self, args: &Value) -> Value {
        echo("stats", args)
    }
    fn refresh(&mut self, args: &Value) -> Value {
        echo("refresh", args)
    }
    fn categories(&mut self, args: &Value) -> Value {
        echo("categories", args)
    }
}

struct Cases {
    dir: TempDir,
}

impl Cases {
    fn new() -> Self {
        let dir = TempDir::new().unwrap();
        fs::create_dir(dir.path().join("cases")).unwrap();
        Cases { dir }
    }

    fn case(&self, name: &str, json: &str) -> PathBuf {
        let path = self.dir.path().join("cases").join(name);
        fs::write(&path, json).unwrap();
        path
    }
}

/// FakeCore's `detail` echoes its step and args, so that echo is the product shape.
fn echo_shape() -> Vec<String> {
    vec!["step".into(), "args".into()]
}

#[test]
fn a_case_whose_every_step_matches_passes() {
    let cases = Cases::new();
    let case = cases.case(
        "all-steps.json",
        r#"{"steps": [
          {"step": "ingest", "args": {"requestId": 1}, "expect": {"step": "ingest", "args": {"requestId": 1}}},
          {"step": "page", "args": {"size": 20}, "expect": {"step": "page", "args": {"size": 20}}},
          {"step": "nextFetch", "expect": {"step": "nextFetch", "args": {}}},
          {"step": "detail", "args": {"id": 1}, "expect": {"step": "detail", "args": {"id": 1}}},
          {"step": "stats", "expect": {"step": "stats", "args": {}}},
          {"step": "refresh", "expect": {"step": "refresh", "args": {}}},
          {"step": "categories", "expect": {"step": "categories", "args": {}}}
        ]}"#,
    );

    assert_eq!(run_case(&case, &mut FakeCore, &echo_shape()), Ok(()));
}

#[test]
fn the_first_differing_step_fails_showing_expected_and_actual() {
    let cases = Cases::new();
    let case = cases.case(
        "mismatch.json",
        r#"{"steps": [
          {"step": "page", "args": {"size": 1}, "expect": {"step": "page", "args": {"size": 1}}},
          {"step": "page", "args": {"price": 10.0}, "expect": {"step": "page", "args": {"price": 10}}},
          {"step": "stats", "expect": null}
        ]}"#,
    );

    assert_eq!(
        run_case(&case, &mut FakeCore, &echo_shape()),
        Err(r#"mismatch.json step 1 (page) returned a different result
expected:
{
  "args": {
    "price": 10
  },
  "step": "page"
}
actual:
{
  "args": {
    "price": 10.0
  },
  "step": "page"
}"#
        .to_string())
    );
}

#[test]
fn an_unknown_step_type_fails_naming_the_file_and_step() {
    let cases = Cases::new();
    let case = cases.case(
        "typo.json",
        r#"{"steps": [
          {"step": "page", "expect": {"step": "page", "args": {}}},
          {"step": "detial", "expect": null}
        ]}"#,
    );

    assert_eq!(
        run_case(&case, &mut FakeCore, &echo_shape()),
        Err(r#"typo.json step 1: unknown step type "detial""#.to_string())
    );
}

/// Its `detail` returns the step's `returns` argument as the product.
struct ProductCore;

impl ContractCore for ProductCore {
    fn ingest(&mut self, args: &Value) -> Value {
        FakeCore.ingest(args)
    }
    fn page(&mut self, args: &Value) -> Value {
        FakeCore.page(args)
    }
    fn next_fetch(&mut self, args: &Value) -> Value {
        FakeCore.next_fetch(args)
    }
    fn detail(&mut self, args: &Value) -> Value {
        args["returns"].clone()
    }
    fn stats(&mut self, args: &Value) -> Value {
        FakeCore.stats(args)
    }
    fn refresh(&mut self, args: &Value) -> Value {
        FakeCore.refresh(args)
    }
    fn categories(&mut self, args: &Value) -> Value {
        FakeCore.categories(args)
    }
}

fn shape(fields: &[&str]) -> Vec<String> {
    fields.iter().map(|field| field.to_string()).collect()
}

#[test]
fn a_detail_product_is_compared_on_the_fields_expect_lists_showing_only_those() {
    let cases = Cases::new();
    let case = cases.case(
        "listed-fields.json",
        r#"{"steps": [
          {"step": "detail", "args": {"returns": {"id": 1, "title": "Mug", "stock": 7}},
           "expect": {"id": 1, "stock": 7}},
          {"step": "detail", "args": {"returns": {"id": 2, "title": "Cup", "stock": 7}},
           "expect": {"id": 2, "stock": 8}}
        ]}"#,
    );

    assert_eq!(
        run_case(&case, &mut ProductCore, &shape(&["id", "title", "stock"])),
        Err(
            r#"listed-fields.json step 1 (detail) returned a different result
expected:
{
  "id": 2,
  "stock": 8
}
actual:
{
  "id": 2,
  "stock": 7
}"#
            .to_string()
        )
    );
}

#[test]
fn a_detail_product_unlike_shapes_fails_naming_missing_and_extra_fields() {
    let cases = Cases::new();
    let case = cases.case(
        "unlike-shapes.json",
        r#"{"steps": [
          {"step": "detail", "args": {"returns": {"id": 1, "stock": 7, "colour": "red"}}, "expect": {"id": 1}}
        ]}"#,
    );

    assert_eq!(
        run_case(&case, &mut ProductCore, &shape(&["id", "title", "stock"])),
        Err(r#"unlike-shapes.json step 0 (detail) returned a product unlike shapes.json: missing ["title"], extra ["colour"]"#.to_string())
    );
}

#[test]
fn a_detail_step_returning_null_or_an_error_is_compared_whole() {
    let cases = Cases::new();
    let case = cases.case(
        "error.json",
        r#"{"steps": [
          {"step": "detail", "args": {"returns": null}, "expect": null},
          {"step": "detail", "args": {"returns": {"error": "storage-failed"}}, "expect": {"error": "storage-failed"}},
          {"step": "detail", "args": {"returns": {"error": "storage-failed", "status": 500}},
           "expect": {"error": "storage-failed"}}
        ]}"#,
    );

    assert_eq!(
        run_case(&case, &mut ProductCore, &shape(&["id", "stock"])),
        Err(r#"error.json step 2 (detail) returned a different result
expected:
{
  "error": "storage-failed"
}
actual:
{
  "error": "storage-failed",
  "status": 500
}"#
        .to_string())
    );
}

#[test]
fn a_pending_case_that_fails_is_ignored_and_one_that_passes_fails_naming_it() {
    let cases = Cases::new();
    fs::write(
        cases.dir.path().join("shapes.json"),
        r#"{"detail": ["step", "args"]}"#,
    )
    .unwrap();
    let pending = cases.dir.path().join("contract-pending");
    let new_core = || FakeCore;
    fs::write(&pending, "pending-broken\npending-fixed\n").unwrap();
    cases.case("README.md", "not a case");
    cases.case(
        "broken.json",
        r#"{"steps": [{"step": "nope", "expect": null}]}"#,
    );
    cases.case(
        "fixed.json",
        r#"{"steps": [{"step": "detail", "args": {"id": 1}, "expect": {"step": "detail", "args": {"id": 1}}}]}"#,
    );
    cases.case(
        "pending-broken.json",
        r#"{"steps": [{"step": "nope", "expect": null}]}"#,
    );
    cases.case(
        "pending-fixed.json",
        r#"{"steps": [{"step": "stats", "expect": {"step": "stats", "args": {}}}]}"#,
    );

    assert_eq!(
        run_all(
            &cases.dir.path().join("cases"),
            &pending,
            opens_nothing,
            new_core
        ),
        Err(r#"broken.json step 0: unknown step type "nope"
pending-fixed passes: delete it from contract-pending"#
            .to_string())
    );

    fs::write(&pending, "pending-broken\n").unwrap();
    fs::remove_file(cases.dir.path().join("cases").join("broken.json")).unwrap();

    assert_eq!(
        run_all(
            &cases.dir.path().join("cases"),
            &pending,
            opens_nothing,
            new_core
        ),
        Ok(())
    );
}

fn opens_nothing(_: &Path) -> Value {
    panic!("the cases open no core")
}

impl Cases {
    /// The cases directory holding only `open.json`, with no pending cases.
    fn opening(expect_open: &str) -> Self {
        let cases = Cases::new();
        fs::write(cases.dir.path().join("shapes.json"), r#"{"detail": []}"#).unwrap();
        fs::write(cases.dir.path().join("contract-pending"), "").unwrap();
        cases.case(
            "open.json",
            &format!(r#"{{"open": {{"dbPath": "<unwritable>"}}, "expectOpen": {expect_open}}}"#),
        );
        cases
    }

    fn run_all(&self, open: impl FnMut(&Path) -> Value) -> Result<(), String> {
        let root = self.dir.path();
        run_all(
            &root.join("cases"),
            &root.join("contract-pending"),
            open,
            || FakeCore,
        )
    }
}

#[test]
fn a_case_that_opens_passes_when_the_opener_returns_expect_open_on_a_path_under_a_file() {
    let cases = Cases::opening(r#"{"error": "open-failed"}"#);
    let mut opened = Vec::new();

    let result = cases.run_all(|path| {
        opened.push(path.parent().unwrap().is_file());
        json!({ "error": "open-failed" })
    });

    assert_eq!((result, opened), (Ok(()), vec![true]));
}

#[test]
fn a_case_that_opens_fails_showing_both_results_when_the_opener_returns_something_else() {
    let cases = Cases::opening(r#"{"error": "open-failed"}"#);

    assert_eq!(
        cases.run_all(|_| json!({})),
        Err(r#"open.json open returned a different result
expected:
{
  "error": "open-failed"
}
actual:
{}"#
        .to_string())
    );
}
