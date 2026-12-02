# Backend sulla VM Oracle Cloud (Always Free)

La parte statica del progetto è su **GitHub Pages**; il server gira su una VM Oracle Cloud
*Always Free*, condivisa con gli altri progetti (BoatRadar, DressIt, QuantTradingSystem). Costo: **0 €/mese** entro i limiti Always Free (Ampere A1: 2 OCPU e
12 GB di RAM in totale, 200 GB di disco, 10 TB/mese di traffico in uscita).

## Una volta sola: crea la VM

1. Registrati su <https://www.oracle.com/cloud/free/> (serve una carta per la verifica;
   finché resti nei limiti Always Free non viene addebitato nulla). Scegli una *home region*
   vicina, per esempio Frankfurt o Milan: non si può cambiare dopo.
2. **Compute → Instances → Create instance**
   - Image: **Ubuntu 24.04** · Shape: **VM.Standard.A1.Flex**, 2 OCPU e 12 GB.
   - Rete: lascia la VCN proposta con IP pubblico.
   - SSH keys: *Generate a key pair* e scarica la **chiave privata**.
   Se compare *Out of capacity*, riprova più tardi o scegli un altro *availability domain*.
3. **Networking → Virtual cloud networks → (la tua VCN) → Security → Security List di default →
   Add Ingress Rules**: sorgente `0.0.0.0/0`, TCP, porte di destinazione `80,443`.
   (Il firewall interno della VM lo apre da solo `bootstrap.sh` del cancello, repo GateVM.)
4. Annota l'**IP pubblico** della VM.

