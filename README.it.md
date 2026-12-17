<p align="center"><a href="README.md">English</a> · <b>Italiano</b></p>

<p align="center"><img src="docs/banner.png" alt="Septem — the notch app for IB students"></p>

<p align="center">
  <b>Orario, ManageBac, musica e gli appunti della tua scuola, nel notch del Mac.</b><br>
  Leggera, in bianco e nero. Funziona anche sui Mac della scuola, senza password da amministratore.
</p>

<p align="center">
  <a href="#installazione">Installa</a> ·
  <a href="#moduli-e-colori">Moduli</a> ·
  <a href="#cosa-fa">Cosa fa</a> ·
  <a href="#aggiornare">Aggiorna</a> ·
  <a href="https://septemib.it">Archivio online</a>
</p>

<p align="center"><img src="docs/demo.gif" alt="Il notch di Septem: musica, orario, compiti e i tuoi colori" width="720"></p>

<p align="center">Ti piace Septem? <b>Lascia una ⭐ alla repo</b>: aiuta altri studenti a trovarla.</p>

---

## Installazione

Apri **Terminale** (⌘ Spazio → scrivi "Terminale"), incolla questa riga e premi Invio:

```bash
curl -fsSL https://raw.githubusercontent.com/zetasax/septem/main/install.sh | bash
```

Si apre l'installer di Septem: scegli cosa vuoi e i tuoi colori (sotto spiega tutto). In circa un minuto Septem si compila, si installa nella **tua** cartella Applicazioni (`~/Applications`) e si apre da solo. Niente password, niente impostazioni di sistema toccate.

> La prima volta macOS potrebbe chiederti di installare gli *strumenti di sviluppo* (servono per compilare): accetta e rilancia la riga. Se la tua scuola li blocca, chiedi all'IT.

**Al primo avvio**, se hai scelto *Studente IB*, l'orario è vuoto e si aprono le Impostazioni:

1. **Materie** → *Aggiungi materia IB* e scegli le tue (colori e icone sono già pronti).
2. **Ore** → controlla gli orari delle ore della tua scuola.
3. **Orario** → metti ogni lezione nella sua casella.
4. *(facoltativo)* **ManageBac** → in ManageBac: Calendario › *Iscriviti* › copia il link e incollalo.

---

## Moduli e colori

Septem non è un'app gigante con tutto dentro. C'è un **Core** sempre incluso e poi aggiungi solo le funzioni che ti servono: il codice delle altre non finisce neanche sul tuo Mac, quindi l'app resta piccola e leggera.

La prima volta si apre l'**installer di Septem**: scegli **Studente IB**, **Developer** oppure **Personalizza** (accendi le funzioni una per una). Mentre scegli ti dice quanto peserà l'app e quanta batteria userà. Poi scegli i tuoi **due colori**: valgono per finestre, pulsanti e widget (il notch resta sempre nero, così sembra parte della fotocamera).

Septem parla **italiano e inglese**: scegli la lingua nell'installer, o dopo in Septem › Impostazioni › Lingua.

| Modulo | Cosa fa | Studente IB | Developer |
|---|---|:-:|:-:|
| **Core** | Notch con musica da qualsiasi app, statistiche, musica sul blocco schermo, batteria, aggiornamenti | ✓ | ✓ |
| Orario e lezioni | Lezione in corso e countdown nel notch, avvisi, widget orario | ✓ | |
| Compiti | Lista dei compiti nel notch | ✓ | |
| Focus | Timer di studio nel notch: concentrazione, pause e minuti studiati oggi | ✓ | |
| ManageBac | Scadenze automatiche, widget scadenze, prossima scadenza sul blocco | ✓ | |
| Archivio | Appunti e foto della tua scuola su septemib.it | ✓ | |
| Workspaces | Browser leggero con due pagine: Normale e Privata | ✓ | ✓ |
| Workspaces Pro | Spazi, preferiti, barra comandi, schermo diviso, anteprime, ritocchi, finestrina | | ✓ |
| Claude nel notch | Timer, passaggi e avvisi quando Claude lavora (zero token) | | ✓ |
| Septem MCP | Claude aggiorna il notch anche quando lavora nel cloud | | ✓ |
| GitHub nel notch | Repository recenti, build delle Actions e notifiche, avviso quando una build finisce | | ✓ |

