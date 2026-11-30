//! Songs over HTTP, from a small server on this computer.

mod common;

use std::time::Duration;

use common::*;
use encore_audio::{Event, FailKind, Item, Source};

fn item(url: String) -> Item {
    Item::new(
        1,
        Source::from_address(&url, vec![("X-Token".to_owned(), "abc".to_owned())]),
    )
}

#[test]
fn a_stream_plays_bit_for_bit_with_the_headers() {
    let samples = tone(RATE as usize, RATE);
    let server = serve(wav(&samples, RATE), Serve::Ranges);
    let (engine, output, mut log) = manual(RATE);
    let ticket = engine.load(item(server.url()), true);
    log.ready(ticket);
    assert_same(&drain(&output, &mut log, ticket), &samples, 0.0);
    assert!(
        server
            .asked()
            .iter()
            .all(|a| a.token.as_deref() == Some("abc"))
    );
}

#[test]
fn a_seek_asks_for_the_bytes_it_needs() {
    let server = serve(wav(&ramp(10 * RATE as usize), RATE), Serve::Ranges);
    let (engine, output, mut log) = manual(RATE);
    let ticket = engine.load(item(server.url()), true);
    log.ready(ticket);
    engine.seek(8_000);
    log.wait(|e| {
        matches!(
            e,
            Event::Position {
                position_ms: 8_000,
                ..
            }
        )
    });
    let heard = output.pull(100, Duration::from_secs(10));
    assert_eq!(frame_of(heard[0]), 8 * 48_000);
    assert!(
        server.asked().iter().any(|a| a.from > 2_000_000),
        "{:?}",
        server.asked()
    );
}

#[test]
fn a_broken_connection_is_picked_up_where_it_stopped() {
    let samples = tone(2 * RATE as usize, RATE);
    let server = serve(wav(&samples, RATE), Serve::CutOnce);
    let (engine, output, mut log) = manual(RATE);
    let ticket = engine.load(item(server.url()), true);
    log.ready(ticket);
    assert_same(&drain(&output, &mut log, ticket), &samples, 0.0);
    assert!(log.ended_at(ticket).is_some(), "{:?}", log.seen);
    let asked = server.asked();
    assert!(asked.len() >= 2 && asked[1].from > 0, "{asked:?}");
}

#[test]
fn a_server_without_ranges_still_seeks_both_ways() {
    let server = serve(wav(&ramp(6 * RATE as usize), RATE), Serve::Whole);
    let (engine, output, mut log) = manual(RATE);
    let ticket = engine.load(item(server.url()), true);
    log.ready(ticket);
    output.pull(480, Duration::from_secs(10));
    for (to, frame) in [(5_000, 240_000), (1_000, 48_000)] {
        engine.seek(to);
        log.wait(|e| matches!(e, Event::Position { position_ms, .. } if *position_ms == to));
        let heard = output.pull(100, Duration::from_secs(10));
        assert_eq!(frame_of(heard[0]), frame, "seek to {to} ms: {:?}", log.seen);
        log.seen.clear();
    }
}

#[test]
fn refusals_say_why() {
    for (status, kind) in [(401, FailKind::Unauthorized), (404, FailKind::NotFound)] {
        let server = serve(Vec::new(), Serve::Status(status));
        let (engine, _output, mut log) = manual(RATE);
        engine.load(item(server.url()), true);
        let event = log.wait(|e| matches!(e, Event::Failed { .. }));
        let Event::Failed { failure, .. } = event else {
            panic!("{event:?}");
        };
        assert_eq!(failure.kind, kind, "{status}");
        // No address or token in what the person reads.
        assert!(!failure.message.contains("127.0.0.1") && !failure.message.contains("abc"));
    }
}

#[test]
fn the_sign_in_does_not_follow_a_redirect_to_another_server() {
    let samples = level(4_800, 0.25);
    let target = serve(wav(&samples, RATE), Serve::Ranges);
    let front = redirect(target.url());
    let (engine, output, mut log) = manual(RATE);
    let ticket = engine.load(item(front.url()), true);
    log.ready(ticket);
    assert_same(&drain(&output, &mut log, ticket), &samples, 0.0);
    assert!(front.asked().iter().all(|a| a.token.is_some()));
    assert!(target.asked().iter().all(|a| a.token.is_none()));
}
