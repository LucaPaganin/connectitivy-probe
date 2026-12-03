# Connectivity Probe — Spec

App Android semplice per misurare la qualità della connessione internet durante un tragitto (es. treno) e capire dove prende male.

## Obiettivo

Registrare una sessione di misura (start/stop manuale), mostrare l'andamento live, e a fine sessione un report con mappa della traccia colorata per qualità ed elenco dei "punti neri".

Niente fronzoli: niente account, niente cloud, niente speed test.

## Misura

- **Sonda attiva** ogni **5 s**: `GET https://connectivitycheck.gstatic.com/generate_204`, timeout **3 s**, cache disabilitata. Successo = HTTP 204.
- La sonda usa la **rete attiva** in quel momento (WiFi incluso): si vuole misurare "internet", non solo il cellulare.
- Ogni campione salva:

| campo | tipo | note |
|---|---|---|
| `ts` | int (ms epoch) | |
| `ok` | 0/1 | |
| `rtt_ms` | int? | null se fallita |
| `net_type` | text | `WIFI`, `5G`, `4G`, `3G`, `2G`, `CELL`, `NONE`, `OTHER` |
| `rsrp` | int? (dBm) | solo su rete cellulare (LTE/NR) |
| `lat`, `lon`, `acc` | real? | ultimo fix GPS disponibile |

- Niente test di banda (consumano dati e in treno non vanno a regime).

## Architettura

- **Flutter**, solo Android (minSdk 24).
- **Motore di misura in Kotlin nativo**: foreground service (`foregroundServiceType=location`) con notifica fissa e pulsante "Stop". Fa sonde, legge tipo rete / RSRP (`TelephonyManager`), posizione (`LocationManager`, GPS + network), scrive su SQLite. Gira a schermo spento.
- **UI in Flutter**: legge lo stesso DB SQLite (`probe.db`, WAL) con `sqflite`; comanda start/stop via `MethodChannel`.
- Stop automatico dopo **3 h**.
- Permessi: posizione "mentre usi l'app" (basta perché il service parte in foreground), notifiche, stato telefono (per tipo rete). Niente background location.

### Schema DB

```sql
CREATE TABLE sessions(id INTEGER PRIMARY KEY AUTOINCREMENT, started_at INTEGER NOT NULL, ended_at INTEGER);
CREATE TABLE samples(id INTEGER PRIMARY KEY AUTOINCREMENT, session_id INTEGER NOT NULL, ts INTEGER NOT NULL,
  ok INTEGER NOT NULL, rtt_ms INTEGER, net_type TEXT, rsrp INTEGER, lat REAL, lon REAL, acc REAL);
CREATE INDEX idx_samples_session ON samples(session_id, ts);
```

## Schermate

1. **Home / Storico** — pulsante Start/Stop, lista sessioni (data, durata, RTT mediano, % fallimenti, n° punti neri). Swipe per cancellare. Tap → report (o live se in corso).
2. **Live** (sessione in corso) — grafico RTT nel tempo, fallimenti in rosso, banda colorata col tipo di rete; valori correnti (RTT, rete, RSRP, GPS); contatore fallimenti. **Niente mappa** (i tile non caricherebbero proprio dove manca rete).
3. **Report** (sessione chiusa) — mappa **OpenFreeMap** (stile scuro `fiord`, via `maplibre_gl` perché OpenFreeMap serve solo tile vettoriali) con traccia colorata per qualità; grafico; statistiche; elenco punti neri (tap → centra la mappa); **Esporta CSV** via share sheet.

### Classificazione qualità (colori)

| classe | condizione | colore |
|---|---|---|
| buona | ok, RTT < 150 ms | verde |
| media | ok, 150–500 ms | giallo |
| scarsa | ok, > 500 ms | rosso |
| assente | fallita | nero |

### Punto nero

Sequenza di **≥ 3 sonde fallite consecutive** (≈ 15 s). Mostrato con ora inizio, durata, posizione del primo campione.

## UI

- Tema scuro unico, palette "linea costiera di notte": sfondo `#0F1A2B`, qualità buona/lenta/pessima = mare `#34D1B6` / ginestra `#F5C04A` / corallo `#FF6F5E`, assenza di rete = tunnel `#5A6B86`.
- Font inclusi nell'APK (niente rete richiesta): Barlow Condensed per numeri e titoli, Barlow per il testo.
- Grafico: curva monotona (Fritsch–Carlson) con gradiente verticale a stop netti sulle soglie (il colore *è* la qualità), scala √ fino a 1500 ms, sonde fallite come bande tratteggiate ("gallerie"), banda tipo-rete sotto. In live scorre in continuo (ticker a 60 fps) sugli ultimi 10 minuti.
- Storico: ogni viaggio ha una striscia di qualità lungo tutta la durata.

## Build & distribuzione

- GitHub Actions compila l'APK release (firmato con chiave debug) a ogni push su `main` e lo pubblica nella release `latest`.

## Fuori scope (v2)

- Heatmap dei punti neri ricorrenti tra più viaggi (i dati storici restano in SQLite, quindi è fattibile dopo).
- Soglie configurabili.
- Distinzione 5G NSA vs LTE (oggi un 5G NSA può risultare `4G`).
