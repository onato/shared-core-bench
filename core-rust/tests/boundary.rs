use std::cell::RefCell;

use shared_core::boundary::{self, BoundaryCallback};
use shared_core::ProductSummary;

#[test]
fn no_op_returns_nothing() {
    let () = boundary::no_op();
}

#[test]
fn echo_returns_the_text_it_was_given() {
    assert_eq!(boundary::echo("héllo".to_owned()), "héllo");
}

#[test]
fn bytes_in_counts_the_bytes_it_received() {
    assert_eq!(boundary::bytes_in(vec![1, 2, 3, 4, 5]), 5);
}

#[test]
fn records_returns_count_summaries_numbered_from_one() {
    let expected = vec![
        ProductSummary {
            id: 1,
            title: "Product 1".to_owned(),
            price: 10.0,
            discounted_price: 9.0,
            rating: 4.5,
            thumbnail: "https://cdn.dummyjson.com/1.png".to_owned(),
        },
        ProductSummary {
            id: 2,
            title: "Product 2".to_owned(),
            price: 10.0,
            discounted_price: 9.0,
            rating: 4.5,
            thumbnail: "https://cdn.dummyjson.com/2.png".to_owned(),
        },
        ProductSummary {
            id: 3,
            title: "Product 3".to_owned(),
            price: 10.0,
            discounted_price: 9.0,
            rating: 4.5,
            thumbnail: "https://cdn.dummyjson.com/3.png".to_owned(),
        },
    ];

    assert_eq!(boundary::records(3), expected);
}

struct Recorder(RefCell<Vec<i32>>);

impl BoundaryCallback for Recorder {
    fn on_call(&self, index: i32) {
        self.0.borrow_mut().push(index);
    }
}

#[test]
fn callback_calls_back_once_per_index_in_order() {
    let recorder = Recorder(RefCell::new(Vec::new()));

    boundary::callback(5, &recorder);

    assert_eq!(recorder.0.into_inner(), vec![0, 1, 2, 3, 4]);
}
