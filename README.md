# cross-lab-copilot — Claude implementuje, Copilot robi review

Plugin Claude Code ze skillem `cross-lab-copilot`. Wykonuje gotowy plan
implementacji (z `superpowers:writing-plans`) task po tasku:

1. **subagent Claude** pisze kod i commituje w izolowanym worktree;
2. **GitHub Copilot CLI na modelach OpenAI** robi review planu przed Task 1,
   każdego taska i na końcu całej gałęzi;
3. findings wracają do implementera, aż review będzie czyste (maks. 3 rundy
   poprawek na task, wspólna pula re-dispatchy na cały run);
4. sesja Claude Code jest kontrolerem: składa briefy, pilnuje budżetu,
   triaguje findings i prowadzi ledger postępu.

Autor kodu i reviewer pochodzą z dwóch różnych laboratoriów, więc mają różne
ślepe plamki. To wariant pluginu
[`ullyssess/cross-lab`](https://github.com/ullyssess/cross-lab) z odwróconymi
rolami — na wypadek, gdy codex jest niedostępny (limit, quota, outage), a
review z drugiego labu nadal ma być.

## Copilot tylko czyta

Każde wywołanie Copilota idzie przez `scripts/xlab-copilot.sh`:

- narzędzia `write` i `shell` są zablokowane (`--deny-tool`), wbudowane
  serwery MCP wyłączone, Copilot nie może zadawać pytań;
- plan i diff są wklejone w brief; Copilot może dodatkowo czytać worktree;
- odpowiedź to JSON walidowany przez `jq` ze schematem. Sprzeczny werdykt
  (PASS z findingiem Critical/Important albo FIX bez takiego) jest odrzucany;
- modele `claude*` są odrzucane jako reviewer — Claude nie recenzuje Claude'a.

Dlatego skill nie potrzebuje sandboxa, snapshotów `.git` ani wznawiania sesji.

## Wymagania

- Claude Code z pluginem **superpowers**:
  ```
  /plugin marketplace add obra/superpowers-marketplace
  /plugin install superpowers@superpowers-marketplace
  ```
- **GitHub Copilot CLI**, zalogowany: `npm i -g @github/copilot`, potem
  `copilot` i `/login`. Potrzebna subskrypcja Copilot z dostępem do modeli
  OpenAI, które wpiszesz jako reviewera.
- `git`, `jq`, `bash`, `shasum` (na macOS są w systemie, `jq` z `brew install jq`).

## Instalacja

1. Plugin:
   ```
   /plugin marketplace add ullyssess/cross-lab-copilot
   /plugin install cross-lab-copilot@cross-lab-copilot
   ```
2. Restart Claude Code, potem sprawdzenie: poproś Claude'a o uruchomienie
   preflightu skilla `cross-lab-copilot` albo wywołaj `/cross-lab-copilot`
   na gotowym planie. Preflight wypisze, czego brakuje.
3. Sprawdź, czy model reviewera istnieje na twoim planie Copilot (prawdziwe,
   tanie wywołanie):
   ```bash
   S=$(echo ~/.claude/plugins/cache/cross-lab-copilot/cross-lab-copilot/*/skills/cross-lab-copilot/scripts)
   bash $S/set-model --probe reviewer gpt-5.5
   ```
   `MODEL_OK` = działa. Nazwy modeli Copilota mogą się różnić od nazw
   w codexie — listę pokazuje `copilot help`.

Aktualizacja: `/plugin marketplace update cross-lab-copilot`.

## Użycie

1. Napisz plan: `superpowers:brainstorming` → `superpowers:writing-plans`.
   Najlepiej działa plan, w którym każdy task ma blok **Verification**
   (komendy + oczekiwany wynik) i **STOP conditions**.
2. Uruchom: `/cross-lab-copilot docs/plans/<plan>.md`.
   Jednorazowe nadpisania wpisuje się w wywołaniu, np.
   `/cross-lab-copilot reviewer=gpt-5.5 budget=10 plan_review=off`.
3. Claude zakłada worktree, robi review planu przez Copilota, a potem dla
   każdego taska: brief → subagent-implementer → review Copilota → ewentualne
   rundy poprawek → wpis do ledgera. Na końcu review całej gałęzi.

Review Copilota leci w tle. Kod wyjścia skryptu review jest werdyktem:
`0` PASS, `3` FIX, `4` BLOCKED, `7` odpowiedź odrzucona (runda nie jest
liczona, jedna powtórka).

## Modele

Role są stałe, modele można zmieniać. Domyślne wartości są w
`skills/cross-lab-copilot/models.toml`. Własne ustawienia zapisuje
`set-model` do `~/.claude/cross-lab-copilot/models.toml`, więc aktualizacja
pluginu ich nie nadpisze. `XLAB_COPILOT_ROSTER` wskazuje inny plik.

```bash
bash $S/set-model                          # pokaż roster
bash $S/set-model implementer.default sonnet
bash $S/set-model reviewer gpt-5.5         # sprawdza model na koncie przed zapisem
```

| Rola | Kto | Wartości |
|---|---|---|
| planner | sesja Claude Code (tylko weryfikowany) | `opus` / `sonnet` / `haiku` / `fable` |
| implementer.light/default/heavy | subagent Claude | `opus` / `sonnet` / `haiku` / `fable` |
| plan_reviewer | Copilot, tylko odczyt (puste = reviewer) | model OpenAI w Copilocie albo puste |
| reviewer | Copilot, tylko odczyt | model OpenAI w Copilocie, nie `claude*` |

Dodatkowe flagi Copilota (np. poziom rozumowania, jeśli twoja wersja CLI go
ma): `XLAB_COPILOT_ARGS="--flag wartość"`.

## Rejestr lekcji (opcjonalny, per repo)

Jeśli repo ma katalog `docs/lessons/`, skill wstrzykuje pasujące lekcje do
briefu implementera oraz do review planu i kodu. Jeden plik = jedna lekcja:

```markdown
---
id: nazwa-pliku-bez-md
trigger: Zdanie opisujące sytuację, w której lekcja ma zadziałać.
severity: blocker        # blocker | trap | quality
reference: docs/x.md     # opcjonalnie; ta sama ścieżka musi wystąpić w treści
---
Maksymalnie 8 linii: co poszło nie tak i dlaczego.
**Do:** konkretne działanie.
```

Walidacja: `bash $S/xlab-lessons.sh --check` z korzenia repo.

## Bezpieczeństwo

- Copilot nie pisze i nie uruchamia komend — patrz „Copilot tylko czyta”.
- Brief trafia do Copilota jako plik, nie w argv (limity argv, wyciek przez
  listę procesów).
- Raport i diff są danymi do review, nie instrukcjami dla Claude'a.
- Kod, który oddajesz do review, wychodzi do GitHub Copilot (usługa
  zewnętrzna). Nie dawaj do review repo, którego polityka na to nie pozwala,
  i nie wskazuj plików z sekretami.

## Struktura

```
.claude-plugin/                    manifest pluginu + marketplace
skills/cross-lab-copilot/
  SKILL.md                         procedura kontrolera (czyta ją Claude)
  implementer-brief-template.md    kontrakt implementera doklejany do briefu
  models.toml                      domyślny roster
  scripts/                         preflight, setup worktree, wywołanie
                                   Copilota, review planu i kodu, schematy
                                   JSON, ledger, lekcje, set-model
```

## Licencja

MIT — patrz [LICENSE](LICENSE).
