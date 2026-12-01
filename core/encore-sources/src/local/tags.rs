//! What a music file says about itself: title, artists, album, numbers, year, genres,
//! length, MusicBrainz ID, lyrics and the embedded cover (mock-up 49, "What is read").
//!
//! MP3 (ID3v2), FLAC and Ogg (Vorbis comments), M4A (iTunes atoms) and WAV are read
//! through Symphonia's format readers; no audio is decoded. A file with no tags still
//! gives a usable song: its name comes from the file name ([`name_from_file`]).

use std::io::{Read, Seek};
use std::sync::Arc;

use symphonia::core::errors::Error as SymphoniaError;
use symphonia::core::formats::probe::Hint;
use symphonia::core::formats::{FormatOptions, FormatReader, TrackType};
use symphonia::core::io::MediaSourceStream;
use symphonia::core::meta::{
    ContentAdvisory, MetadataOptions, RawValue, StandardTag, StandardVisualKey, Tag, Visual,
};

/// Everything read from one file. Text is trimmed; empty values are `None`.
#[derive(Debug, Clone, Default, PartialEq)]
pub struct LocalTags {
    pub title: Option<String>,
    /// In the file's order. A tag holding several names ("A; B", "A / B") is split.
    pub artists: Vec<String>,
    pub album: Option<String>,
    pub album_artist: Option<String>,
    pub track_number: Option<u32>,
    pub disc_number: Option<u32>,
    pub year: Option<i32>,
    pub genres: Vec<String>,
    /// From the container, or counted from its packets when it doesn't say.
    pub duration_ms: Option<u64>,
    pub musicbrainz_recording_id: Option<String>,
    /// Plain or LRC text, as the tag holds it; the lyrics parser decides which.
    pub lyrics: Option<String>,
    /// The front cover, or else the first picture.
    pub cover: Option<Cover>,
    /// The iTunes advisory marks the song explicit (ADR core-0026): the M4A `rtng` atom,
    /// or an `ITUNESADVISORY` tag (a Vorbis comment in FLAC and Ogg, an ID3v2 `TXXX` frame
    /// in MP3) of 1 or 4. 0 (none) and 2 (clean) leave it unmarked.
    pub explicit: bool,
    /// ReplayGain track and album gain in dB, from the file's `REPLAYGAIN_*_GAIN` tags, or
    /// an Opus file's `R128_*_GAIN` tags brought to ReplayGain's level.
    pub track_gain_db: Option<f64>,
    pub album_gain_db: Option<f64>,
}

/// An embedded picture.
#[derive(Debug, Clone, PartialEq)]
pub struct Cover {
    /// For example `image/jpeg`; `None` when the file doesn't say.
    pub media_type: Option<String>,
    pub data: Vec<u8>,
}

#[derive(Debug, thiserror::Error, PartialEq, Eq)]
pub enum TagError {
    /// Not a format Encore reads (or not audio at all).
    #[error("not a music file Encore can read ({0})")]
    Unsupported(String),
    /// Reading the file itself failed.
    #[error("couldn't read the file: {0}")]
    Io(String),
}

