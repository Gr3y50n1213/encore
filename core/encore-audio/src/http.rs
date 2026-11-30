//! A song over HTTP, read as it plays: one streaming `GET` with a `Range` from where the
//! decoder is, a bounded read-ahead, a new request on a seek, and more tries from the same byte
//! when the connection breaks (a long pause lets a server close it).
//!
//! Redirects are followed here: the media server's headers (its sign-in) never go to another
//! host, and HTTPS never turns into plain HTTP.
//!
//! `Read` blocks, so this is used only from the engine's own threads. A read that waits can be
//! stopped through its [`ReaderCtl`].

use std::io::{self, Read, Seek, SeekFrom};
use std::pin::pin;
use std::sync::{Arc, Mutex, OnceLock};
use std::time::Duration;

use reqwest::header;
use symphonia::core::io::MediaSource;
use tokio::runtime::Runtime;
use tokio::sync::mpsc;
use url::Url;

use crate::error::{FailKind, Failure};
use crate::source::ReaderCtl;

/// Chunks the connection may read ahead of the decoder (each is what one network read gave).
const CHUNKS_AHEAD: usize = 128;
const CONNECT_TIMEOUT: Duration = Duration::from_secs(15);
/// The longest wait for a reply, and then for each piece of it.
const WAIT_TIMEOUT: Duration = Duration::from_secs(30);
/// How often a waiting read looks whether it should stop.
const POLL: Duration = Duration::from_millis(25);
/// A broken or busy connection is tried this many more times, waiting longer each time.
const RETRIES: u32 = 3;
const RETRY_WAIT: Duration = Duration::from_millis(500);
/// A seek this far ahead reads through instead of asking again.
const SKIP_FORWARD: u64 = 512 * 1024;
const REDIRECTS: usize = 5;

/// One small runtime drives every connection.
fn runtime() -> Result<&'static Runtime, Failure> {
    static RUNTIME: OnceLock<Option<Runtime>> = OnceLock::new();
    RUNTIME
        .get_or_init(|| {
            tokio::runtime::Builder::new_multi_thread()
                .worker_threads(1)
                .thread_name("encore-audio-net")
                .enable_all()
                .build()
                .ok()
        })
        .as_ref()
        .ok_or_else(|| Failure::network("The network can't be used"))
}

fn stopped() -> Failure {
    Failure::network("Stopped")
}

/// Runs `work`, giving up as soon as the read is cancelled (`None`).
fn wait<T>(runtime: &Runtime, ctl: &ReaderCtl, work: impl Future<Output = T>) -> Option<T> {
    ctl.set_waiting(true);
    let out = runtime.block_on(async {
        let mut work = pin!(work);
        loop {
            if ctl.is_cancelled() {
                return None;
            }
            if let Ok(out) = tokio::time::timeout(POLL, work.as_mut()).await {
                return Some(out);
            }
        }
    });
    ctl.set_waiting(false);
    out
}

type Piece = Result<Vec<u8>, &'static str>;

/// The reply being read.
struct Body {
    pieces: mpsc::Receiver<Piece>,
    piece: Vec<u8>,
    taken: usize,
    /// Bytes to pass over before the next one the decoder wants.
    skip: u64,
}

/// Why one try at a request did not give a reply to read.
enum Attempt {
    Again(Failure),
    GiveUp(Failure),
}

pub(crate) struct HttpSource {
    client: reqwest::Client,
    /// The fingerprint of a certificate that was refused.
    rejected: Arc<Mutex<Option<String>>>,
    url: Url,
    headers: Vec<(String, String)>,
    ctl: Arc<ReaderCtl>,
    runtime: &'static Runtime,
    len: Option<u64>,
    seekable: bool,
    pos: u64,
    body: Option<Body>,
    /// Tries since the last byte arrived.
    retries: u32,
    mime: Option<String>,
}

// Hand-written: the address and headers carry the token.
impl std::fmt::Debug for HttpSource {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("HttpSource")
            .field("len", &self.len)
            .field("pos", &self.pos)
            .field("seekable", &self.seekable)
            .finish_non_exhaustive()
    }
}

