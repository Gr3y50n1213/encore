# ADR core-0035: Opus gains, and loudness the sound analysis measured

Date: 30 November 2026
Status: accepted (finish run)

## Context
Plan section 8 asks for volume normalization from ReplayGain tags or loudness measured by the companion server. ADR android-0012 found the core gave no measured loudness, and ADR core-0034 left Opus's own gain tags unread. The sound analysis (ADR core-0019) already measures each song's integrated loudness on the devices, and the companion shares the results.

## Decision
- **Opus.** A file on the device with `R128_TRACK_GAIN` or `R128_ALBUM_GAIN` (RFC 7845: whole numbers of 1/256 dB toward -23 LUFS) gets that gain plus 5 dB, ReplayGain's level of -18 LUFS. They win over `REPLAYGAIN_*` tags in the same file. The header's output gain is the decoder's to apply. Device files are read once more.
- **Measured loudness fills the same two fields.** A song whose source gives neither gain gets `Song.track_gain_db` from its analysis: -18 minus the stored loudness, plus 3.01 dB first, because the analysis measures the channels mixed to one. No call and no type changed, so every platform that applies ReplayGain uses it, under its own volume normalization switch.
- **Albums.** `Song.album_gain_db` is the mean power of the album's songs, only when every one of them is analysed. A source's own gain, of either kind, is never mixed with a measured one.

## Consequences
- It works without a companion too, from the device's own analysis; with one, from any device's.
- With sound analysis off and nothing synced, nothing changes. Deleting the analysis removes the measured gains.
- The measure comes from about 30 seconds of each song, so it is rougher than a ReplayGain scan of the whole song. Until a whole album is analysed, its songs are levelled one by one.
- The 3 dB assumes a stereo song whose channels are alike; a mono song comes out about 3 dB quieter than its neighbours.

## Unverified
- Not heard on a device. How close the measure comes to a full scan on real music is not measured.
