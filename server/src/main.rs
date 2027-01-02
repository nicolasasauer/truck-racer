//! Vermittlungsserver für Holzlaster Rallye.
//!
//! Reicht UDP-Pakete zwischen zwei Spielern eines Raums weiter, ohne sie zu verstehen.
//! Beide verbinden sich von sich aus hierher, deshalb braucht niemand eine Portfreigabe.
//!
//! Steuerpakete sind Text und beginnen mit "HLR1 ":
//!   NEU <version>            -> RAUM <code> <schlüssel>     (Raum anlegen)
//!   FRAGE <code> <version>   -> OFFEN | VOLL | FEHLT | VERSION
//!   GASTGEBER <code> <schl.>    diese Adresse ist der Gastgeber (keine Antwort)
//!   GAST <code>                 diese Adresse ist der Gast (keine Antwort)
//!   WEG                         abmelden: Gast macht Platz, Gastgeber schließt den Raum
//! GASTGEBER, GAST und WEG kommen vom Spiel-Socket selbst, danach wird von dort alles weitergeleitet.
//! Anfragen mit Antwort müssen mindestens so lang sein wie die Antwort, sonst ließe sich der
//! Server als Verstärker für Angriffe mit gefälschtem Absender missbrauchen.
//!
//! Browser dürfen kein UDP. Für sie gibt es dieselben Räume per WebSocket (web.rs), Steuerung als
//! Textnachricht ohne Kopf, Spieldaten binär. Ein App-Gastgeber ist auf beiden Wegen gleichzeitig da.
//!   NEU <version>            -> RAUM <code> <schlüssel>     (Raum anlegen und gleich Gastgeber sein)
//!   GASTGEBER <code> <schl.> -> DA | FEHLT
//!   GAST <code> <version>    -> DA | VOLL | FEHLT | VERSION | WARTE (Gastgeber hat keinen WebSocket)
//!   ENDE                        Gastgeber schließt den Raum
//!   LEBT                        Lebenszeichen, hält Leitung und Raum offen
//! Der Gastgeber erfährt mit GAST und WEG, ob ein WebSocket-Gast da ist. Ist der Gastgeber weg,
//! wird die Leitung des Gasts getrennt. Per UDP antwortet FRAGE <code> <version> WEB mit WEB, wenn
//! der Gastgeber im Browser spielt und der Gast deshalb auch per WebSocket kommen muss.

mod web;

use std::collections::HashMap;
use std::io::Read;
use std::net::{IpAddr, SocketAddr, TcpListener, UdpSocket};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

const KOPF: &str = "HLR1 ";
const ZEICHEN: &[u8; 32] = b"ABCDEFGHJKLMNPQRSTUVWXYZ23456789"; // ohne I, O, 0, 1
const RAEUME_MAX: usize = 500;
const RAEUME_JE_IP: usize = 20;
const FRAGER_MAX: usize = 50_000; // gemerkte Adressen, mit gefälschten Absendern sonst beliebig viele
const PAKET_MAX: usize = 1400;
const PAKETE_JE_SEKUNDE: u32 = 200;
const FRAGEN_JE_MINUTE: u32 = 30; // je IP, bremst auch das Erraten von Codes
const STILL: Duration = Duration::from_secs(60); // so lange überlebt ein Raum ohne Gastgeber
const UNBESTAETIGT: Duration = Duration::from_secs(15); // und so lange einer, den nie ein Gastgeber übernommen hat
const GAST_WEG: Duration = Duration::from_secs(5); // danach darf ein neuer Gast übernehmen

struct Raum {
    von: IpAddr,      // wer ihn angelegt hat, siehe netz()
    bestaetigt: bool, // der Gastgeber kennt den Schlüssel, seine Adresse ist also nicht gefälscht
    schluessel: String,
    version: String, // nur gleiche Netzversionen passen zusammen
    gastgeber: Option<SocketAddr>,
    gast: Option<SocketAddr>,
    gastgeber_da: Instant,
    gast_da: Instant,
    web_gastgeber: Option<u64>, // Nummern der WebSocket-Leitungen
    web_gast: Option<u64>,
}

impl Raum {
    fn voll(&self, jetzt: Instant) -> bool {
        self.web_gast.is_some() || (self.gast.is_some() && jetzt.duration_since(self.gast_da) < GAST_WEG)
    }
}

