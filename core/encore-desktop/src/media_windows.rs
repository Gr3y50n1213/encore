//! System Media Transport Controls: the media keys, the volume overlay and the lock
//! screen on Windows. They belong to a window, so the app's own is found first.

use std::sync::{Mutex, PoisonError};

use windows::Foundation::{TimeSpan, TypedEventHandler};
use windows::Media::{
    AutoRepeatModeChangeRequestedEventArgs, MediaPlaybackAutoRepeatMode, MediaPlaybackStatus,
    MediaPlaybackType, PlaybackPositionChangeRequestedEventArgs,
    ShuffleEnabledChangeRequestedEventArgs, SystemMediaTransportControls,
    SystemMediaTransportControlsButton, SystemMediaTransportControlsButtonPressedEventArgs,
    SystemMediaTransportControlsTimelineProperties,
};
use windows::Storage::StorageFile;
use windows::Storage::Streams::RandomAccessStreamReference;
use windows::Win32::Foundation::HWND;
use windows::Win32::System::WinRT::ISystemMediaTransportControlsInterop;
use windows::core::HSTRING;
use windows_sys::Win32::System::Threading::GetCurrentProcessId;
use windows_sys::Win32::UI::WindowsAndMessaging::{
    EnumWindows, GetClassNameW, GetWindowThreadProcessId,
};

use super::{CommandHandler, MediaCommand, MediaRepeat, MediaStatus, MediaTrack, PlayState};
use crate::DesktopError;

/// The class of the Flutter runner's window (flutter/windows/runner/win32_window.cpp).
const WINDOW_CLASS: &str = "FLUTTER_RUNNER_WIN32_WINDOW";

/// `TimeSpan` counts tenths of a microsecond.
const TICKS_PER_MS: i64 = 10_000;

struct Search {
    process: u32,
    found: windows_sys::Win32::Foundation::HWND,
}

unsafe extern "system" fn look(
    window: windows_sys::Win32::Foundation::HWND,
    search: windows_sys::Win32::Foundation::LPARAM,
) -> windows_sys::core::BOOL {
    // SAFETY: `search` is the `Search` that `app_window` passes and outlives the call.
    let search = unsafe { &mut *(search as *mut Search) };
    let mut process = 0;
    // SAFETY: `window` is the one being enumerated.
    unsafe { GetWindowThreadProcessId(window, &mut process) };
    if process != search.process {
        return 1;
    }
    let mut class = [0u16; 64];
    // SAFETY: the buffer's length is passed with it.
    let length = unsafe { GetClassNameW(window, class.as_mut_ptr(), class.len() as i32) };
    let length = usize::try_from(length).unwrap_or(0).min(class.len());
    if String::from_utf16_lossy(&class[..length]) == WINDOW_CLASS {
        search.found = window;
        return 0;
    }
    1
}

fn app_window() -> Option<HWND> {
    let mut search = Search {
        // SAFETY: takes nothing and can't fail.
        process: unsafe { GetCurrentProcessId() },
        found: std::ptr::null_mut(),
    };
    // SAFETY: `look` is given a pointer to `search`, used only during this call.
    unsafe {
        EnumWindows(
            Some(look),
            std::ptr::from_mut(&mut search) as windows_sys::Win32::Foundation::LPARAM,
        )
    };
    (!search.found.is_null()).then(|| HWND(search.found.cast()))
}

fn unavailable(error: windows::core::Error) -> DesktopError {
    DesktopError::Unavailable(format!(
        "Windows' media controls can't start ({:#010x})",
        error.code().0
    ))
}

fn failed(error: windows::core::Error) -> DesktopError {
    DesktopError::Failed(format!(
        "Windows' media controls said no ({:#010x})",
        error.code().0
    ))
}

fn ticks(ms: i64) -> TimeSpan {
    TimeSpan {
        Duration: ms.max(0).saturating_mul(TICKS_PER_MS),
    }
}

#[derive(Debug)]
pub(super) struct Controls {
    smtc: SystemMediaTransportControls,
    duration_ms: Mutex<i64>,
}

// SAFETY: SystemMediaTransportControls is an agile WinRT object: it may be called from
// any thread.
unsafe impl Send for Controls {}
// SAFETY: as above.
unsafe impl Sync for Controls {}