/// Read a file's tags. `extension` (without the dot) helps pick the format quickly.
pub fn read_tags<R>(mut reader: R, extension: Option<&str>) -> Result<LocalTags, TagError>
where
    R: Read + Seek + Send + Sync + 'static,
{
    // Symphonia 0.6.1 reads a WAV file's LIST/INFO tags and then drops them, so they are
    // read here too.
    let info = wav_info(&mut reader).map_err(|e| TagError::Io(e.to_string()))?;
    let source = SeekableReader(reader);
    let mss = MediaSourceStream::new(Box::new(source), Default::default());
    let mut hint = Hint::new();
    if let Some(ext) = extension {
        hint.with_extension(&ext.to_ascii_lowercase());
    }
    let mut format = symphonia::default::get_probe()
        .probe(
            &hint,
            mss,
            FormatOptions::default(),
            MetadataOptions::default(),
        )
        .map_err(|e| match e {
            SymphoniaError::IoError(io) if io.kind() != std::io::ErrorKind::UnexpectedEof => {
                TagError::Io(io.to_string())
            }
            e => TagError::Unsupported(e.to_string()),
        })?;
    let (track_id, mut duration_ms) = {
        let track = format
            .default_track(TrackType::Audio)
            .ok_or_else(|| TagError::Unsupported("no audio track".into()))?;
        let ms = track
            .time_base
            .zip(track.duration)
            .and_then(|(tb, d)| tb.calc_time(track.start_ts.checked_add(d)?))
            .map(|t| (t.as_secs_f64() * 1000.0).round() as u64);
        (track.id, ms)
    };

    let mut tags = LocalTags::default();
    let mut visuals: Vec<Visual> = Vec::new();
    {
        let mut md = format.metadata();
        // Every revision, oldest first: a later one (the container's own tags after an
        // ID3v2 block in front, say) wins where both say something.
        let mut revisions = Vec::new();
        loop {
            if let Some(rev) = md.current() {
                revisions.push(rev.clone());
            }
            if md.pop().is_none() {
                break;
            }
        }
        // Opus's own gains (R128), which win over ReplayGain tags in the same file.
        let (mut r128_track, mut r128_album) = (None, None);
        for rev in revisions {
            let per_track = rev
                .per_track
                .iter()
                .filter(|t| t.track_id == u64::from(track_id))
                .flat_map(|t| t.metadata.tags.iter());
            for tag in rev.media.tags.iter().chain(per_track) {
                apply(&mut tags, tag);
                r128_track = r128_gain(tag, "R128_TRACK_GAIN").or(r128_track);
                r128_album = r128_gain(tag, "R128_ALBUM_GAIN").or(r128_album);
            }
            visuals.extend(rev.media.visuals.iter().cloned());
            for t in rev
                .per_track
                .iter()
                .filter(|t| t.track_id == u64::from(track_id))
            {
                visuals.extend(t.metadata.visuals.iter().cloned());
            }
        }
        tags.track_gain_db = r128_track.or(tags.track_gain_db);
        tags.album_gain_db = r128_album.or(tags.album_gain_db);
    }
    // What other tags (an ID3v2 block, say) said wins over the INFO list.
    apply_wav_info(&mut tags, &info);
    tags.cover = pick_cover(visuals);
    if duration_ms.is_none() {
        duration_ms = counted_duration(format.as_mut(), track_id);
    }
    tags.duration_ms = duration_ms;
    Ok(tags)
}

/// An advisory tag's value: 1 and 4 are explicit (Apple's values), 0 none, 2 clean.
fn advisory_value(v: &RawValue) -> Option<bool> {
    let n = match v {
        RawValue::String(s) => s.trim().parse::<i64>().ok()?,
        RawValue::StringList(l) => l.first()?.trim().parse::<i64>().ok()?,
        RawValue::UnsignedInt(n) => i64::try_from(*n).ok()?,
        RawValue::SignedInt(n) => *n,
        _ => return None,
    };
    Some(matches!(n, 1 | 4))
}

/// The advisory as the raw tag holds it, for the spellings Symphonia doesn't map
/// itself: a Vorbis or APE `ITUNESADVISORY` comment, and an ID3v2 `TXXX` frame whose
/// description is `ITUNESADVISORY`.
fn raw_advisory(tag: &Tag) -> Option<bool> {
    const KEY: &str = "ITUNESADVISORY";
    let raw = &tag.raw;
    let named = raw.key.eq_ignore_ascii_case(KEY)
        || (raw.key.eq_ignore_ascii_case("TXXX")
            && raw.sub_fields.as_deref().unwrap_or(&[]).iter().any(|f| {
                f.field.eq_ignore_ascii_case("DESCRIPTION")
                    && matches!(&f.value, RawValue::String(d) if d.trim().eq_ignore_ascii_case(KEY))
            }));
    if named {
        advisory_value(&raw.value)
    } else {
        None
    }
}

