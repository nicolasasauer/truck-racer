//! WebSocket-Zugang für Browser, die kein UDP dürfen. Bewusst klein und ohne Abhängigkeiten:
//! nur was das Spiel braucht (RFC 6455, kurze Nachrichten, keine Erweiterungen).
//! Lauscht unverschlüsselt auf 127.0.0.1, TLS macht der Webserver davor (siehe einrichten.sh).

use crate::{netz, Raus, Server};
use std::collections::HashMap;
use std::io::{self, BufRead, BufReader, Read, Write};
use std::net::{IpAddr, Shutdown, TcpListener, TcpStream};
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::mpsc::{sync_channel, Receiver, SyncSender};
use std::sync::{Arc, Mutex, MutexGuard};
use std::time::{Duration, Instant};

const NACHRICHT_MAX: usize = 4096;
const LEITUNGEN_MAX: usize = 1000;
const LEITUNGEN_JE_IP: usize = 20;
const WARTESCHLANGE: usize = 256; // Nachrichten, danach gilt der Empfänger als weg
const STILLE: Duration = Duration::from_secs(20); // das Spiel meldet sich alle 3 s

/// Spielzustand und offene Leitungen hinter einem gemeinsamen Schloss.
#[derive(Default)]
pub struct Zentrale {
    pub server: Server,
    leitungen: HashMap<u64, (SyncSender<Raus>, TcpStream, IpAddr)>,
    nummer: u64,
}

impl Zentrale {
    /// Ob von diesem Anschluss noch eine Leitung dazukommen darf. Vom eigenen Rechner immer: Dann fehlt
    /// X-Forwarded-For, und alle Browser teilen sich die Adresse des Webservers.
    fn darf(&self, ip: IpAddr) -> bool {
        ip.is_loopback() || self.leitungen.values().filter(|l| l.2 == ip).count() < LEITUNGEN_JE_IP
    }

    /// Stellt alles zu, was sich im Server angesammelt hat. Blockiert nie.
    pub fn zustellen(&mut self) {
        for (an, was) in std::mem::take(&mut self.server.post) {
            let schluss = matches!(was, Raus::Schluss);
            let Some((s, strom, _)) = self.leitungen.get(&an) else { continue };
            if s.try_send(was).is_err() {
                let _ = strom.shutdown(Shutdown::Both); // kommt nicht hinterher oder ist weg
            } else if !schluss {
                continue;
            }
            self.leitungen.remove(&an);
        }
    }
}

pub fn sperren(z: &Mutex<Zentrale>) -> MutexGuard<'_, Zentrale> {
    z.lock().unwrap_or_else(|e| e.into_inner())
}

pub fn lauschen(l: TcpListener, z: Arc<Mutex<Zentrale>>) {
    let offen = Arc::new(AtomicUsize::new(0));
    for strom in l.incoming() {
        let Ok(strom) = strom else {
            std::thread::sleep(Duration::from_millis(50)); // z. B. keine Dateinummern mehr frei
            continue;
        };
        if offen.load(Ordering::Relaxed) >= LEITUNGEN_MAX {
            continue;
        }
        offen.fetch_add(1, Ordering::Relaxed);
        let (z, o) = (z.clone(), offen.clone());
        let faden = std::thread::Builder::new().stack_size(128 * 1024).spawn(move || {
            let _ = bedienen(strom, &z);
            o.fetch_sub(1, Ordering::Relaxed);
        });
        if faden.is_err() {
            offen.fetch_sub(1, Ordering::Relaxed);
        }
    }
}

