//! The synced choices (ADR core-0034) through the public API: Recap off, Delete past
//! recaps and Made for you.

use super::*;

fn kind_of(document: &str) -> (String, String) {
    let v: serde_json::Value = serde_json::from_str(document).unwrap();
    let text = |k: &str| v[k].as_str().unwrap_or("").to_owned();
    (text("kind"), text("noneReason"))
}

#[test]
fn recap_off_and_deleted_recaps() {
    let dir = temp_dir("recap-choices");
    let (core, _) = core_on_recording(&dir);
    signed_in(&core);
    block(core.sync_library()).unwrap();
    let ids: Vec<i64> = core
        .songs(SongSort::Title, 0, 20)
        .unwrap()
        .iter()
        .map(|s| s.id)
        .collect();
    listen(&core, &ids, 12);
    let packs = vec!["editorial".to_owned()];
    let this_year: i32 = crate::recap_input::day_of(crate::api::core::now_ms(), 0)[..4]
        .parse()
        .unwrap();

    assert!(core.recap_enabled().unwrap());
    core.set_recap_enabled(false).unwrap();
    assert!(!core.recap_enabled().unwrap());
    let off = block(core.recap(this_year, packs.clone(), false, 0)).unwrap();
    assert_eq!(kind_of(&off), ("none".to_owned(), "off".to_owned()));
    assert!(block(core.recap_kept_years()).unwrap().is_empty());
    core.set_recap_enabled(true).unwrap();
    let on = block(core.recap(this_year, packs.clone(), false, 0)).unwrap();
    assert_eq!(kind_of(&on).0, "short");

    // A past year goes; this year stays.
    core.delete_past_recaps().unwrap();
    assert!(matches!(
        block(core.recap(this_year - 1, packs.clone(), false, 0)),
        Err(EncoreError::NotFound { .. })
    ));
    assert!(matches!(
        block(core.recap_month(this_year - 1, 3, packs.clone(), false, 0)),
        Err(EncoreError::NotFound { .. })
    ));
    assert!(block(core.recap(this_year, packs, false, 0)).is_ok());

    core.set_listening_mode(ListeningMode::Guest).unwrap();
    assert!(matches!(
        core.set_recap_enabled(false),
        Err(EncoreError::NotAllowed { .. })
    ));
    assert!(matches!(
        core.delete_past_recaps(),
        Err(EncoreError::NotAllowed { .. })
    ));
}

#[test]
fn made_for_you_can_be_turned_off_and_keeps_pins() {
    let dir = temp_dir("mix-choices");
    let (core, _) = core_on_recording(&dir);
    signed_in(&core);
    block(core.sync_library()).unwrap();
    let ids: Vec<i64> = core
        .songs(SongSort::Title, 0, 1000)
        .unwrap()
        .iter()
        .map(|s| s.id)
        .collect();
    listen(&core, &ids[..60], 60);
    assert_eq!(
        core.mix_settings().unwrap(),
        MixSettings {
            enabled: true,
            refresh_hour: 6
        }
    );
    assert!(matches!(
        core.set_mix_settings(true, 24),
        Err(EncoreError::NotAllowed { .. })
    ));
    let first = block(core.regenerate_mixes()).unwrap().made_for_you.mixes[0].clone();
    core.pin_mix(first.mix_id.clone(), true).unwrap();
    let shown = |core: &EncoreCore| -> Vec<String> {
        let home = block(core.home()).unwrap();
        home.made_for_you
            .mixes
            .into_iter()
            .map(|m| m.mix_id)
            .collect()
    };
    let before = shown(&core);

    let off = core.set_mix_settings(false, 21).unwrap();
    assert!(!off.enabled && off.refresh_hour == 21);
    for home in [
        block(core.home()).unwrap(),
        block(core.regenerate_mixes()).unwrap(),
    ] {
        let mixes = &home.made_for_you.mixes;
        assert_eq!(mixes.len(), 1);
        assert!(mixes[0].pinned);
        assert!(!home.most_played.is_empty());
    }
    core.set_mix_settings(true, 21).unwrap();
    // Back on, the same day's set shows again.
    assert_eq!(shown(&core), before);
}