fn apply(tags: &mut LocalTags, tag: &Tag) {
    if let Some(StandardTag::ContentAdvisory(a)) = &tag.std {
        tags.explicit = *a == ContentAdvisory::Explicit;
        return;
    }
    if let Some(explicit) = raw_advisory(tag) {
        tags.explicit = explicit;
        return;
    }
    let Some(std) = &tag.std else { return };
    match std {
        StandardTag::TrackTitle(v) => set(&mut tags.title, v),
        StandardTag::Artist(v) => {
            for name in split_names(v) {
                if !tags.artists.contains(&name) {
                    tags.artists.push(name);
                }
            }
        }
        StandardTag::Album(v) => set(&mut tags.album, v),
        StandardTag::AlbumArtist(v) => set(&mut tags.album_artist, v),
        StandardTag::TrackNumber(n) => {
            tags.track_number = u32::try_from(*n).ok().filter(|n| *n > 0)
        }
        StandardTag::DiscNumber(n) => tags.disc_number = u32::try_from(*n).ok().filter(|n| *n > 0),
        StandardTag::RecordingYear(y) | StandardTag::ReleaseYear(y) => {
            if tags.year.is_none() {
                tags.year = Some(i32::from(*y));
            }
        }
        StandardTag::RecordingDate(v)
        | StandardTag::ReleaseDate(v)
        | StandardTag::OriginalRecordingDate(v) => {
            if tags.year.is_none() {
                tags.year = year_of(v);
            }
        }
        StandardTag::Genre(v) => {
            for g in split_names(v) {
                if !tags.genres.contains(&g) {
                    tags.genres.push(g);
                }
            }
        }
        StandardTag::MusicBrainzRecordingId(v) | StandardTag::MusicBrainzTrackId(v) => {
            if tags.musicbrainz_recording_id.is_none() {
                set(&mut tags.musicbrainz_recording_id, v);
            }
        }
        StandardTag::Lyrics(v) => set(&mut tags.lyrics, v),
        StandardTag::ReplayGainTrackGain(v) => {
            tags.track_gain_db = gain_db(v).or(tags.track_gain_db)
        }
        StandardTag::ReplayGainAlbumGain(v) => {
            tags.album_gain_db = gain_db(v).or(tags.album_gain_db)
        }
        _ => {}
    }
}

/// A ReplayGain value ("-6.50 dB") in dB; `None` for anything else or out of range.
fn gain_db(value: &str) -> Option<f64> {
    let v = value.trim().to_ascii_lowercase();
    v.strip_suffix("db")
        .unwrap_or(&v)
        .trim_end()
        .parse::<f64>()
        .ok()
        .filter(|g| (-60.0..=60.0).contains(g))
}

/// An R128 gain tag (RFC 7845, section 5.2.1) as a ReplayGain value in dB: the tag is a
/// whole number of 1/256 dB toward -23 LUFS, and ReplayGain aims 5 dB louder, at -18.
/// `None` for another tag, anything else than such a number, or a result out of range.
fn r128_gain(tag: &Tag, key: &str) -> Option<f64> {
    if !tag.raw.key.eq_ignore_ascii_case(key) {
        return None;
    }
    let RawValue::String(value) = &tag.raw.value else {
        return None;
    };
    let q: i16 = value.trim().parse().ok()?;
    Some(f64::from(q) / 256.0 + 5.0).filter(|g| (-60.0..=60.0).contains(g))
}

/// The most of one LIST chunk that is read.
const MOST_INFO_BYTES: u32 = 256 * 1024;

/// A WAV file's INFO entries: each chunk's four-letter name and text.
type Info = Vec<([u8; 4], String)>;

/// The text entries of a WAV file's LIST/INFO chunks, wherever they sit (before or after
/// the sound); empty for any other file. Leaves the reader at the start.
fn wav_info<R: Read + Seek>(r: &mut R) -> std::io::Result<Info> {
    use std::io::SeekFrom;
    let mut out = Info::new();
    r.seek(SeekFrom::Start(0))?;
    let mut head = [0u8; 12];
    if r.read_exact(&mut head).is_ok() && &head[..4] == b"RIFF" && &head[8..] == b"WAVE" {
        // A broken or cut-off file just ends the walk.
        for _ in 0..1000 {
            let mut chunk = [0u8; 8];
            if r.read_exact(&mut chunk).is_err() {
                break;
            }
            let size = u32::from_le_bytes([chunk[4], chunk[5], chunk[6], chunk[7]]);
            // Chunks start on even offsets.
            let mut skip = i64::from(size) + i64::from(size & 1);
            if &chunk[..4] == b"LIST" && (4..=MOST_INFO_BYTES).contains(&size) {
                let mut body = vec![0u8; size as usize];
                if r.read_exact(&mut body).is_err() {
                    break;
                }
                if &body[..4] == b"INFO" {
                    info_entries(&body[4..], &mut out);
                }
                skip -= i64::from(size);
            }
            if r.seek(SeekFrom::Current(skip)).is_err() {
                break;
            }
        }
    }
    r.seek(SeekFrom::Start(0))?;
    Ok(out)
}