fn bedienen(mut strom: TcpStream, z: &Mutex<Zentrale>) -> io::Result<()> {
    strom.set_nodelay(true)?;
    strom.set_read_timeout(Some(STILLE))?;
    strom.set_write_timeout(Some(Duration::from_secs(5)))?;
    let mut lesen = BufReader::new(strom.try_clone()?);
    let (schluessel, weiter) = kopf(&mut lesen)?;
    let Some(schluessel) = schluessel else {
        return strom.write_all(b"HTTP/1.1 426 Upgrade Required\r\nUpgrade: websocket\r\nConnection: close\r\nContent-Type: text/plain\r\nContent-Length: 18\r\n\r\nHolzlaster-Server\n");
    };
    // Der Angabe des vorgeschalteten Webservers nur glauben, wenn er auf demselben Rechner läuft
    let von = strom.peer_addr()?.ip();
    let ip = weiter.filter(|_| von.is_loopback()).unwrap_or(von);
    let (s, r) = sync_channel(WARTESCHLANGE);
    let id = {
        let mut z = sperren(z);
        if !z.darf(netz(ip)) {
            drop(z);
            return strom.write_all(b"HTTP/1.1 429 Too Many Requests\r\nConnection: close\r\nContent-Length: 0\r\n\r\n");
        }
        z.nummer += 1;
        let id = z.nummer;
        z.leitungen.insert(id, (s, strom.try_clone()?, netz(ip)));
        id
    };
    let ende = begruesst(strom, r, &schluessel).and_then(|_| empfangen(&mut lesen, id, ip, z));
    let mut z = sperren(z);
    z.leitungen.remove(&id);
    z.server.web_weg(id);
    z.zustellen();
    ende
}

/// Nimmt die Leitung an und startet den Faden, der darauf schreibt.
fn begruesst(mut strom: TcpStream, r: Receiver<Raus>, schluessel: &str) -> io::Result<()> {
    write!(strom, "HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: {}\r\n\r\n", antwort(schluessel))?;
    std::thread::Builder::new().stack_size(128 * 1024).spawn(move || schreiben(strom, r)).map(|_| ())
}

fn empfangen(lesen: &mut impl Read, id: u64, ip: IpAddr, z: &Mutex<Zentrale>) -> io::Result<()> {
    let (mut ganz, mut art) = (Vec::new(), 0u8);
    loop {
        let (fertig, code, daten) = rahmen(lesen)?;
        match code {
            0 if art != 0 => {}
            1 | 2 if art == 0 => art = code,
            8 => return Ok(()),
            9 => {
                let mut z = sperren(z);
                z.server.post.push((id, Raus::Pong(daten)));
                z.zustellen();
                continue;
            }
            10 => continue,
            _ => return Err(io::ErrorKind::InvalidData.into()),
        }
        ganz.extend(daten);
        if ganz.len() > NACHRICHT_MAX {
            return Err(io::ErrorKind::InvalidData.into());
        }
        if !fertig {
            continue;
        }
        let nachricht = std::mem::take(&mut ganz);
        let mut z = sperren(z);
        if art == 1 {
            z.server.web_text(id, ip, &String::from_utf8_lossy(&nachricht), Instant::now());
        } else {
            z.server.web_daten(id, nachricht, Instant::now());
        }
        z.zustellen();
        art = 0;
    }
}

fn schreiben(mut strom: TcpStream, r: Receiver<Raus>) {
    for was in r {
        let (code, daten) = match was {
            Raus::Text(t) => (1, t.into_bytes()),
            Raus::Daten(d) => (2, d),
            Raus::Pong(d) => (10, d),
            Raus::Schluss => (8, vec![]),
        };
        let mut b = vec![0x80 | code];
        if daten.len() < 126 {
            b.push(daten.len() as u8);
        } else {
            b.push(126);
            b.extend((daten.len() as u16).to_be_bytes()); // passt, mehr als NACHRICHT_MAX kommt nie herein
        }
        b.extend(daten);
        if strom.write_all(&b).is_err() || code == 8 {
            break;
        }
    }
    let _ = strom.shutdown(Shutdown::Both);
}