/// Was an eine WebSocket-Leitung geht
#[derive(Debug, PartialEq)]
pub enum Raus {
    Text(String),
    Daten(Vec<u8>),
    Pong(Vec<u8>),
    Schluss,
}

struct Zaehler {
    seit: Instant,
    n: u32,
}

impl Zaehler {
    /// Zählt mit und sagt, ob noch etwas erlaubt ist.
    fn frei(&mut self, jetzt: Instant, fenster: Duration, max: u32) -> bool {
        if jetzt.duration_since(self.seit) >= fenster {
            *self = Zaehler { seit: jetzt, n: 0 };
        }
        self.n += 1;
        self.n <= max
    }
}

#[derive(Default)]
pub struct Server {
    raeume: HashMap<String, Raum>,
    wo: HashMap<SocketAddr, (String, Zaehler)>,
    fragen: HashMap<IpAddr, Zaehler>,
    web_wo: HashMap<u64, (String, Zaehler)>,
    pub post: Vec<(u64, Raus)>, // wartet auf Zustellung durch web.rs
}

/// Fasst Adressen zusammen, die einem einzelnen Anschluss gehören: Bei IPv6 hat jeder ein ganzes /64.
pub fn netz(ip: IpAddr) -> IpAddr {
    match ip.to_canonical() {
        IpAddr::V6(a) => IpAddr::V6((u128::from(a) >> 64 << 64).into()),
        v4 => v4,
    }
}

/// Zähler für eine Adresse, mit begrenztem Gedächtnis
fn frager(fragen: &mut HashMap<IpAddr, Zaehler>, ip: IpAddr, jetzt: Instant) -> &mut Zaehler {
    let ip = netz(ip);
    if fragen.len() >= FRAGER_MAX && !fragen.contains_key(&ip) {
        // Gefälschte Absender kommen meist nur einmal vor. Zur Not lieber vergessen als niemanden mehr hereinlassen
        fragen.retain(|_, z| z.n > 1);
        if fragen.len() > FRAGER_MAX / 2 {
            fragen.clear();
        }
    }
    fragen.entry(ip).or_insert(Zaehler { seit: jetzt, n: 0 })
}

fn zufall(n: usize) -> String {
    let mut b = vec![0u8; n];
    std::fs::File::open("/dev/urandom").and_then(|mut f| f.read_exact(&mut b)).expect("Zufallsquelle fehlt");
    b.iter().map(|x| ZEICHEN[(x & 31) as usize] as char).collect()
}

impl Server {
    /// Verarbeitet ein Paket und sagt, was wohin geschickt werden soll.
    fn paket(&mut self, von: SocketAddr, daten: &[u8], jetzt: Instant) -> Option<(SocketAddr, Vec<u8>)> {
        if daten.len() > PAKET_MAX {
            return None;
        }
        if let Some(text) = daten.strip_prefix(KOPF.as_bytes()) {
            let antwort = format!("{KOPF}{}", self.steuern(von, std::str::from_utf8(text).ok()?, jetzt)?);
            return (antwort.len() <= daten.len()).then(|| (von, antwort.into_bytes()));
        }
        let (code, z) = self.wo.get_mut(&von)?;
        if !z.frei(jetzt, Duration::from_secs(1), PAKETE_JE_SEKUNDE) {
            return None;
        }
        let r = self.raeume.get_mut(code)?;
        let ziel = if r.gastgeber == Some(von) {
            r.gastgeber_da = jetzt;
            r.gast
        } else if r.gast == Some(von) {
            r.gast_da = jetzt;
            r.gastgeber
        } else {
            None
        };
        Some((ziel?, daten.to_vec()))
    }