impl HttpSource {
    /// Sends the first request. Returns the reader and the reply's content type.
    pub(crate) fn open(
        address: &str,
        headers: &[(String, String)],
        certificate_sha256: Option<&str>,
        ctl: Arc<ReaderCtl>,
    ) -> Result<(HttpSource, Option<String>), Failure> {
        let url = Url::parse(address)
            .map_err(|_| Failure::network("The song's address isn't a web address"))?;
        let setup = || Failure::network("A connection can't be set up");
        let (tls, rejected) =
            encore_sources::http::tls_config(certificate_sha256).map_err(|_| setup())?;
        let client = reqwest::Client::builder()
            .use_preconfigured_tls(tls)
            .connect_timeout(CONNECT_TIMEOUT)
            .redirect(reqwest::redirect::Policy::none())
            .build()
            .map_err(|_| setup())?;
        let mut source = HttpSource {
            client,
            rejected,
            url,
            headers: headers.to_vec(),
            ctl,
            runtime: runtime()?,
            len: None,
            seekable: false,
            pos: 0,
            body: None,
            retries: 0,
            mime: None,
        };
        source.connect()?;
        let mime = source.mime.clone();
        Ok((source, mime))
    }

    /// A reply to read from `pos`, with the retries.
    fn connect(&mut self) -> Result<(), Failure> {
        loop {
            match self.attempt() {
                Ok(()) => return Ok(()),
                Err(Attempt::GiveUp(f)) => return Err(f),
                Err(Attempt::Again(f)) => self.back_off(f)?,
            }
        }
    }

    /// Waits before another try, or gives up with `failure`.
    fn back_off(&mut self, failure: Failure) -> Result<(), Failure> {
        if self.retries >= RETRIES {
            return Err(failure);
        }
        self.retries += 1;
        let pause = RETRY_WAIT * self.retries;
        wait(self.runtime, &self.ctl, async move {
            tokio::time::sleep(pause).await;
        })
        .ok_or_else(stopped)
    }

    fn attempt(&mut self) -> Result<(), Attempt> {
        let mut url = self.url.clone();
        let mut with_headers = true;
        for _ in 0..=REDIRECTS {
            let mut request = self.client.get(url.clone());
            if with_headers {
                for (name, value) in &self.headers {
                    request = request.header(name, value);
                }
            }
            let request = request.header(header::RANGE, format!("bytes={}-", self.pos));
            let sent = wait(self.runtime, &self.ctl, async {
                tokio::time::timeout(WAIT_TIMEOUT, request.send()).await
            })
            .ok_or_else(|| Attempt::GiveUp(stopped()))?;
            let reply = match sent {
                Err(_) => {
                    return Err(Attempt::Again(Failure::network(
                        "The server didn't answer in time",
                    )));
                }
                Ok(Err(_)) => {
                    if self
                        .rejected
                        .lock()
                        .ok()
                        .and_then(|mut r| r.take())
                        .is_some()
                    {
                        return Err(Attempt::GiveUp(Failure::new(
                            FailKind::Certificate,
                            "The server's certificate isn't trusted",
                        )));
                    }
                    return Err(Attempt::Again(Failure::network(
                        "The server can't be reached",
                    )));
                }
                Ok(Ok(reply)) => reply,
            };
            let status = reply.status().as_u16();
            if matches!(status, 301 | 302 | 303 | 307 | 308) {
                let next = reply
                    .headers()
                    .get(header::LOCATION)
                    .and_then(|v| v.to_str().ok())
                    .and_then(|v| url.join(v).ok())
                    .filter(|n| matches!(n.scheme(), "http" | "https"))
                    .filter(|n| !(url.scheme() == "https" && n.scheme() == "http"))
                    .ok_or_else(|| {
                        Attempt::GiveUp(Failure::network(
                            "The server sent the player somewhere it won't go",
                        ))
                    })?;
                // The sign-in stays with the server it was made for.
                let same = next.origin() == self.url.origin()
                    || (next.host_str() == self.url.host_str()
                        && self.url.scheme() == "http"
                        && next.scheme() == "https");
                with_headers = with_headers && same;
                url = next;
                continue;
            }
            return self.accept(status, reply);
        }
        Err(Attempt::GiveUp(Failure::network(
            "The server redirected too many times",
        )))
    }

