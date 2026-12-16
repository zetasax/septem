<p align="center"><img src="docs/banner.png" alt="Septem — the notch app for IB students"></p>

<p align="center">
  <b>Orario, ManageBac, musica e gli appunti della tua scuola, nel notch del Mac.</b><br>
  Leggera, in bianco e nero. Funziona anche sui Mac della scuola, senza password da amministratore.
</p>

<p align="center">
  <a href="#installazione">Installa</a> ·
  <a href="#pacchetti">Pacchetti</a> ·
  <a href="#cosa-fa">Cosa fa</a> ·
  <a href="#aggiornare">Aggiorna</a> ·
  <a href="https://septemib.it">Archivio online</a>
</p>

---

## Installazione

Apri **Terminale** (⌘ Spazio → scrivi "Terminale"), incolla questa riga e premi Invio:

```bash
curl -fsSL https://raw.githubusercontent.com/zetasax/septem/main/install.sh | bash
```

Si apre una finestrella: scegli i **pacchetti** che vuoi (sotto spiega cosa fanno). In circa un minuto Septem si compila, si installa nella **tua** cartella Applicazioni (`~/Applications`) e si apre da solo. Niente password, niente impostazioni di sistema toccate.

> La prima volta macOS potrebbe chiederti di installare gli *strumenti di sviluppo* (servono per compilare): accetta e rilancia la riga. Se la tua scuola li blocca, chiedi all'IT.

**Al primo avvio**, se hai scelto *Studente IB*, l'orario è vuoto e si aprono le Impostazioni:

1. **Materie** → *Aggiungi materia IB* e scegli le tue (colori e icone sono già pronti).
2. **Ore** → controlla gli orari delle ore della tua scuola.
3. **Orario** → metti ogni lezione nella sua casella.
4. *(facoltativo)* **ManageBac** → in ManageBac: Calendario › *Iscriviti* › copia il link e incollalo.

---

## Pacchetti

Septem non è un'app gigante con tutto dentro. C'è un **Core** sempre incluso e poi aggiungi solo i pacchetti che ti servono: il codice degli altri non finisce neanche sul tuo Mac, quindi l'app resta piccola e leggera.

| | Cosa c'è dentro |
|---|---|
| **Core** *(sempre)* | Notch con musica da qualsiasi app (Spotify, Apple Music, YouTube…), statistiche d'ascolto, musica sulla schermata di blocco, batteria, aggiornamenti |
| 🎓 **Studente IB** | Orario e lezioni nel notch, avvisi di inizio lezione, compiti, scadenze di ManageBac, widget sulla scrivania, archivio degli appunti della scuola, Workspaces |
| 💻 **Developer** | Claude nel notch (timer, passaggi, avvisi, zero token), Workspaces, Septem MCP |

Li cambi quando vuoi da **Impostazioni › Pacchetti**: Septem si riscarica con quelli scelti e si riapre da solo. I tuoi dati restano anche se togli un pacchetto: se lo rimetti ritrovi tutto. Agli aggiornamenti la scelta resta com'è.

Vuoi sceglierli dal Terminale senza finestrella? Scrivili prima di `bash`:

```bash
curl -fsSL https://raw.githubusercontent.com/zetasax/septem/main/install.sh | SEPTEM_PACKS="studente developer" bash
```

---

## Cosa fa

### Il notch, vivo · *Core*
Chiuso, mostra il countdown della lezione ai lati della fotocamera. Quando cambia ora ti avvisa da solo. Passaci sopra con il mouse e si apre: lezione in corso, prossime ore, compiti, musica, statistiche.

<p align="center"><img src="docs/notch.png" alt="Il notch chiuso, l'avviso e il notch aperto" width="900"></p>

### ManageBac senza fatica · *Studente IB*
Incolli una volta il link del calendario e summative, formative e scadenze arrivano da sole, ognuna col colore della sua materia. Niente compiti da ricopiare.

### Widget e schermata di blocco
L'orario del giorno e le scadenze vivono sulla scrivania, dietro le finestre. Tocca la ★ per segnare quello che non puoi dimenticare: sulla schermata di blocco la vedi per prima, con le frecce per scorrere le altre.

<p align="center"><img src="docs/widgets.png" alt="Widget orario e scadenze" width="900"></p>
<p align="center"><img src="docs/lock.png" alt="Scadenza e musica sulla schermata di blocco" width="640"></p>