    fn steuern(&mut self, von: SocketAddr, text: &str, jetzt: Instant) -> Option<String> {
        let w: Vec<&str> = text.split_whitespace().collect();
        // Der Gastgeber meldet sich regelmäßig, das zählt nicht als Frage
        if let ["GASTGEBER", code, schluessel, ..] = w[..] {
            let r = self.raeume.get_mut(code).filter(|r| r.schluessel == schluessel)?;
            r.gastgeber_da = jetzt;
            r.bestaetigt = true;
            if r.gastgeber != Some(von) {
                if let Some(alt) = r.gastgeber.replace(von) {
                    self.wo.remove(&alt);
                }
                self.wo.insert(von, (code.into(), Zaehler { seit: jetzt, n: 0 }));
            }
            return None;
        }
        if w[..] == ["WEG"] {
            let (code, _) = self.wo.remove(&von)?;
            let r = self.raeume.get_mut(&code)?;
            if r.gastgeber == Some(von) {
                self.schliessen(&code);
            } else if r.gast == Some(von) {
                r.gast = None;
            }
            return None;
        }
        let z = frager(&mut self.fragen, von.ip(), jetzt);
        if !z.frei(jetzt, Duration::from_secs(60), FRAGEN_JE_MINUTE) {
            return None;
        }
        match w[..] {
            ["NEU", ..] => self.anlegen(w.get(1).unwrap_or(&""), von.ip(), jetzt).map(|(c, k)| format!("RAUM {c} {k}")),
            ["FRAGE", code, ..] => Some(match self.raeume.get(code) {
                Some(r) if r.gastgeber.is_none() && r.web_gastgeber.is_none() => "FEHLT".into(),
                Some(r) if w.get(2).unwrap_or(&"") != &r.version => "VERSION".into(),
                Some(r) if r.voll(jetzt) => "VOLL".into(),
                Some(r) if r.gastgeber.is_some() => "OFFEN".into(),
                // Ältere Spiele können keinen WebSocket, für sie ist es die falsche Version
                Some(_) => if w.get(3) == Some(&"WEB") { "WEB" } else { "VERSION" }.into(),
                None => "FEHLT".into(),
            }),
            ["GAST", code, ..] => {
                let r = self.raeume.get_mut(code)?;
                if r.gastgeber.is_none() || r.gastgeber == Some(von) || r.web_gast.is_some() || (r.gast.is_some_and(|g| g != von) && jetzt.duration_since(r.gast_da) < GAST_WEG) {
                    return None;
                }
                r.gast_da = jetzt;
                if let Some(alt) = r.gast.replace(von).filter(|a| *a != von) {
                    self.wo.remove(&alt);
                }
                self.wo.insert(von, (code.into(), Zaehler { seit: jetzt, n: 0 }));
                None
            }
            _ => None,
        }
    }

    /// Schafft Platz für einen neuen Raum. Weichen muss nur, was nie ein Gastgeber übernommen hat:
    /// Wer seinen Absender fälscht, bekommt den Schlüssel nicht und kann so keine Räume blockieren.
    fn platz(&mut self, ip: IpAddr) -> bool {
        let meine = self.raeume.values().filter(|r| r.von == ip).count() >= RAEUME_JE_IP && !ip.is_loopback();
        if !meine && self.raeume.len() < RAEUME_MAX {
            return true;
        }
        let alt = self.raeume.iter().filter(|(_, r)| !r.bestaetigt && (!meine || r.von == ip)).min_by_key(|(_, r)| r.gastgeber_da).map(|(c, _)| c.clone());
        alt.inspect(|c| self.schliessen(c)).is_some()
    }

    fn anlegen(&mut self, version: &str, ip: IpAddr, jetzt: Instant) -> Option<(String, String)> {
        let von = netz(ip);
        if !self.platz(von) {
            return None;
        }
        let code = (0..20).map(|_| zufall(5)).find(|c| !self.raeume.contains_key(c))?;
        let schluessel = zufall(20);
        let version = version.chars().take(12).collect();
        self.raeume.insert(code.clone(), Raum { von, bestaetigt: false, schluessel: schluessel.clone(), version, gastgeber: None, gast: None, gastgeber_da: jetzt, gast_da: jetzt, web_gastgeber: None, web_gast: None });
        Some((code, schluessel))
    }

    fn schliessen(&mut self, code: &str) {
        let Some(r) = self.raeume.remove(code) else { return };
        for a in [r.gastgeber, r.gast].into_iter().flatten() {
            self.wo.remove(&a);
        }
        for id in [r.web_gastgeber, r.web_gast].into_iter().flatten() {
            self.trennen(id);
        }
    }