    fn accept(&mut self, status: u16, reply: reqwest::Response) -> Result<(), Attempt> {
        let text = |name: header::HeaderName| {
            reply
                .headers()
                .get(name)
                .and_then(|v| v.to_str().ok())
                .map(str::to_owned)
        };
        let skip = match status {
            206 => {
                let total = text(header::CONTENT_RANGE)
                    .and_then(|v| v.rsplit('/').next().and_then(|t| t.parse().ok()));
                self.len = total.or_else(|| reply.content_length().map(|l| self.pos + l));
                self.seekable = true;
                0
            }
            200 => {
                if self.pos == 0 {
                    self.len = reply.content_length();
                    self.seekable = text(header::ACCEPT_RANGES).is_some_and(|v| v == "bytes");
                } else {
                    // The server ignored the range: pass over what was already read.
                    self.seekable = false;
                }
                self.pos
            }
            // Past the end.
            416 => {
                self.len = Some(self.pos);
                self.body = None;
                return Ok(());
            }
            401 | 403 => {
                return Err(Attempt::GiveUp(Failure::new(
                    FailKind::Unauthorized,
                    "The server refused the sign-in",
                )));
            }
            404 | 410 => {
                return Err(Attempt::GiveUp(Failure::new(
                    FailKind::NotFound,
                    "The server no longer has this song",
                )));
            }
            408 | 429 | 500..=599 => {
                return Err(Attempt::Again(Failure::network(format!(
                    "The server answered {status}"
                ))));
            }
            other => {
                return Err(Attempt::GiveUp(Failure::network(format!(
                    "The server answered {other}"
                ))));
            }
        };
        if let Some(mime) = text(header::CONTENT_TYPE) {
            self.mime = Some(mime);
        }
        let (send, pieces) = mpsc::channel::<Piece>(CHUNKS_AHEAD);
        let mut reply = reply;
        self.runtime.spawn(async move {
            loop {
                let piece = match tokio::time::timeout(WAIT_TIMEOUT, reply.chunk()).await {
                    Ok(Ok(Some(bytes))) => Ok(bytes.to_vec()),
                    Ok(Ok(None)) => break,
                    Ok(Err(_)) => Err("The connection broke"),
                    Err(_) => Err("The server stopped sending"),
                };
                let last = piece.is_err();
                // A closed channel: the reader moved on.
                if send.send(piece).await.is_err() || last {
                    break;
                }
            }
        });
        self.body = Some(Body {
            pieces,
            piece: Vec::new(),
            taken: 0,
            skip,
        });
        Ok(())
    }

    /// The connection broke part way: another one from the same byte, when that can work.
    fn broke(&mut self, why: &str) -> Result<(), Failure> {
        self.body = None;
        let failure = Failure::network(why);
        // A stream made on the fly (a transcode) can't be picked up again.
        if !self.seekable && self.pos > 0 {
            return Err(failure);
        }
        self.back_off(failure)
    }

    fn read_some(&mut self, out: &mut [u8]) -> Result<usize, Failure> {
        loop {
            if self.len.is_some_and(|l| self.pos >= l) {
                return Ok(0);
            }
            let Some(body) = self.body.as_mut() else {
                self.connect()?;
                continue;
            };
            let left = body.piece.len() - body.taken;
            if left > 0 {
                if body.skip > 0 {
                    let passed = body.skip.min(left as u64);
                    body.taken += passed as usize;
                    body.skip -= passed;
                    continue;
                }
                let n = left.min(out.len());
                out[..n].copy_from_slice(&body.piece[body.taken..body.taken + n]);
                body.taken += n;
                self.pos += n as u64;
                self.retries = 0;
                return Ok(n);
            }
            match wait(self.runtime, &self.ctl, body.pieces.recv()) {
                None => return Err(stopped()),
                Some(Some(Ok(piece))) => {
                    body.piece = piece;
                    body.taken = 0;
                }
                Some(Some(Err(why))) => self.broke(why)?,
                Some(None) => {
                    if self.len.is_some_and(|l| self.pos < l) {
                        self.broke("The server stopped before the end")?;
                    } else {
                        self.len = Some(self.pos);
                        self.body = None;
                        return Ok(0);
                    }
                }
            }
        }
    }
}

impl Read for HttpSource {
    fn read(&mut self, out: &mut [u8]) -> io::Result<usize> {
        if out.is_empty() {
            return Ok(0);
        }
        self.read_some(out).map_err(|failure| {
            if !self.ctl.is_cancelled() {
                self.ctl.fail(failure.clone());
            }
            // Never `Interrupted`: readers try that kind again for ever.
            io::Error::other(failure.message)
        })
    }
}

impl Seek for HttpSource {
    fn seek(&mut self, to: SeekFrom) -> io::Result<u64> {
        let target = match to {
            SeekFrom::Start(p) => Some(p),
            SeekFrom::Current(d) => self.pos.checked_add_signed(d),
            SeekFrom::End(d) => self.len.and_then(|l| l.checked_add_signed(d)),
        };
        let target = target.ok_or_else(|| io::Error::from(io::ErrorKind::InvalidInput))?;
        if target != self.pos {
            match self.body.as_mut() {
                Some(body) if target > self.pos && target - self.pos <= SKIP_FORWARD => {
                    body.skip += target - self.pos;
                }
                _ => self.body = None,
            }
            self.pos = target;
        }
        Ok(target)
    }
}

impl MediaSource for HttpSource {
    fn is_seekable(&self) -> bool {
        self.seekable && self.len.is_some()
    }

    fn byte_len(&self) -> Option<u64> {
        self.len
    }
}
