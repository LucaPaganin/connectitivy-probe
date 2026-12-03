# Connectivity Probe

App Android per capire quanto fa schifo la connessione lungo un tragitto (tipo in treno) e dove prende di meno.

- sonda HTTP ogni 5 s (`generate_204`, timeout 3 s) sulla rete attiva, più tipo di rete, RSRP e GPS
- schermata live con grafico RTT e tipo di rete
- report a fine sessione: mappa [OpenFreeMap](https://openfreemap.org) con traccia colorata per qualità, punti neri, export CSV
- storico sessioni in SQLite sul telefono

Dettagli e decisioni: [SPEC.md](SPEC.md).

## Installazione

Scarica `connectivity-probe.apk` dalla release [**latest**](../../releases/tag/latest) direttamente dal telefono e installalo (va consentita l'installazione da origini sconosciute). Ogni push su `main` ricompila l'APK.

## Sviluppo

```bash
flutter create --platforms=android --org com.lucapaganin --project-name connectivity_probe .   # solo la prima volta, genera il boilerplate mancante
flutter run
flutter test
```

Struttura:

- `android/app/src/main/kotlin/.../ProbeService.kt` — foreground service che misura e scrive su SQLite
- `android/app/src/main/kotlin/.../MainActivity.kt` — MethodChannel `connectivity_probe/service` (start/stop/status/dbPath)
- `lib/data/models.dart` — modello e analisi (qualità, punti neri, traccia, CSV)
- `lib/ui/` — home/storico, live, report