    fn trennen(&mut self, id: u64) {
        self.web_wo.remove(&id);
        self.post.push((id, Raus::Schluss));
    }

    /// Textnachricht einer WebSocket-Leitung
    pub fn web_text(&mut self, id: u64, ip: IpAddr, text: &str, jetzt: Instant) {
        let w: Vec<&str> = text.split_whitespace().collect();
        if let Some((code, _)) = self.web_wo.get(&id) {
            let code = code.clone();
            if let Some(r) = self.raeume.get_mut(&code).filter(|r| r.web_gastgeber == Some(id)) {
                r.gastgeber_da = jetzt;
                if w[..] == ["ENDE"] {
                    self.schliessen(&code);
                }
            }
            return;
        }
        // Gezählt werden nur neue Räume und falsche Codes: Wer nach einem Abriss wiederkommt, darf oft fragen
        let z = frager(&mut self.fragen, ip, jetzt);
        if z.n >= FRAGEN_JE_MINUTE && jetzt.duration_since(z.seit) < Duration::from_secs(60) {
            return self.trennen(id);
        }
        let (code, antwort) = match w[..] {
            ["NEU", version] => {
                z.frei(jetzt, Duration::from_secs(60), FRAGEN_JE_MINUTE);
                let Some((c, k)) = self.anlegen(version, ip, jetzt) else { return self.trennen(id) };
                let r = self.raeume.get_mut(&c).unwrap();
                r.web_gastgeber = Some(id);
                r.bestaetigt = true;
                (Some(c.clone()), format!("RAUM {c} {k}"))
            }
            ["GASTGEBER", code, schluessel] => match self.raeume.get_mut(code).filter(|r| r.schluessel == schluessel) {
                Some(r) => {
                    r.gastgeber_da = jetzt;
                    r.bestaetigt = true;
                    let alte = [r.web_gastgeber.replace(id), r.web_gast.take()];
                    alte.into_iter().flatten().for_each(|a| self.trennen(a));
                    (Some(code.into()), "DA".into())
                }
                None => {
                    z.frei(jetzt, Duration::from_secs(60), FRAGEN_JE_MINUTE);
                    (None, "FEHLT".into())
                }
            },
            ["GAST", code, version] => match self.raeume.get_mut(code) {
                None => {
                    z.frei(jetzt, Duration::from_secs(60), FRAGEN_JE_MINUTE);
                    (None, "FEHLT".into())
                }
                Some(r) if r.version != version => (None, "VERSION".into()),
                Some(r) if r.voll(jetzt) => (None, "VOLL".into()),
                Some(r) => match r.web_gastgeber {
                    None => (None, "WARTE".into()),
                    Some(g) => {
                        r.web_gast = Some(id);
                        if let Some(alt) = r.gast.take() {
                            self.wo.remove(&alt); // längst verstummt, sonst wäre der Raum voll
                        }
                        self.post.push((g, Raus::Text("GAST".into())));
                        (Some(code.into()), "DA".into())
                    }
                },
            },
            _ => return self.trennen(id),
        };
        if let Some(c) = code {
            self.web_wo.insert(id, (c, Zaehler { seit: jetzt, n: 0 }));
        }
        self.post.push((id, Raus::Text(antwort)));
    }

    /// Spieldaten einer WebSocket-Leitung, gehen unverändert an die andere Seite
    pub fn web_daten(&mut self, id: u64, daten: Vec<u8>, jetzt: Instant) {
        let Some((code, z)) = self.web_wo.get_mut(&id) else { return };
        if !z.frei(jetzt, Duration::from_secs(1), PAKETE_JE_SEKUNDE) {
            return self.trennen_mit_folgen(id); // hier darf nichts still verloren gehen
        }
        let Some(r) = self.raeume.get_mut(code) else { return };
        let ziel = if r.web_gastgeber == Some(id) {
            r.gastgeber_da = jetzt;
            r.web_gast
        } else {
            r.web_gastgeber
        };
        if let Some(ziel) = ziel {
            self.post.push((ziel, Raus::Daten(daten)));
        }
    }

    fn trennen_mit_folgen(&mut self, id: u64) {
        self.web_weg(id);
        self.trennen(id);
    }