fn info_entries(mut rest: &[u8], out: &mut Info) {
    while rest.len() >= 8 {
        let id = [rest[0], rest[1], rest[2], rest[3]];
        let size = u32::from_le_bytes([rest[4], rest[5], rest[6], rest[7]]) as usize;
        let Some(value) = rest[8..].get(..size) else {
            break;
        };
        let value = value.split(|b| *b == 0).next().unwrap_or_default();
        // UTF-8 as most tools write it now, else Latin-1.
        let text = match std::str::from_utf8(value) {
            Ok(s) => s.to_owned(),
            Err(_) => value.iter().map(|b| char::from(*b)).collect(),
        };
        let text = text.trim();
        if !text.is_empty() {
            out.push((id, text.to_owned()));
        }
        rest = rest.get(8 + size + (size & 1)..).unwrap_or_default();
    }
}

/// Fill what no other tag said from the INFO entries.
fn apply_wav_info(tags: &mut LocalTags, info: &[([u8; 4], String)]) {
    let (had_artists, had_genres) = (!tags.artists.is_empty(), !tags.genres.is_empty());
    let add = |list: &mut Vec<String>, value: &str| {
        for name in split_names(value) {
            if !list.contains(&name) {
                list.push(name);
            }
        }
    };
    for (id, v) in info {
        match id {
            b"INAM" => {
                tags.title.get_or_insert_with(|| v.clone());
            }
            b"IART" if !had_artists => add(&mut tags.artists, v),
            b"IPRD" => {
                tags.album.get_or_insert_with(|| v.clone());
            }
            b"ICRD" => tags.year = tags.year.or_else(|| year_of(v)),
            b"IGNR" if !had_genres => add(&mut tags.genres, v),
            b"IPRT" | b"ITRK" => {
                tags.track_number = tags.track_number.or_else(|| {
                    v.split('/')
                        .next()
                        .and_then(|n| n.trim().parse().ok())
                        .filter(|n| *n > 0)
                });
            }
            _ => {}
        }
    }
}

fn set(slot: &mut Option<String>, value: &Arc<String>) {
    let v = value.trim();
    if !v.is_empty() {
        *slot = Some(v.to_owned());
    }
}

/// "A; B", "A / B" and ID3v2.4's NUL-separated lists become separate names. A slash
/// with no spaces stays ("AC/DC").
fn split_names(value: &str) -> Vec<String> {
    value
        .split(['\0', ';'])
        .flat_map(|part| part.split(" / "))
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(str::to_owned)
        .collect()
}

/// The year from "2019", "2019-05-17" or "2019-05-17T00:00:00".
fn year_of(date: &str) -> Option<i32> {
    let digits: String = date
        .trim()
        .chars()
        .take_while(char::is_ascii_digit)
        .collect();
    if digits.len() == 4 {
        digits.parse().ok().filter(|y| (1000..=9999).contains(y))
    } else {
        None
    }
}

fn pick_cover(visuals: Vec<Visual>) -> Option<Cover> {
    let front = visuals
        .iter()
        .position(|v| v.usage == Some(StandardVisualKey::FrontCover))
        .unwrap_or(0);
    let v = visuals.into_iter().nth(front)?;
    (!v.data.is_empty()).then(|| Cover {
        media_type: v.media_type,
        data: v.data.into_vec(),
    })
}

/// The length from the last packet's end, for a file whose header doesn't say (an MP3
/// with no Xing or VBRI frame). Packets are read, never decoded.
fn counted_duration(format: &mut dyn FormatReader, track_id: u32) -> Option<u64> {
    let time_base = format
        .tracks()
        .iter()
        .find(|t| t.id == track_id)?
        .time_base?;
    let mut end = None;
    while let Ok(Some(packet)) = format.next_packet() {
        if packet.track_id == track_id {
            end = packet.pts.checked_add(packet.dur).or(end);
        }
    }
    let t = time_base.calc_time(end?)?;
    Some((t.as_secs_f64() * 1000.0).round() as u64)
}