/// Liest einen Rahmen vom Browser: (letzter Teil, Art, Inhalt).
fn rahmen(r: &mut impl Read) -> io::Result<(bool, u8, Vec<u8>)> {
    let mut k = [0u8; 2];
    r.read_exact(&mut k)?;
    let (fertig, code) = (k[0] & 0x80 != 0, k[0] & 0x0f);
    let mut n = (k[1] & 0x7f) as usize;
    // Ohne Maske oder mit Erweiterungen ist es kein Browser und nicht unser Spiel
    if k[0] & 0x70 != 0 || k[1] & 0x80 == 0 || n == 127 || (code >= 8 && (n > 125 || !fertig)) {
        return Err(io::ErrorKind::InvalidData.into());
    }
    if n == 126 {
        let mut l = [0u8; 2];
        r.read_exact(&mut l)?;
        n = u16::from_be_bytes(l) as usize;
    }
    if n > NACHRICHT_MAX {
        return Err(io::ErrorKind::InvalidData.into());
    }
    let mut maske = [0u8; 4];
    r.read_exact(&mut maske)?;
    let mut d = vec![0u8; n];
    r.read_exact(&mut d)?;
    d.iter_mut().enumerate().for_each(|(i, b)| *b ^= maske[i % 4]);
    Ok((fertig, code, d))
}

/// Liest die HTTP-Anfrage: (Sec-WebSocket-Key, echte Adresse laut vorgeschaltetem Webserver).
fn kopf(r: &mut impl BufRead) -> io::Result<(Option<String>, Option<IpAddr>)> {
    let (mut schluessel, mut weiter, mut rest) = (None, None, 8192u64);
    loop {
        let mut zeile = String::new();
        let n = r.by_ref().take(rest).read_line(&mut zeile)? as u64;
        rest -= n;
        if !zeile.ends_with('\n') {
            return Err(io::ErrorKind::InvalidData.into()); // abgebrochen oder zu lang
        }
        if zeile.trim().is_empty() {
            return Ok((schluessel, weiter));
        }
        if let Some((name, wert)) = zeile.split_once(':') {
            if name.eq_ignore_ascii_case("sec-websocket-key") {
                schluessel = Some(wert.trim().to_string());
            } else if name.eq_ignore_ascii_case("x-forwarded-for") {
                // Der letzte Eintrag stammt vom eigenen Webserver, alles davor kann erfunden sein
                weiter = wert.rsplit(',').next().and_then(|a| a.trim().parse().ok());
            }
        }
    }
}

fn antwort(schluessel: &str) -> String {
    base64(&sha1(format!("{schluessel}258EAFA5-E914-47DA-95CA-C5AB0DC85B11").as_bytes()))
}

fn sha1(daten: &[u8]) -> [u8; 20] {
    let mut h = [0x67452301u32, 0xEFCDAB89, 0x98BADCFE, 0x10325476, 0xC3D2E1F0];
    let mut m = daten.to_vec();
    m.push(0x80);
    m.resize((daten.len() + 9).next_multiple_of(64) - 8, 0);
    m.extend((daten.len() as u64 * 8).to_be_bytes());
    for block in m.chunks(64) {
        let mut w = [0u32; 80];
        for i in 0..80 {
            w[i] = if i < 16 {
                u32::from_be_bytes([block[i * 4], block[i * 4 + 1], block[i * 4 + 2], block[i * 4 + 3]])
            } else {
                (w[i - 3] ^ w[i - 8] ^ w[i - 14] ^ w[i - 16]).rotate_left(1)
            };
        }
        let [mut a, mut b, mut c, mut d, mut e] = h;
        for (i, w) in w.iter().enumerate() {
            let (f, k) = match i / 20 {
                0 => ((b & c) | (!b & d), 0x5A827999),
                1 => (b ^ c ^ d, 0x6ED9EBA1),
                2 => ((b & c) | (b & d) | (c & d), 0x8F1BBCDC),
                _ => (b ^ c ^ d, 0xCA62C1D6u32),
            };
            let t = a.rotate_left(5).wrapping_add(f).wrapping_add(e).wrapping_add(k).wrapping_add(*w);
            (e, d, c, b, a) = (d, c, b.rotate_left(30), a, t);
        }
        for (h, x) in h.iter_mut().zip([a, b, c, d, e]) {
            *h = h.wrapping_add(x);
        }
    }
    let mut aus = [0u8; 20];
    h.iter().enumerate().for_each(|(i, x)| aus[i * 4..i * 4 + 4].copy_from_slice(&x.to_be_bytes()));
    aus
}