    /// Die Leitung ist zu. Der Raum bleibt für das Wiederkommen offen.
    pub fn web_weg(&mut self, id: u64) {
        let Some((code, _)) = self.web_wo.remove(&id) else { return };
        let Some(r) = self.raeume.get_mut(&code) else { return };
        if r.web_gastgeber == Some(id) {
            r.web_gastgeber = None;
            if let Some(g) = r.web_gast.take() {
                self.trennen(g);
            }
        } else if r.web_gast == Some(id) {
            r.web_gast = None;
            if let Some(g) = r.web_gastgeber {
                self.post.push((g, Raus::Text("WEG".into())));
            }
        }
    }

    fn aufraeumen(&mut self, jetzt: Instant) {
        let alt: Vec<String> = self.raeume.iter().filter(|(_, r)| jetzt.duration_since(r.gastgeber_da) >= if r.bestaetigt { STILL } else { UNBESTAETIGT }).map(|(c, _)| c.clone()).collect();
        alt.iter().for_each(|c| self.schliessen(c));
        let raeume = &self.raeume;
        self.wo.retain(|a, (c, _)| raeume.get(c).is_some_and(|r| r.gastgeber == Some(*a) || r.gast == Some(*a)));
        self.fragen.retain(|_, z| jetzt.duration_since(z.seit) < Duration::from_secs(60));
    }
}