/// A song's title and artist from its file name, for a file with no tags:
/// "03 - Artist - Title.mp3", "Artist - Title.flac", "03. Title.m4a" or "Title.ogg".
pub fn name_from_file(file_name: &str) -> (String, Option<String>) {
    let stem = match file_name.rfind('.') {
        Some(i) if i > 0 => &file_name[..i],
        _ => file_name,
    };
    // A leading track number: "03 ", "03 - ", "03. ", "3-".
    let digits = stem.chars().take_while(char::is_ascii_digit).count();
    let rest = if (1..=3).contains(&digits) {
        let after = &stem[digits..];
        let trimmed = after.trim_start_matches([' ', '.', '-', '_']);
        if trimmed.len() < after.len() && !trimmed.is_empty() {
            trimmed
        } else {
            stem
        }
    } else {
        stem
    };
    let rest = rest.replace('_', " ");
    match rest.split_once(" - ") {
        Some((artist, title)) if !artist.trim().is_empty() && !title.trim().is_empty() => {
            (title.trim().to_owned(), Some(artist.trim().to_owned()))
        }
        _ => (rest.trim().to_owned(), None),
    }
}

/// Symphonia wants to know whether a source can seek and how long it is.
struct SeekableReader<R>(R);

impl<R: Read> Read for SeekableReader<R> {
    fn read(&mut self, buf: &mut [u8]) -> std::io::Result<usize> {
        self.0.read(buf)
    }
}

impl<R: Seek> Seek for SeekableReader<R> {
    fn seek(&mut self, pos: std::io::SeekFrom) -> std::io::Result<u64> {
        self.0.seek(pos)
    }
}

impl<R: Read + Seek + Send + Sync> symphonia::core::io::MediaSource for SeekableReader<R> {
    fn is_seekable(&self) -> bool {
        true
    }

