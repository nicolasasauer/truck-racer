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

use std::collections::HashMap;
use std::io::Read;
use std::net::{IpAddr, SocketAddr, UdpSocket};
use std::time::{Duration, Instant};

const KOPF: &str = "HLR1 ";
const ZEICHEN: &[u8; 32] = b"ABCDEFGHJKLMNPQRSTUVWXYZ23456789"; // ohne I, O, 0, 1
const RAEUME_MAX: usize = 500;
const PAKET_MAX: usize = 1400;
const PAKETE_JE_SEKUNDE: u32 = 200;
const FRAGEN_JE_MINUTE: u32 = 30; // je IP, bremst auch das Erraten von Codes
const STILL: Duration = Duration::from_secs(60); // so lange überlebt ein Raum ohne Gastgeber
const GAST_WEG: Duration = Duration::from_secs(5); // danach darf ein neuer Gast übernehmen

struct Raum {
    schluessel: String,
    version: String, // nur gleiche Netzversionen passen zusammen
    gastgeber: Option<SocketAddr>,
    gast: Option<SocketAddr>,
    gastgeber_da: Instant,
    gast_da: Instant,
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
struct Server {
    raeume: HashMap<String, Raum>,
    wo: HashMap<SocketAddr, (String, Zaehler)>,
    fragen: HashMap<IpAddr, Zaehler>,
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
                if let Some(g) = r.gast {
                    self.wo.remove(&g);
                }
                self.raeume.remove(&code);
            } else if r.gast == Some(von) {
                r.gast = None;
            }
            return None;
        }
        let z = self.fragen.entry(von.ip()).or_insert(Zaehler { seit: jetzt, n: 0 });
        if !z.frei(jetzt, Duration::from_secs(60), FRAGEN_JE_MINUTE) {
            return None;
        }
        match w[..] {
            ["NEU", ..] if self.raeume.len() < RAEUME_MAX => {
                let code = (0..20).map(|_| zufall(5)).find(|c| !self.raeume.contains_key(c))?;
                let schluessel = zufall(20);
                let antwort = format!("RAUM {code} {schluessel}");
                self.raeume.insert(code, Raum { schluessel, version: w.get(1).unwrap_or(&"").chars().take(12).collect(), gastgeber: None, gast: None, gastgeber_da: jetzt, gast_da: jetzt });
                Some(antwort)
            }
            ["FRAGE", code, ..] => Some(match self.raeume.get(code) {
                Some(r) if r.gastgeber.is_none() => "FEHLT".into(),
                Some(r) if w.get(2).unwrap_or(&"") != &r.version => "VERSION".into(),
                Some(r) if r.gast.is_some() && jetzt.duration_since(r.gast_da) < GAST_WEG => "VOLL".into(),
                Some(_) => "OFFEN".into(),
                None => "FEHLT".into(),
            }),
            ["GAST", code, ..] => {
                let r = self.raeume.get_mut(code)?;
                if r.gastgeber == Some(von) || (r.gast.is_some_and(|g| g != von) && jetzt.duration_since(r.gast_da) < GAST_WEG) {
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

    fn aufraeumen(&mut self, jetzt: Instant) {
        self.raeume.retain(|_, r| jetzt.duration_since(r.gastgeber_da) < STILL);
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
    let (mut server, mut puffer, mut zuletzt) = (Server::default(), [0u8; 2048], Instant::now());
    loop {
        // Fehler einzelner Pakete (Zeitablauf, unerreichbarer Empfänger) dürfen nichts beenden
        if let Ok((n, von)) = s.recv_from(&mut puffer) {
            if let Some((ziel, daten)) = server.paket(von, &puffer[..n], Instant::now()) {
                let _ = s.send_to(&daten, ziel);
            }
        }
        if zuletzt.elapsed() > Duration::from_secs(5) {
            zuletzt = Instant::now();
            server.aufraeumen(zuletzt);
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
        for muell in [&b"HLR1 "[..], b"HLR1 GAST", b"HLR1 \xff\xfe", b""] { s.paket(a(8), muell, z); }
    }
}