fn base64(d: &[u8]) -> String {
    const A: &[u8; 64] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    let mut s = String::new();
    for t in d.chunks(3) {
        let n = (t[0] as u32) << 16 | (*t.get(1).unwrap_or(&0) as u32) << 8 | *t.get(2).unwrap_or(&0) as u32;
        for i in 0..4 {
            s.push(if i <= t.len() { A[(n >> (18 - 6 * i) & 63) as usize] as char } else { '=' });
        }
    }
    s
}

#[cfg(test)]
mod tests {
    use super::*;
    fn hex(d: &[u8]) -> String {
        d.iter().map(|b| format!("{b:02x}")).collect()
    }

    #[test]
    fn handschlag() {
        assert_eq!(antwort("dGhlIHNhbXBsZSBub25jZQ=="), "s3pPLMBiTxaQ9kYGzzhZRbK+xOo="); // Beispiel aus RFC 6455
        assert_eq!(hex(&sha1(b"")), "da39a3ee5e6b4b0d3255bfef95601890afd80709");
        // Längen rund um die Blockgrenze, geprüft mit sha1sum
        assert_eq!(hex(&sha1(&[b'a'; 55])), "c1c8bbdc22796e28c0e15163d20899b65621d65a");
        assert_eq!(hex(&sha1(&[b'a'; 56])), "c2db330f6083854c99d4b5bfb6e8f29f201be699");
        assert_eq!(hex(&sha1(&[b'a'; 64])), "0098ba824b5c16427bd7a1122a5a442a25ec644d");
        let (k, ip) = kopf(&mut &b"GET / HTTP/1.1\r\nsec-websocket-KEY:  abc \r\nX-Forwarded-For: 1.1.1.1, 2.2.2.2\r\n\r\n"[..]).unwrap();
        assert_eq!((k.as_deref(), ip), (Some("abc"), Some("2.2.2.2".parse().unwrap())));
        assert!(kopf(&mut &[b'x'; 9000][..]).is_err());
    }

    #[test]
    fn leitungen_je_anschluss() {
        let l = TcpListener::bind("127.0.0.1:0").unwrap();
        let (ziel, z) = (l.local_addr().unwrap(), Arc::new(Mutex::new(Zentrale::default())));
        let zz = z.clone();
        std::thread::spawn(move || lauschen(l, zz));
        let kommt = |von: &str| {
            let mut s = TcpStream::connect(ziel).unwrap();
            write!(s, "GET / HTTP/1.1\r\nSec-WebSocket-Key: abc\r\n{von}\r\n").unwrap();
            let mut b = [0; 12];
            s.read_exact(&mut b).unwrap();
            (b.ends_with(b"101"), s)
        };
        let fremd = "X-Forwarded-For: 2001:db8::1\r\n";
        let mut offen: Vec<_> = (0..LEITUNGEN_JE_IP).map(|_| kommt(fremd)).collect();
        assert!(offen.iter().all(|o| o.0));
        assert!(!kommt("X-Forwarded-For: 2001:db8::2\r\n").0, "dasselbe /64 ist derselbe Anschluss");
        assert!(kommt("X-Forwarded-For: 2001:db8:1::1\r\n").0);
        assert!((0..LEITUNGEN_JE_IP + 5).map(|_| kommt("")).collect::<Vec<_>>().iter().all(|o| o.0), "ohne Angabe keine Grenze");
        offen.pop();
        assert!((0..50).any(|_| { std::thread::sleep(Duration::from_millis(20)); kommt(fremd).0 }), "wer geht, macht Platz");
    }

    #[test]
    fn rahmen_lesen() {
        let gut = [0x82, 0x83, 1, 2, 3, 4, b'a' ^ 1, b'b' ^ 2, b'c' ^ 3];
        assert_eq!(rahmen(&mut &gut[..]).unwrap(), (true, 2, b"abc".to_vec()));
        for schlecht in [&[0x82, 0x03, 1, 2, 3][..], &[0xC2, 0x80, 0, 0, 0, 0], &[0x82, 0xFF, 0, 0, 0, 0, 0, 0, 0, 1], &[0x82, 0xFE, 0xFF, 0xFF, 0, 0, 0, 0], &[0x09, 0x80, 0, 0, 0, 0], &[0x82]] {
            assert!(rahmen(&mut &schlecht[..]).is_err());
        }
    }
}