### L'archivio della scuola · *Studente IB*
Gli appunti dei ragazzi più grandi, divisi per **materia**, **classe** (MYP 1 → DP 2) e **raccolte** per argomento. Premi 👍 su quelli utili e salgono in cima. Non trovi qualcosa? Chiedilo nella **bacheca delle richieste**: chi ce l'ha lo carica per te.

Si entra con l'email della scuola e ogni archivio lo vede solo chi studia lì. Funziona anche da Windows o da telefono su **[septemib.it](https://septemib.it)**.

<p align="center"><img src="docs/archive.png" alt="L'archivio degli appunti" width="900"></p>

### Workspaces · *Studente IB e Developer*
Il browser di Septem, pensato per chi studia: **due mondi nella stessa finestra**. Da una parte la scuola (il documento dell'Extended Essay, ManageBac, le fonti della ricerca), dall'altra uno **spazio segreto** tutto tuo, con schede e accessi separati che non si vedono mai dall'altra parte.

- **Ctrl+1** spazio principale, **Ctrl+2** spazio segreto, oppure scorri con **due dita** sulla barra laterale: passi da uno all'altro in un istante
- **Trascina in alto** i siti che usi sempre (o **⌘D**), sotto restano le schede di oggi
- **Cartelle** per materia (⇧⌘N), siti **rinominabili**, "Pulisci" per chiudere le schede del giorno
- Nello spazio segreto il titolo della finestra non rivela niente, e i login restano separati
- Le schede che non usi da un po' si addormentano: la batteria ringrazia

<p align="center"><img src="docs/workspaces.png" alt="Workspaces" width="900"></p>

### Claude nel notch · *Developer*
Se usi l'app **Claude**, il notch capisce **da solo** quando sta lavorando (anche nel cloud, **zero token**: guarda solo l'attività dell'app) e ti avvisa quando ha finito. Per le task che girano sul Mac ti mostra anche a che passaggio sono, la lista dei passaggi, i file toccati e un grafico dell'attività. Quando ha finito o ti aspetta, te lo dice. La scheda compare solo mentre Claude è aperto e funziona da sola, senza installare niente.

*(Facoltativo)* In Impostazioni › Claude puoi collegare il **Septem MCP**: Claude ti mostra anche i passaggi delle task nel cloud e può leggere il tuo orario e le scadenze di ManageBac, aggiungerti un compito o lasciarti un promemoria nel notch.

<p align="center"><img src="docs/claude.png" alt="Claude nel notch" width="900"></p>

### E poi
- **Qualsiasi musica o video**: Spotify, Apple Music, YouTube in Safari o Chrome, podcast… copertina, play/pausa e brano successivo nel notch, nel widget e sulla schermata di blocco
- Statistiche di ascolto (anche per materia: cosa ascolti in Matematica?)
- **Compiti** veloci dal notch, **batteria**, feedback aptico
- **Consuma pochissimo**: niente controlli continui, si sveglia solo quando succede qualcosa

---

## Aggiornare

Dal logo di Septem nella barra in alto → **Aggiorna Septem…** (Septem ti avvisa anche nel notch quando esce una versione nuova). Oppure rilancia la riga dell'installazione.

**I tuoi dati restano sempre**: orario, compiti, statistiche e impostazioni stanno in `~/Library/Application Support/Septem`, non dentro l'app.

## Domande

**È sicura?** Il codice è tutto qui, aperto. Septem non chiede password, non cambia impostazioni di sistema e non installa niente fuori dalla tua cartella utente.

**Windows?** L'app è solo per Mac. L'archivio funziona da qualsiasi browser su [septemib.it](https://septemib.it).

**La mia scuola non c'è nell'archivio.** Apri una [issue](https://github.com/zetasax/septem/issues) con il nome della scuola e il dominio email degli studenti.

**Posso usare il codice per un'app mia?** No: Septem è gratis da usare e il codice è visibile, ma non si può copiare, ripubblicare o vendere. Dettagli nella [licenza](LICENSE).

**Voglio contribuire.** Le pull request sono benvenute. Si compila con `bash build.sh`: serve solo `swiftc`, niente Xcode. Il Core sta in `Sources/`, ogni pacchetto in `Packs/<Nome>/` (compilato con `-D NOME` solo se scelto): `SEPTEM_PACKS="developer" bash build.sh` compila solo Core + Developer.

---

<p align="center">
  <img src="docs/icon.png" width="64" alt=""><br>
  <sub>Fatta da uno studente IB per gli studenti IB. © 2026 Septem: gratis per uso personale, tutti i diritti riservati.<br>Non affiliata all'International Baccalaureate Organization. Le immagini sono illustrazioni dell'interfaccia.</sub>
</p>