Docker, firewall e Caddy (HTTPS automatico con Let's Encrypt) li installa il primo deploy.

## Per ogni repository

In **Settings → Secrets and variables → Actions**:

| Tipo | Nome | Valore |
|---|---|---|
| Secret | `VM_HOST` | IP pubblico della VM, es. `130.61.10.20` (secret e non variabile: GitHub lo nasconde nei log) |
| Variable | `VM_USER` | facoltativa, di base `ubuntu` |
| Secret | `VM_SSH_KEY` | chiave privata di deploy **solo di questo progetto**. Dal PC: `ssh-keygen -t ed25519 -f "$HOME\.ssh\dressit_deploy" -C dressit_deploy`, poi `Get-Content "$HOME\.ssh\dressit_deploy.pub" \| ssh -i "$HOME\.ssh\oracle-vm.key" ubuntu@<IP della VM> "sudo deploy-gate-add-key dressit"` (la chiave può solo pubblicare dressit: cancello delle chiavi, repo GateVM) e la chiave privata nel secret |
| Variable | `API_HOST` | facoltativa: tuo dominio per il server, es. `api.miosito.it` |

Gli altri secret dipendono dal progetto (vedi il README principale).

Poi in **Settings → Pages → Build and deployment → Source** scegli **GitHub Actions**
(se il progetto ha una parte su Pages) e lancia una volta da **Actions** i workflow
*Deploy backend* e *GitHub Pages* (*Run workflow*). Il primissimo deploy installa Docker sulla VM:
fallo per un progetto alla volta, poi gli altri. Dai push successivi su `main` si
aggiornano da soli.

## Chiavi su Render (server di riserva)

Le chiavi del server si scrivono solo nei secret di GitHub: la VM le riceve da **Deploy backend**, Render dal workflow
**Chiavi su Render** (`.github/workflows/chiavi-render.yml`), che le copia nell'Environment del servizio di riserva e,
solo se qualcosa è cambiato, avvia un deploy. Render prende il codice da GitHub senza passare dalle Actions e i secret
non li vede: per questo serve il workflow. Una volta sola: secret `RENDER_API_KEY` (Render → Account Settings → API
Keys). Chiavi copiate: `JWT_SECRET` (obbligatoria, la stessa della VM), `BACKUP_FERNET_KEY` e `RCLONE_DRIVE_TOKEN` (gli
stessi del backup) e `CLOUDINARY_URL`. `GEMINI_API_KEY` no: la riserva è in sola lettura. `POSTGRES_PASSWORD` resta solo
sulla VM.

## Riserva su Render in sola lettura

Se la VM non risponde, la riserva su Render (`render.yaml`, piano Free) mostra i dati dell'**ultimo backup** in sola
lettura (scelta del 02/12/2026). Un solo container (`deploy/render/Dockerfile`): PostgreSQL 16 interno, raggiungibile solo
da `127.0.0.1`, più l'API. A ogni avvio e a ogni risveglio `deploy/render/avvio.sh`:

1. crea il database interno (il disco di Render non resta: si riparte sempre da capo);
2. ripristina da Drive l'ultimo backup del database e, se le foto sono sul disco della VM, l'ultimo backup delle foto
   (`backup.sh restore-db latest` e `restore-uploads latest`);
3. applica le migrazioni e riscrive gli indirizzi delle foto della VM con quello della riserva (`RENDER_EXTERNAL_URL`);
4. rende il ruolo del database di sola lettura e avvia l'API con `READ_ONLY=1` (`apps/api/src/readOnly.ts`): letture e
   accesso funzionano, ogni modifica risponde 503 con «Server di riserva in sola lettura…», nessun lavoro in background;
   `/health` risponde `{"status":"ok","readOnly":true}`.

Senza `BACKUP_FERNET_KEY` e `RCLONE_DRIVE_TOKEN`, o se il ripristino non riesce, l'API parte con il database vuoto e lo
scrive nel log. I dati sono quelli dell'ultimo backup (uno al giorno, foto una volta a settimana). Niente Render Postgres:
quello gratuito scade dopo 30 giorni. Sul piano Free il servizio si addormenta dopo 15 minuti senza richieste e il
risveglio dura di più per il ripristino.

Creazione (una volta sola): Render → New → Blueprint → `lorenzomp7/DressIt`, branch `main`; poi id e nome del servizio
vanno in `chiavi-render.yml`. Prova locale dello script: `deploy/render/avvio.sh` con un Postgres 16 e un backup fatto da
`backup.sh once` (vedi `apps/api/test/render.test.ts` per cosa controlla la CI).

## Indirizzi

Senza un dominio, ogni server riceve un nome gratuito di [sslip.io](https://sslip.io) che punta
all'IP della VM, con certificato HTTPS valido: `<app>.<IP con i trattini>.sslip.io`,
per esempio `boatradar.130-61-10-20.sslip.io`. Con un dominio tuo crea un record DNS `A`
verso l'IP e mettilo in `API_HOST`.

## Comandi utili sulla VM

```bash
ssh -i chiave.key ubuntu@IP
sudo docker ps                                  # container attivi
sudo docker logs -f <app>                       # log di un'app
sudo docker compose -p <app> -f /opt/apps/<app>/deploy/compose.yml restart
```

## Backup su Google Drive (DressIt)

Il servizio `backup` di `deploy/compose.yml` (cartella `deploy/backup`) salva ogni notte il database
e ogni domenica le foto del volume `uploads` nella cartella **DressIt-backup** del tuo Google Drive.
Ogni file è compresso e cifrato (Fernet) prima di lasciare la VM, e i file più vecchi di 30 giorni
vengono cancellati, ma solo dopo un backup riuscito. Costo: **0 €**, perché usa i 15 GB gratuiti del
tuo Drive. Un backup del database pesa pochi kB o MB; le foto pesano quanto il volume `uploads`.
Se usi Cloudinary il volume è vuoto e le foto restano lì.

La logica (dump → gzip → Fernet → Drive → conservazione) è quella di
[TheManchineel/mariadb-drive-dump](https://github.com/TheManchineel/mariadb-drive-dump), riscritta
perché quella repo non ha licenza ed è archiviata. Un'altra differenza: carica con **rclone e il
tuo account Google**, non con un service account. I service account creati dopo il 15 aprile 2025
non hanno spazio su un Drive personale e possono scrivere solo nei Drive condivisi di Workspace.

### Attivazione (una volta sola, dal tuo PC)

1. **Chiave di cifratura.** Generala e salvala anche in un password manager: senza questa chiave
   i backup non si possono leggere.
   ```bash
   python3 -c "from cryptography.fernet import Fernet; print(Fernet.generate_key().decode())"
   ```
2. **Token di Google Drive.** Installa rclone (<https://rclone.org/downloads/>) e lancia:
   ```bash
   rclone config create gdrive drive scope=drive.file
   rclone config show gdrive
   ```
   Il primo comando apre il browser: entra con il tuo account Google e consenti l'accesso.
   Con lo scope `drive.file` rclone vede solo i file che crea lui, non il resto del tuo Drive.
   Il secondo comando mostra una riga `token = {"access_token": …, "refresh_token": …}`:
   copia tutto il JSON dopo `token = `.
   Se il browser non si apre, usa `rclone config` interattivo: `n`, nome `gdrive`, storage `drive`,
   scope `drive.file`, poi *Use auto config? → y*.
3. In **Settings → Secrets and variables → Actions** aggiungi:

   | Tipo | Nome | Valore |
   |---|---|---|
   | Secret | `BACKUP_FERNET_KEY` | la chiave del punto 1 |
   | Secret | `RCLONE_DRIVE_TOKEN` | il JSON del punto 2 |
   | Variable | `BACKUP_HOUR` | facoltativa, ora del backup (ora italiana), di base `3` |
   | Variable | `BACKUP_RETENTION_DAYS` | facoltativa, giorni di conservazione, di base `30` |

4. Rilancia **Actions → Deploy backend → Run workflow**. Il log del deploy scrive
   *Backup su Google Drive: attivo*. Il primo backup, foto comprese, parte subito; poi ce n'è
   uno al giorno. Senza i due secret il deploy funziona come prima e mostra un avviso.

### Controllare

```bash
sudo docker logs dressit-backup                     # cosa ha fatto e quando farà il prossimo
sudo docker ps --filter name=dressit-backup          # "healthy" = ultimo backup riuscito da meno di 26 ore
cd /opt/apps/dressit
B="sudo docker compose -p dressit -f deploy/compose.yml --env-file deploy/.env --profile backup"
$B exec backup /opt/backup/backup.sh list            # elenco dei file su Drive
$B exec backup /opt/backup/backup.sh once --uploads  # backup immediato, foto comprese
```

### Ripristino

Il ripristino del database avviene in una sola transazione: se qualcosa va storto, il database resta
com'era. Senza `RESTORE_CONFIRM=yes` non parte. Al posto di `latest` puoi indicare un file preciso
preso da `list`, per esempio `db/dressit_db_2026-11-24_030000.sql.gz.fernet`.

```bash
cd /opt/apps/dressit
B="sudo docker compose -p dressit -f deploy/compose.yml --env-file deploy/.env --profile backup"
$B stop api                                                     # nessuna scrittura durante il ripristino
$B run --rm -e RESTORE_CONFIRM=yes backup restore-db latest     # database
$B run --rm -e RESTORE_CONFIRM=yes -e BACKUP_UPLOADS_DIR=/restore \
  -v dressit_uploads:/restore backup restore-uploads latest     # foto (solo senza Cloudinary)
$B start api
```

**Su una VM nuova:** crea la VM, rimetti `VM_HOST` e `VM_SSH_KEY` se sono cambiati e lancia
*Deploy backend* (con gli stessi secret, chiave Fernet compresa). Poi esegui i comandi qui sopra.

**Senza VM, dal PC:** scarica il file da Drive e decifralo con lo stesso script:
```bash
BACKUP_FERNET_KEY='la-tua-chiave' python3 deploy/backup/fernet_stream.py decrypt \
  < dressit_db_….sql.gz.fernet | gunzip > dressit.sql      # poi: psql <database> < dressit.sql
```

### Prova in locale

`bash deploy/backup/test.sh` costruisce l'immagine e prova backup, cifratura, conservazione e
ripristino con due Postgres usa e getta e dati finti. Lo stesso test gira nella CI (job *backup*).
Senza Docker: `bash deploy/backup/test.sh --local`, che usa Postgres 16, rclone e Python della macchina.