impl Controls {
    pub(super) fn start(_app_name: &str, tell: CommandHandler) -> Result<Self, DesktopError> {
        let window = app_window()
            .ok_or_else(|| DesktopError::Unavailable("The app's window isn't there yet".into()))?;
        let interop = windows::core::factory::<
            SystemMediaTransportControls,
            ISystemMediaTransportControlsInterop,
        >()
        .map_err(unavailable)?;
        // SAFETY: `window` is this process's own window.
        let smtc: SystemMediaTransportControls =
            unsafe { interop.GetForWindow(window) }.map_err(unavailable)?;

        let for_buttons = tell.clone();
        smtc.ButtonPressed(&TypedEventHandler::<
            SystemMediaTransportControls,
            SystemMediaTransportControlsButtonPressedEventArgs,
        >::new(move |_, args| {
            if let Some(args) = args.as_ref() {
                let button = args.Button()?;
                let command = if button == SystemMediaTransportControlsButton::Play {
                    Some(MediaCommand::Play)
                } else if button == SystemMediaTransportControlsButton::Pause {
                    Some(MediaCommand::Pause)
                } else if button == SystemMediaTransportControlsButton::Stop {
                    Some(MediaCommand::Stop)
                } else if button == SystemMediaTransportControlsButton::Next {
                    Some(MediaCommand::Next)
                } else if button == SystemMediaTransportControlsButton::Previous {
                    Some(MediaCommand::Previous)
                } else {
                    None
                };
                if let Some(command) = command {
                    for_buttons(command);
                }
            }
            Ok(())
        }))
        .map_err(unavailable)?;

        let for_seek = tell.clone();
        smtc.PlaybackPositionChangeRequested(&TypedEventHandler::<
            SystemMediaTransportControls,
            PlaybackPositionChangeRequestedEventArgs,
        >::new(move |_, args| {
            if let Some(args) = args.as_ref() {
                let at = args.RequestedPlaybackPosition()?.Duration / TICKS_PER_MS;
                for_seek(MediaCommand::SeekTo(at.max(0)));
            }
            Ok(())
        }))
        .map_err(unavailable)?;

        let for_shuffle = tell.clone();
        smtc.ShuffleEnabledChangeRequested(&TypedEventHandler::<
            SystemMediaTransportControls,
            ShuffleEnabledChangeRequestedEventArgs,
        >::new(move |_, args| {
            if let Some(args) = args.as_ref() {
                for_shuffle(MediaCommand::SetShuffle(args.RequestedShuffleEnabled()?));
            }
            Ok(())
        }))
        .map_err(unavailable)?;

        let for_repeat = tell;
        smtc.AutoRepeatModeChangeRequested(&TypedEventHandler::<
            SystemMediaTransportControls,
            AutoRepeatModeChangeRequestedEventArgs,
        >::new(move |_, args| {
            if let Some(args) = args.as_ref() {
                let mode = args.RequestedAutoRepeatMode()?;
                let repeat = if mode == MediaPlaybackAutoRepeatMode::List {
                    MediaRepeat::All
                } else if mode == MediaPlaybackAutoRepeatMode::Track {
                    MediaRepeat::One
                } else {
                    MediaRepeat::Off
                };
                for_repeat(MediaCommand::SetRepeat(repeat));
            }
            Ok(())
        }))
        .map_err(unavailable)?;

        // Nothing is shown until there is a song.
        smtc.SetIsEnabled(false).map_err(unavailable)?;
        Ok(Self {
            smtc,
            duration_ms: Mutex::new(0),
        })
    }

    fn duration(&self) -> i64 {
        *self
            .duration_ms
            .lock()
            .unwrap_or_else(PoisonError::into_inner)
    }

    pub(super) fn set_track(&self, track: Option<&MediaTrack>) -> Result<(), DesktopError> {
        *self
            .duration_ms
            .lock()
            .unwrap_or_else(PoisonError::into_inner) = track.map_or(0, |t| t.duration_ms);
        self.show(track).map_err(failed)
    }

    fn show(&self, track: Option<&MediaTrack>) -> windows::core::Result<()> {
        let updater = self.smtc.DisplayUpdater()?;
        updater.ClearAll()?;
        let Some(track) = track else {
            updater.Update()?;
            return self.smtc.SetIsEnabled(false);
        };
        self.smtc.SetIsEnabled(true)?;
        self.smtc.SetIsPlayEnabled(true)?;
        self.smtc.SetIsPauseEnabled(true)?;
        self.smtc.SetIsStopEnabled(true)?;
        updater.SetType(MediaPlaybackType::Music)?;
        let music = updater.MusicProperties()?;
        music.SetTitle(&HSTRING::from(track.title.as_str()))?;
        music.SetArtist(&HSTRING::from(track.artist.as_str()))?;
        music.SetAlbumTitle(&HSTRING::from(track.album.as_str()))?;
        // A cover that can't be read leaves the song without one.
        if let Some(path) = &track.art_path {
            let cover = StorageFile::GetFileFromPathAsync(&HSTRING::from(path.as_str()))
                .and_then(|opening| opening.join())
                .and_then(|file| RandomAccessStreamReference::CreateFromFile(&file));
            if let Ok(cover) = cover {
                updater.SetThumbnail(&cover)?;
            }
        }
        updater.Update()
    }

    pub(super) fn set_status(&self, status: &MediaStatus) -> Result<(), DesktopError> {
        self.apply(status).map_err(failed)
    }

    fn apply(&self, status: &MediaStatus) -> windows::core::Result<()> {
        self.smtc.SetPlaybackStatus(match status.state {
            PlayState::Playing => MediaPlaybackStatus::Playing,
            PlayState::Paused => MediaPlaybackStatus::Paused,
            PlayState::Stopped => MediaPlaybackStatus::Stopped,
        })?;
        self.smtc.SetIsNextEnabled(status.can_next)?;
        self.smtc.SetIsPreviousEnabled(status.can_previous)?;
        self.smtc.SetShuffleEnabled(status.shuffle)?;
        self.smtc.SetAutoRepeatMode(match status.repeat {
            MediaRepeat::Off => MediaPlaybackAutoRepeatMode::None,
            MediaRepeat::All => MediaPlaybackAutoRepeatMode::List,
            MediaRepeat::One => MediaPlaybackAutoRepeatMode::Track,
        })?;
        self.timeline(status.position_ms)
    }

    fn timeline(&self, position_ms: i64) -> windows::core::Result<()> {
        let end = self.duration();
        let line = SystemMediaTransportControlsTimelineProperties::new()?;
        line.SetStartTime(ticks(0))?;
        line.SetMinSeekTime(ticks(0))?;
        line.SetEndTime(ticks(end))?;
        line.SetMaxSeekTime(ticks(end))?;
        line.SetPosition(ticks(position_ms.min(end)))?;
        self.smtc.UpdateTimelineProperties(&line)
    }

    pub(super) fn seeked(&self, position_ms: i64) -> Result<(), DesktopError> {
        self.timeline(position_ms).map_err(failed)
    }

    pub(super) fn address(&self) -> String {
        "SMTC".into()
    }
}