Cambi moduli e colori quando vuoi da **Impostazioni › Personalizza** (o riapri l'installer da lì). I tuoi dati restano anche se togli un modulo: se lo rimetti ritrovi tutto. Agli aggiornamenti la scelta resta com'è.

Dal Terminale, senza finestra (preset o moduli singoli):

```bash
curl -fsSL https://raw.githubusercontent.com/zetasax/septem/main/install.sh | SEPTEM_PACKS="orario compiti claude" bash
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
Il browser di Septem: **due pagine nella stessa finestra**. Da una parte la scuola (il documento dell'Extended Essay, ManageBac, le fonti della ricerca), dall'altra una pagina **Privata** tutta tua, con schede e accessi separati che non si vedono mai dall'altra parte.

- **Ctrl+1** Normale, **Ctrl+2** Privata, oppure scorri con **due dita** sulla barra laterale
- **Trascina in alto** i siti che usi sempre (o **⌘D**), sotto restano le schede di oggi; **cartelle** per materia (⇧⌘N), siti **rinominabili**
- Le icone vere dei siti, anche nelle schede addormentate
- Nella pagina Privata il titolo della finestra non rivela niente
- Le schede che non usi da un po' si addormentano: la batteria ringrazia

**Workspaces Pro** *(Developer)* lo trasforma in un browser completo, con la barra laterale al posto delle schede:

- **Spazi illimitati**, ognuno con icona, **tema a gradiente** (fino a 3 colori, intensità, grana, chiaro/scuro) e accessi separati se vuoi · Ctrl+1…9, ⌘⌥←/→ o due dita sulla barra
- **Preferiti** in alto (fino a 12, con i badge dei non letti), **salvate** con cartelle e "/" per tornare all'indirizzo salvato, **Oggi** con le più recenti in alto
- **Archivio automatico** di Oggi dopo 12 ore, 24 ore, 7 o 30 giorni (le schede che suonano restano) · ⇧⌘K pulisce, ⇧⌘T riapre
- **Barra comandi**: ⌘T nuova scheda, ⌘L cambia indirizzo (Invio = ricarica), passa alle schede già aperte, cronologia, archivio, oltre 40 comandi, "/ " solo comandi, `yt` `gh` `w`… + Tab per cercare in un sito
- **Selettore ⌃Tab** con le anteprime delle 5 schede recenti
- **Schermo diviso** fino a 4 pagine (⌥clic, ⌃⇧=), affiancate o una sopra l'altra, una riga sola nella barra
- **Sbircia**: Shift-clic su un link (o i link dei preferiti verso altri siti) apre una pagina sopra; ⌘O la trasforma in scheda
- **Finestrella** da qualsiasi app con ⌥⌘N, "Apri in" per spostarla in uno spazio
- **Ritocchi** per sito: tinta, saturazione, contrasto, inverti, carattere, dimensione, **Zap** per far sparire elementi, CSS e JS tuoi
- **Controlli del sito**, **trova nella pagina** (⌘F), **cattura** (⇧⌘2), **Raccolta** (archivio, download, catture, ritocchi, spazi · ⇧⌘L)
- **Mini player** con Picture in Picture, **modalità sviluppo** automatica su localhost (Inspector da Safari › Sviluppo), barra larga a piacere

<p align="center"><img src="docs/workspaces.png" alt="Workspaces" width="900"></p>

### Focus · *Studente IB*
Un timer di studio che vive nel notch: **25 minuti di concentrazione e 5 di pausa**, con una pausa lunga ogni 4 giri (i tempi li scegli tu in Impostazioni › Focus). Mentre gira, ai lati del notch vedi quanto manca; a fine giro il notch ti avvisa. Nella scheda trovi i minuti studiati oggi e una barretta per ogni giorno della settimana. Si avvia anche con **⌃⌥F** da qualsiasi app o dal menu di Septem, e se vuoi mette in pausa la musica. Septem si sveglia una volta al minuto, solo mentre il timer gira.

### Claude nel notch · *Developer*
Se usi l'app **Claude**, il notch capisce **da solo** quando sta lavorando (anche nel cloud, **zero token**: guarda solo l'attività dell'app) e ti avvisa quando ha finito. Per le task che girano sul Mac ti mostra anche a che passaggio sono, la lista dei passaggi, i file toccati e un grafico dell'attività. Quando ha finito o ti aspetta, te lo dice. La scheda compare solo mentre Claude è aperto e funziona da sola, senza installare niente.

*(Facoltativo)* In Impostazioni › Claude puoi collegare il **Septem MCP**: Claude ti mostra anche i passaggi delle task nel cloud e può leggere il tuo orario e le scadenze di ManageBac, aggiungerti un compito o lasciarti un promemoria nel notch.

<p align="center"><img src="docs/claude.png" alt="Claude nel notch" width="900"></p>

### GitHub nel notch · *Developer*
Scrivi il tuo nome utente in **Impostazioni › GitHub** e nel notch compare una scheda con i repository che hai toccato di recente, lo stato dell'ultima build delle **GitHub Actions** (in corso, riuscita, fallita) e quanto è durata. Quando una build che stava girando finisce, il notch te lo dice. Con un token *(facoltativo, salvato nel Portachiavi)* vedi anche le notifiche non lette e i repository privati. Consuma pochissimo: una richiesta ogni 5 minuti (ogni 45 secondi solo mentre una build gira), e se non è cambiato niente GitHub non manda dati.


### E poi
- **Qualsiasi musica o video**: Spotify, Apple Music, YouTube in Safari o Chrome, podcast… copertina, play/pausa e brano successivo nel notch, nel widget e sulla schermata di blocco
- Statistiche di ascolto (anche per materia: cosa ascolti in Matematica?)
- **Compiti** veloci dal notch, **batteria**, feedback aptico
- **Consuma pochissimo**: niente controlli continui, si sveglia solo quando succede qualcosa

---

## Aggiornare

Quando esce una versione nuova compare una finestrella sotto il notch: **Aggiorna ora** la installa in circa un minuto, **Più tardi** la installa da sola quando non usi il Mac per qualche minuto. Dopo l'aggiornamento il notch ti dice cosa c'è di nuovo. Puoi fare tutto anche da **Impostazioni › Aggiornamenti** (lì c'è anche l'opzione per aggiornare sempre da solo) o dal menu di Septem → **Aggiorna Septem…**. Septem controlla ogni 6 ore con una richiesta piccolissima a GitHub.

**I tuoi dati restano sempre**: orario, compiti, statistiche e impostazioni stanno in `~/Library/Application Support/Septem`, non dentro l'app.

## Domande

**È sicura?** Il codice è tutto qui, aperto. Septem non chiede password, non cambia impostazioni di sistema e non installa niente fuori dalla tua cartella utente.

**Windows?** L'app è solo per Mac. L'archivio funziona da qualsiasi browser su [septemib.it](https://septemib.it).

**La mia scuola non c'è nell'archivio.** Apri una [issue](https://github.com/zetasax/septem/issues) con il nome della scuola e il dominio email degli studenti.

**Posso usare il codice per un'app mia?** No: Septem è gratis da usare e il codice è visibile, ma non si può copiare, ripubblicare o vendere. Dettagli nella [licenza](LICENSE).

**Voglio contribuire.** Le pull request sono benvenute. Si compila con `bash build.sh`: serve solo `swiftc`, niente Xcode. Il Core sta in `Sources/`, ogni modulo in `Packs/<Nome>/` (compilato con `-D NOME` solo se scelto): `SEPTEM_PACKS="developer" bash build.sh` compila solo Core + Developer, `bash scripts/check-packs.sh` controlla tutte le combinazioni principali.

---

<p align="center">
  <img src="docs/icon.png" width="64" alt=""><br>
  <sub>Fatta da uno studente IB per gli studenti IB. © 2026 Septem: gratis per uso personale, tutti i diritti riservati.<br>Non affiliata all'International Baccalaureate Organization. Le immagini sono illustrazioni dell'interfaccia.</sub>
</p>