    fn byte_len(&self) -> Option<u64> {
        None
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn fixture(name: &str) -> std::fs::File {
        let path = std::path::Path::new(env!("CARGO_MANIFEST_DIR"))
            .join("tests/fixtures/local")
            .join(name);
        std::fs::File::open(&path).unwrap_or_else(|e| panic!("{}: {e}", path.display()))
    }

    #[test]
    fn an_mp3_with_id3_tags_and_a_cover() {
        let t = read_tags(fixture("tagged.mp3"), Some("mp3")).unwrap();
        assert_eq!(t.title.as_deref(), Some("Morning Tone"));
        assert_eq!(
            t.artists,
            vec!["Encore Fixtures".to_owned(), "Second Voice".to_owned()]
        );
        assert_eq!(t.album.as_deref(), Some("Test Tones"));
        assert_eq!(t.album_artist.as_deref(), Some("Encore Fixtures"));
        assert_eq!(t.track_number, Some(3));
        assert_eq!(t.disc_number, Some(1));
        assert_eq!(t.year, Some(2019));
        assert_eq!(t.genres, vec!["Ambient".to_owned()]);
        let ms = t.duration_ms.unwrap();
        assert!((900..=1200).contains(&ms), "{ms}");
        let cover = t.cover.expect("the embedded cover");
        assert_eq!(&cover.data[..4], b"\x89PNG");
    }

    #[test]
    fn a_flac_with_vorbis_comments_lyrics_and_an_id() {
        let t = read_tags(fixture("tagged.flac"), Some("flac")).unwrap();
        assert_eq!(t.title.as_deref(), Some("Evening Tone"));
        assert_eq!(t.artists, vec!["Encore Fixtures".to_owned()]);
        assert_eq!(t.album.as_deref(), Some("Test Tones"));
        assert_eq!(t.track_number, Some(4));
        assert_eq!(t.year, Some(2020));
        assert_eq!(
            t.musicbrainz_recording_id.as_deref(),
            Some("00000000-0000-4000-8000-000000000004")
        );
        let lyrics = t.lyrics.expect("lyrics");
        assert!(lyrics.contains("[00:00.50]First line"), "{lyrics}");
        let ms = t.duration_ms.unwrap();
        assert!((900..=1100).contains(&ms), "{ms}");
        assert!(t.cover.is_some(), "the FLAC picture block");
    }

    #[test]
    fn an_m4a_with_itunes_tags() {
        let t = read_tags(fixture("tagged.m4a"), Some("m4a")).unwrap();
        assert_eq!(t.title.as_deref(), Some("Noon Tone"));
        assert_eq!(t.artists, vec!["Encore Fixtures".to_owned()]);
        assert_eq!(t.album.as_deref(), Some("Test Tones"));
        assert_eq!(t.track_number, Some(5));
        let ms = t.duration_ms.unwrap();
        assert!((900..=1200).contains(&ms), "{ms}");
    }

    #[test]
    fn a_wav_with_an_info_list_after_the_sound() {
        let t = read_tags(fixture("tagged.wav"), Some("wav")).unwrap();
        assert_eq!(t.title.as_deref(), Some("Dawn Tone"));
        assert_eq!(t.artists, ["Encore Fixtures"]);
        assert_eq!(t.album.as_deref(), Some("Test Tones"));
        assert_eq!(t.genres, ["Ambient"]);
        assert_eq!(t.year, Some(2021));
        assert_eq!(t.track_number, Some(6));
        assert_eq!(t.duration_ms, Some(500));
    }

    #[test]
    fn replay_gain_values() {
        assert_eq!(gain_db("-6.50 dB"), Some(-6.5));
        assert_eq!(gain_db(" +1.2db "), Some(1.2));
        assert_eq!(gain_db("-3"), Some(-3.0));
        for bad in ["loud", "400 dB", "dB", "NaN", ""] {
            assert_eq!(gain_db(bad), None, "{bad}");
        }
        let t = read_tags(fixture("tagged.flac"), Some("flac")).unwrap();
        assert_eq!(t.track_gain_db, Some(-7.25));
        assert_eq!(t.album_gain_db, Some(-6.0));
    }

    /// One Ogg page holding one packet of under 255 bytes.
    fn ogg_page(kind: u8, granule: u64, sequence: u32, packet: &[u8]) -> Vec<u8> {
        assert!(packet.len() < 255);
        let mut page = b"OggS\0".to_vec();
        page.push(kind);
        page.extend(granule.to_le_bytes());
        page.extend(7u32.to_le_bytes());
        page.extend(sequence.to_le_bytes());
        page.extend([0; 4]);
        page.extend([1, packet.len() as u8]);
        page.extend_from_slice(packet);
        let mut crc = 0u32;
        for byte in &page {
            crc ^= u32::from(*byte) << 24;
            for _ in 0..8 {
                crc = (crc << 1) ^ if crc >> 31 == 1 { 0x04c1_1db7 } else { 0 };
            }
        }
        page[22..26].copy_from_slice(&crc.to_le_bytes());
        page
    }

    /// A second of silent mono Opus with these comments.
    fn opus_file(comments: &[&str]) -> std::io::Cursor<Vec<u8>> {
        let mut head = b"OpusHead".to_vec();
        head.extend([1, 1, 0, 0]);
        head.extend(48_000u32.to_le_bytes());
        head.extend([0, 0, 0]);
        let mut tags = b"OpusTags".to_vec();
        tags.extend(4u32.to_le_bytes());
        tags.extend(b"test");
        tags.extend((comments.len() as u32).to_le_bytes());
        for c in comments {
            tags.extend((c.len() as u32).to_le_bytes());
            tags.extend(c.as_bytes());
        }
        let mut file = ogg_page(2, 0, 0, &head);
        file.extend(ogg_page(0, 0, 1, &tags));
        // 50 packets of 20 ms of silence.
        for n in 1..=50u32 {
            let kind = if n == 50 { 4 } else { 0 };
            file.extend(ogg_page(
                kind,
                u64::from(n) * 960,
                n + 1,
                &[0xf8, 0xff, 0xfe],
            ));
        }
        std::io::Cursor::new(file)
    }

    #[test]
    fn an_opus_files_r128_gains() {
        // -1,792 / 256 = -7 dB toward -23 LUFS: -2 dB toward ReplayGain's -18.
        let t = read_tags(
            opus_file(&[
                "TITLE=Quiet Tone",
                "R128_TRACK_GAIN=-1792",
                "R128_ALBUM_GAIN=256",
                "REPLAYGAIN_TRACK_GAIN=-20.0 dB",
            ]),
            Some("opus"),
        )
        .unwrap();
        assert_eq!(t.title.as_deref(), Some("Quiet Tone"));
        assert_eq!(t.track_gain_db, Some(-2.0));
        assert_eq!(t.album_gain_db, Some(6.0));

        // Nothing but a whole number in range counts.
        let t = read_tags(
            opus_file(&["R128_TRACK_GAIN=-7.5 dB", "R128_ALBUM_GAIN=99999"]),
            Some("opus"),
        )
        .unwrap();
        assert_eq!((t.track_gain_db, t.album_gain_db), (None, None));
    }

    #[test]
    fn an_ogg_vorbis_file() {
        let t = read_tags(fixture("tagged.ogg"), Some("ogg")).unwrap();
        assert_eq!(t.title.as_deref(), Some("Night Tone"));
        assert_eq!(t.artists, vec!["Encore Fixtures".to_owned()]);
        assert_eq!(t.genres, vec!["Ambient".to_owned(), "Drone".to_owned()]);
    }

    #[test]
    fn a_file_with_no_tags_still_has_a_length() {
        let t = read_tags(fixture("untagged.mp3"), Some("mp3")).unwrap();
        assert_eq!(t.title, None);
        assert!(t.artists.is_empty());
        let ms = t.duration_ms.expect("counted from the packets");
        assert!((900..=1200).contains(&ms), "{ms}");
    }

    #[test]
    fn something_that_isnt_music_is_refused() {
        let bytes = std::io::Cursor::new(b"not a music file at all, just words".to_vec());
        assert!(matches!(
            read_tags(bytes, Some("mp3")),
            Err(TagError::Unsupported(_))
        ));
    }

    #[test]
    fn the_itunes_advisory_marks_a_song_explicit() {
        use symphonia::core::meta::{RawTag, RawTagSubField};
        let vorbis = |v: &str| Tag::new(RawTag::new("ITUNESADVISORY", v.to_owned()));
        for (value, explicit) in [("1", true), ("4", true), ("2", false), ("0", false)] {
            let mut t = LocalTags::default();
            apply(&mut t, &vorbis(value));
            assert_eq!(t.explicit, explicit, "{value}");
        }
        let txxx = Tag::new(RawTag::new_with_sub_fields(
            "TXXX",
            "1".to_owned(),
            vec![RawTagSubField::new(
                "DESCRIPTION",
                "iTunesAdvisory".to_owned(),
            )]
            .into_boxed_slice(),
        ));
        let mut t = LocalTags::default();
        apply(&mut t, &txxx);
        assert!(t.explicit);
        let mut mp4 = Tag::new(RawTag::new("rtng", 4u64));
        mp4.std = Some(StandardTag::ContentAdvisory(ContentAdvisory::Explicit));
        let mut t = LocalTags::default();
        apply(&mut t, &mp4);
        assert!(t.explicit);
        // Another TXXX frame says nothing about it.
        let other = Tag::new(RawTag::new_with_sub_fields(
            "TXXX",
            "1".to_owned(),
            vec![RawTagSubField::new("DESCRIPTION", "MOOD".to_owned())].into_boxed_slice(),
        ));
        let mut t = LocalTags::default();
        apply(&mut t, &other);
        assert!(!t.explicit);
    }

    #[test]
    fn names_come_from_file_names() {
        assert_eq!(
            name_from_file("03 - Some Artist - A Song.mp3"),
            ("A Song".into(), Some("Some Artist".into()))
        );
        assert_eq!(
            name_from_file("Some Artist - A Song.flac"),
            ("A Song".into(), Some("Some Artist".into()))
        );
        assert_eq!(name_from_file("03. A Song.m4a"), ("A Song".into(), None));
        assert_eq!(name_from_file("A_Song.ogg"), ("A Song".into(), None));
        assert_eq!(name_from_file("1979.mp3"), ("1979".into(), None));
        assert_eq!(name_from_file("track"), ("track".into(), None));
    }

    #[test]
    fn several_names_in_one_tag_are_split() {
        assert_eq!(split_names("A; B"), vec!["A", "B"]);
        assert_eq!(split_names("A / B"), vec!["A", "B"]);
        assert_eq!(split_names("AC/DC"), vec!["AC/DC"]);
        assert_eq!(split_names("A\0B"), vec!["A", "B"]);
        assert_eq!(year_of("2019-05-17"), Some(2019));
        assert_eq!(year_of("19"), None);
    }
}