fn main() -> std::io::Result<()> {
    let adresse = std::env::args().nth(1).unwrap_or_else(|| "0.0.0.0:47110".into());
    let s = UdpSocket::bind(&adresse)?;
    s.set_read_timeout(Some(Duration::from_secs(5)))?;
    println!("Holzlaster-Server lauscht auf {adresse}");
    let z = Arc::new(Mutex::new(web::Zentrale::default()));
    // Ohne WebSocket geht App gegen App trotzdem
    let web = std::env::args().nth(2).unwrap_or_else(|| "127.0.0.1:47112".into());
    match TcpListener::bind(&web) {
        Ok(l) => {
            println!("WebSocket für Browser auf {web}");
            let z = z.clone();
            std::thread::spawn(move || web::lauschen(l, z));
        }
        Err(e) => eprintln!("Kein WebSocket auf {web}: {e}"),
    }
    let (mut puffer, mut zuletzt) = ([0u8; 2048], Instant::now());
    loop {
        // Fehler einzelner Pakete (Zeitablauf, unerreichbarer Empfänger) dürfen nichts beenden
        if let Ok((n, von)) = s.recv_from(&mut puffer) {
            let raus = {
                let mut z = web::sperren(&z);
                let raus = z.server.paket(von, &puffer[..n], Instant::now());
                z.zustellen();
                raus
            };
            if let Some((ziel, daten)) = raus {
                let _ = s.send_to(&daten, ziel);
            }
        }
        if zuletzt.elapsed() > Duration::from_secs(5) {
            zuletzt = Instant::now();
            let mut z = web::sperren(&z);
            z.server.aufraeumen(zuletzt);
            z.zustellen();
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    fn a(n: u16) -> SocketAddr {
        SocketAddr::from(([10, 0, (n >> 8) as u8, n as u8], 5000))
    }
    fn frage(s: &mut Server, von: SocketAddr, t: &str, z: Instant) -> Option<String> {
        let (an, d) = s.paket(von, format!("{KOPF}{t:<60}").as_bytes(), z)?;
        assert_eq!(an, von);
        Some(String::from_utf8(d).unwrap()[KOPF.len()..].into())
    }
    fn raum(s: &mut Server, z: Instant) -> (String, String) {
        let r = frage(s, a(9), "NEU", z).unwrap();
        let w: Vec<&str> = r.split(' ').collect();
        frage(s, a(1), &format!("GASTGEBER {} {}", w[1], w[2]), z);
        (w[1].into(), w[2].into())
    }

    #[test]
    fn leitet_nur_im_raum_weiter() {
        let (mut s, z) = (Server::default(), Instant::now());
        let (c, _) = raum(&mut s, z);
        assert_eq!(frage(&mut s, a(2), &format!("FRAGE {c}"), z).unwrap(), "OFFEN");
        assert!(s.paket(a(1), b"x", z).is_none());
        frage(&mut s, a(2), &format!("GAST {c}"), z);
        assert_eq!(s.paket(a(1), b"hin", z), Some((a(2), b"hin".to_vec())));
        assert_eq!(s.paket(a(2), b"her", z), Some((a(1), b"her".to_vec())));
        assert!(s.paket(a(3), b"fremd", z).is_none());
        assert_eq!(frage(&mut s, a(3), &format!("FRAGE {c}"), z).unwrap(), "VOLL");
        assert_eq!(frage(&mut s, a(3), &format!("FRAGE {c} 99"), z).unwrap(), "VERSION");
        frage(&mut s, a(3), &format!("GAST {c}"), z);
        assert_eq!(s.paket(a(1), b"hin", z).unwrap().0, a(2), "voller Raum bleibt beim ersten Gast");
    }

    #[test]
    fn wiederkommen_nach_abbruch() {
        let (mut s, z) = (Server::default(), Instant::now());
        let (c, k) = raum(&mut s, z);
        frage(&mut s, a(2), &format!("GAST {c}"), z);
        let spaeter = z + Duration::from_secs(6);
        frage(&mut s, a(4), &format!("GAST {c}"), spaeter);
        assert_eq!(s.paket(a(1), b"x", spaeter).unwrap().0, a(4));
        frage(&mut s, a(5), &format!("GASTGEBER {c} FALSCH"), spaeter);
        assert_eq!(s.paket(a(4), b"x", spaeter).unwrap().0, a(1), "falscher Schlüssel übernimmt nichts");
        frage(&mut s, a(5), &format!("GASTGEBER {c} {k}"), spaeter);
        assert_eq!(s.paket(a(4), b"x", spaeter).unwrap().0, a(5));
        s.aufraeumen(spaeter + STILL);
        assert!(s.raeume.is_empty() && s.wo.is_empty() && s.fragen.is_empty());
    }

    #[test]
    fn abmelden() {
        let (mut s, z) = (Server::default(), Instant::now());
        let (c, _) = raum(&mut s, z);
        frage(&mut s, a(2), &format!("GAST {c}"), z);
        frage(&mut s, a(3), "WEG", z);
        assert_eq!(frage(&mut s, a(3), &format!("FRAGE {c}"), z).unwrap(), "VOLL", "Fremde können niemanden abmelden");
        frage(&mut s, a(2), "WEG", z);
        assert_eq!(frage(&mut s, a(3), &format!("FRAGE {c}"), z).unwrap(), "OFFEN");
        frage(&mut s, a(1), "WEG", z);
        assert_eq!(frage(&mut s, a(3), &format!("FRAGE {c}"), z).unwrap(), "FEHLT");
        assert!(s.wo.is_empty());
    }

    #[test]
    fn begrenzt_missbrauch() {
        let (mut s, z) = (Server::default(), Instant::now());
        assert!(s.paket(a(1), b"HLR1 NEU", z).is_none(), "zu kurze Anfrage bekommt keine längere Antwort");
        let n = (0..100).filter(|_| frage(&mut s, a(7), "FRAGE ABCDE", z).is_some()).count();
        assert_eq!(n as u32, FRAGEN_JE_MINUTE);
        let (c, _) = raum(&mut s, z);
        frage(&mut s, a(2), &format!("GAST {c}"), z);
        let n = (0..999).filter(|_| s.paket(a(2), b"x", z).is_some()).count();
        assert_eq!(n as u32, PAKETE_JE_SEKUNDE);
        assert!(s.paket(a(1), &[0; PAKET_MAX + 1], z).is_none());
        for i in 0..2000 { frage(&mut s, a(i + 300), "NEU", z); }
        assert_eq!(s.raeume.len(), RAEUME_MAX);
        assert!(s.raeume.contains_key(&c), "ein echter Raum weicht nicht");
        assert_ne!(raum(&mut s, z).0, c, "trotz Flut kommt ein neuer dazu");
        s.aufraeumen(z + UNBESTAETIGT);
        assert_eq!(s.raeume.len(), 2, "unbestätigte verschwinden schnell");
        for muell in [&b"HLR1 "[..], b"HLR1 GAST", b"HLR1 \xff\xfe", b""] { s.paket(a(8), muell, z); }
    }

    #[test]
    fn grenzen_je_anschluss() {
        let (mut s, z) = (Server::default(), Instant::now());
        for i in 0..30 { s.web_text(i, "2001:db8::1".parse().unwrap(), "NEU 12", z); }
        assert_eq!(s.raeume.len(), RAEUME_JE_IP);
        assert_eq!(s.post.iter().filter(|p| p.1 == Raus::Schluss).count(), 30 - RAEUME_JE_IP);
        // Dasselbe /64 ist derselbe Anschluss, das nächste nicht
        s.web_text(50, "2001:db8::ffff:1".parse().unwrap(), "NEU 12", z);
        assert_eq!(s.raeume.len(), RAEUME_JE_IP);
        s.web_text(51, "2001:db8:0:1::1".parse().unwrap(), "NEU 12", z);
        assert_eq!(s.raeume.len(), RAEUME_JE_IP + 1);
        assert_eq!(netz("::ffff:1.2.3.4".parse().unwrap()), IpAddr::from([1, 2, 3, 4]));
        // Lauter echte Räume weichen niemandem
        for i in 0..2000u64 { s.web_text(i + 100, [10, 1, (i >> 8) as u8, i as u8].into(), "NEU 12", z); }
        assert_eq!(s.raeume.len(), RAEUME_MAX);
        assert!(frage(&mut s, a(1), "NEU 12", z).is_none());
    }

    #[test]
    fn merkt_sich_nicht_beliebig_viele() {
        let (mut s, z) = (Server::default(), Instant::now());
        for _ in 0..FRAGEN_JE_MINUTE { frage(&mut s, a(7), "FRAGE ABCDE", z); }
        for i in 0..FRAGER_MAX as u32 * 2 {
            frager(&mut s.fragen, IpAddr::V4((0x0B00_0000 + i).into()), z).frei(z, STILL, 9);
            assert!(s.fragen.len() <= FRAGER_MAX);
        }
        assert!(frage(&mut s, a(7), "FRAGE ABCDE", z).is_none(), "wer oft fragt, bleibt gebremst");
        for i in 0..FRAGER_MAX as u32 * 2 {
            frager(&mut s.fragen, IpAddr::V4((0x0C00_0000 + i).into()), z).n = 5;
            assert!(s.fragen.len() <= FRAGER_MAX);
        }
    }

    fn web(s: &mut Server, id: u64, t: &str, z: Instant) -> String {
        s.web_text(id, [10, 9, 0, id as u8].into(), t, z);
        match s.post.pop() {
            Some((an, Raus::Text(t))) if an == id => t,
            x => format!("{x:?}"),
        }
    }
    fn post(s: &mut Server) -> Vec<(u64, Raus)> {
        std::mem::take(&mut s.post)
    }
    fn t(s: &str) -> Raus {
        Raus::Text(s.into())
    }

    #[test]
    fn web_gast_bei_app_gastgeber() {
        let (mut s, z) = (Server::default(), Instant::now());
        let (c, k) = raum(&mut s, z);
        let gast = format!("GAST {c} ");
        s.raeume.get_mut(&c).unwrap().version = "12".into();
        let gast = gast + "12";
        assert_eq!(web(&mut s, 2, &format!("GAST {c} 11"), z), "VERSION");
        assert_eq!(web(&mut s, 2, &gast, z), "WARTE", "App ohne WebSocket");
        assert_eq!(web(&mut s, 1, &format!("GASTGEBER {c} FALSCH"), z), "FEHLT");
        assert_eq!(web(&mut s, 1, &format!("GASTGEBER {c} {k}"), z), "DA");
        assert_eq!(web(&mut s, 2, &gast, z), "DA");
        assert_eq!(post(&mut s), [(1, t("GAST"))]);
        s.web_daten(2, b"her".to_vec(), z);
        s.web_daten(1, b"hin".to_vec(), z);
        assert_eq!(post(&mut s), [(1, Raus::Daten(b"her".to_vec())), (2, Raus::Daten(b"hin".to_vec()))]);
        // Der Platz ist für alle belegt, auch für Apps
        assert_eq!(web(&mut s, 3, &gast, z), "VOLL");
        assert_eq!(frage(&mut s, a(3), &format!("FRAGE {c} 12 WEB"), z).unwrap(), "VOLL");
        frage(&mut s, a(3), &format!("GAST {c}"), z);
        assert!(s.paket(a(3), b"x", z).is_none());
        s.web_weg(2);
        assert_eq!(post(&mut s), [(1, t("WEG"))]);
        assert_eq!(frage(&mut s, a(3), &format!("FRAGE {c} 12"), z).unwrap(), "OFFEN");
        // Umgekehrt hält eine App den Browser draußen, bis sie verstummt
        frage(&mut s, a(3), &format!("GAST {c}"), z);
        assert_eq!(web(&mut s, 2, &gast, z), "VOLL");
        let spaeter = z + Duration::from_secs(6);
        assert_eq!(web(&mut s, 2, &gast, spaeter), "DA");
        assert!(s.paket(a(3), b"x", spaeter).is_none());
        post(&mut s);
        frage(&mut s, a(1), "WEG", spaeter);
        assert_eq!(post(&mut s), [(1, Raus::Schluss), (2, Raus::Schluss)]);
        assert!(s.raeume.is_empty() && s.wo.is_empty() && s.web_wo.is_empty());
    }

    #[test]
    fn web_gastgeber_kommt_wieder() {
        let (mut s, z) = (Server::default(), Instant::now());
        let r = web(&mut s, 1, "NEU 12", z);
        let w: Vec<&str> = r.split(' ').collect();
        let (c, k) = (w[1], w[2]);
        assert_eq!(frage(&mut s, a(3), &format!("FRAGE {c} 12 WEB"), z).unwrap(), "WEB");
        assert_eq!(frage(&mut s, a(3), &format!("FRAGE {c} 12"), z).unwrap(), "VERSION", "alte App");
        assert_eq!(web(&mut s, 2, &format!("GAST {c} 12"), z), "DA");
        post(&mut s);
        s.web_weg(1);
        assert_eq!(post(&mut s), [(2, Raus::Schluss)]);
        assert_eq!(web(&mut s, 3, &format!("GAST {c} 12"), z), "WARTE");
        assert_eq!(web(&mut s, 4, &format!("GASTGEBER {c} {k}"), z), "DA");
        assert_eq!(web(&mut s, 3, &format!("GAST {c} 12"), z), "DA");
        post(&mut s);
        // Neue Leitung, bevor die alte als tot auffällt
        s.web_text(5, [10, 9, 0, 5].into(), &format!("GASTGEBER {c} {k}"), z);
        assert_eq!(post(&mut s), [(4, Raus::Schluss), (3, Raus::Schluss), (5, t("DA"))]);
        s.web_weg(4);
        assert!(post(&mut s).is_empty(), "die alte Leitung nimmt nichts mehr mit");
        // Lebenszeichen halten den Raum offen, danach verschwindet alles
        let spaeter = z + Duration::from_secs(50);
        s.web_text(5, [10, 9, 0, 5].into(), "LEBT", spaeter);
        s.aufraeumen(z + STILL);
        assert_eq!(s.raeume.len(), 1);
        s.web_text(5, [10, 9, 0, 5].into(), "ENDE", spaeter);
        assert_eq!(post(&mut s), [(5, Raus::Schluss)]);
        assert!(s.raeume.is_empty() && s.web_wo.is_empty());
    }

    #[test]
    fn web_begrenzt_missbrauch() {
        let (mut s, z) = (Server::default(), Instant::now());
        let n = (0..100).filter(|_| web(&mut s, 7, "GAST ABCDE 12", z) == "FEHLT").count();
        assert_eq!(n as u32, FRAGEN_JE_MINUTE);
        let r = web(&mut s, 1, "NEU 12", z);
        let c = r.split(' ').nth(1).unwrap().to_string();
        assert_eq!(web(&mut s, 2, &format!("GAST {c} 12"), z), "DA");
        post(&mut s);
        for _ in 0..=PAKETE_JE_SEKUNDE { s.web_daten(2, vec![1], z); }
        let p = post(&mut s);
        assert_eq!(p[p.len() - 2..], [(1, t("WEG")), (2, Raus::Schluss)], "zu viel trennt sauber");
        for muell in ["", "HALLO", "GAST", "GAST A B C D", "NEU"] { assert_eq!(web(&mut s, 9, muell, z), "Some((9, Schluss))"); }
    }
}
