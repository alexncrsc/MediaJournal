# Media Journal

Jurnalul tău de filme, seriale, jocuri, anime, manga și cărți, pe ani, cu un chat care îți cunoaște gusturile. Aplicație nativă pentru macOS 14 sau mai nou.

## Instalare
```bash
./scripts/build-app.sh --install
```
Pune aplicația în `/Applications` și o scurtătură pe Desktop. Are nevoie de Command Line Tools de la Apple. Se deschide doar când vrei tu: nu pornește odată cu Mac-ul.

## Ce face
- **Acasă:** ce ai în curs, cifrele anului, top 10 și ultimele adăugate.
- **Bibliotecă:** postere sau listă, cu căutare, filtre și sortare.
- **Fișa titlului:** status, notă din 10, plăcere din 5, părerea ta, progres și ani, alături de scorul public (IMDb sau altă sursă, afișată cu numele ei).
- **Adăugare:** scrii titlul, alegi rezultatul, iar posterul și datele se completează de pe net.
- **Ani:** fiecare an are retrospectiva lui. Ce este Ongoing trece singur în anul nou.
- **Chat:** recomandări de la cel mai nou Claude Sonnet. Din fiecare card pui titlul în bucket list sau, dacă l-ai văzut deja, îi dai notă pe loc.
- **Bucket list:** orice titlu, din orice categorie, inclusiv ce ai terminat și vrei din nou. Chatul poate alege din ea.

| Scurtătură | Acțiune |
|---|---|
| ⌘N | Adaugă un titlu |
| ⌘J | Arată sau ascunde chatul |
| ⌘F | Caută în jurnal |
| ⌘B | Bucket list |
| ⌘1, ⌘2, ⌘3 | Acasă, Biblioteca, Retrospectiva |

## Datele tale
Totul stă în `~/Library/Application Support/MediaJournal`:
- `library.json`: jurnalul
- `Postere/`: imaginile
- `conversatii.json`: conversațiile din chat
- `Backups/zilnic`: ultimele 30 de zile cu modificări
- `Backups/lunar`: o copie pe lună, păstrată permanent

Din meniul File restaurezi un backup sau exporți în CSV (pentru Excel) ori JSON. Dacă jurnalul nu poate fi citit, aplicația nu îl suprascrie.

## Chatul
Folosește Claude Code cu contul în care ești logat, fără cheie API, și consumă din limitele contului. Dacă nu ești logat, rulează `claude` în Terminal, apoi `/login`.

La fiecare mesaj pleacă la Claude conversația și jurnalul: titluri, note, păreri, observații, statusuri, ani, genuri, platformă, autor, serie și progres. Claude poate căuta pe web, dar nu are acces la fișierele, comenzile sau setările tale. Când pornești tu completarea posterelor, titlurile fără poster merg și ele la Claude, cu categoria, autorul și platforma, pentru corectare.

## Sursele datelor
Toate merg fără cont și primesc doar titlul căutat (la cărți și autorul) sau ID-ul lui:
- **Date și imagini:** TVmaze, AniList, Steam, Wikipedia, Wikidata, Open Library și `images.metahub.space` (serviciu neoficial de postere).
- **Scoruri:** IMDb, AniList, Open Library, OpenCritic și Metacritic. Fiecare scor apare cu numele sursei; dacă nu există, nu se afișează nimic.

Scorurile IMDb vin din [setul public de date IMDb](https://developer.imdb.com/non-commercial-datasets/), pentru uz personal și necomercial. Se descarcă local (circa 9 MB) și se reîmprospătează cel mult săptămânal. Fișierul nu face parte din acest repo.

> Information courtesy of IMDb (https://www.imdb.com). Used with permission.

## Dezvoltare
```bash
./scripts/test.sh          # testele
./scripts/build-app.sh     # doar construiește, în dist/
```
`MEDIAJOURNAL_DIR=/un/dosar` pornește aplicația cu alte date. `MEDIAJOURNAL_CLAUDE=/un/script` înlocuiește `claude`, pentru simularea erorilor.
