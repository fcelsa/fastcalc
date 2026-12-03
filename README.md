# FastCalc

FastCalc is a lightweight macOS calculator designed for fast keyboard input and a paper-roll style history.

It runs as a menu bar utility, supports a global hotkey, and keeps both window state and tape content between launches.

It doesn't have a typical on-screen input interface (numeric keypad and functions); this is its unique minimalist feature.

## Features

- Menu bar app with quick show/hide toggle
- Configurable global hotkey with custom key combinations (default: `F16`, registered through Carbon hotkey APIs)
- Paper-roll UI with editable rows for operators, percent values, and result inputs
- Running total support with grand-total recall behavior
- Percent handling with operator-aware conversion
- Repeated equals for multiplication/division only: after `a * b =` or `a / b =`, typing a new first operand and pressing `=` reuses the same second operand
- Single delete reset + double delete full clear behavior
- Persistent app state (window frame, visibility, roll content, selection, scroll)
- Decimal formatting settings:
  - Floating or fixed decimals (0 to 8 places)
  - Rounding mode: down, nearest, up

## Requirements

- macOS 12+
- Swift 6.2 toolchain
- Xcode or Command Line Tools

## Build From Source

1. Clone the repository and move into it:

   ```bash
   git clone <repo-url>
   cd fastcalc
   ```

2. Build the executable:

   ```bash
   swift build -c release
   ```

3. Run the app directly from SwiftPM (development mode):

   ```bash
   swift run fastcalc
   ```

## Create a Universal .app Bundle

Use the provided packaging script:

```bash
./buildapp.sh
```

The script:

- Builds release binaries for `arm64` and `x86_64`
- Merges them into a universal binary
- Creates `dist/FastCalc.app`
- Produces `dist/FastCalc-macOS-universal.zip`
- Applies the local signing identity `-` by default (or `FASTCALC_CODESIGN_IDENTITY` when configured)
- Verifies the signature and the generated `Info.plist`

Release version and build number can be supplied explicitly:

```bash
FASTCALC_VERSION=1.2.3 FASTCALC_BUILD_NUMBER=42 ./buildapp.sh
```

Without overrides, a checkout at an exact `vX.Y.Z` tag uses that version; otherwise the
development bundle uses `1.0.0`. Local/ad-hoc signing is intentional for the current
release process. Developer ID signing, hardened runtime, notarization, and stapling are
deferred to a later publication phase.

## Keyboard Controls

- Global toggle hotkey: recordable in Settings (custom key + modifiers, default `F16`) show/hide the interface and return the focus to the calling application (fallback on Finder/Desktop) `Esc` on normal operation do the same, without hiding application.
- `0-9`, `.`, `,`: numeric input
- `+`, `-`, `*`, `/`, `x`: operators
- `P`: open multifunction popover (`x²`, `x³`, `xⁿ`, `√`) when current draft is a valid number
- `F`: open user-defined functions popover (configured in Settings > Funzioni F) when current draft is a valid number
- `H`: toggle on/off the quick keyboard help popover on the side of the window
- `1`, `2`, `3`, `4` while popover is open: select `x²`, `x³`, `xⁿ`, `√`
- `Up` / `Down` while popover is open: move selection
- `Enter` while popover is open: confirm selected action
- `Esc` while popover is open: close without changes
- `D`: Percentage delta (% change between two values)
- `%`: percent conversion
- `Enter` or `=` or `T`: compute result
- `M`: add selected row numeric value to FIFO memory (fallback: GT)
- `R`: recall FIFO memory as operand number (`Option`+`R`: open FIFO list popover with sum/average)
- `S`: voice-read the numeric value on the selected row
- `Backspace`: delete one character from current draft input
- `Delete` (single press): reset current calculation
- `Delete` (double press within threshold): full clear (including roll); with title bar enabled, keeps current window position
- `Option` + `Delete` (double press within threshold): full clear (including roll) and reset window position
- `Cmd`+`Z` full clear undo
- `Cmd`+`1...5`: switch to quick context slot 1...5
- `Cmd`+`Option`+`1...5`: duplicate current calculation into quick context slot 1...5 and switch there
- `Up` / `Down`: move editable row selection
- `Home` / `End`: jump to first/last editable row
- `Enter` on an editable committed row: edit row value
- `Enter` on a `#` row: edit text value (non numeric)
- `N`: add short note (tag, label or call it whatever) on the selected row.
- `#`: add text note in the row (marked with `#` on operator column
- `Esc` while editing: cancel edit

Notes for `P` actions:
- `x²`, `x³`, `√` are applied immediately to the current draft value.
- `xⁿ` commits the `^` operator row and waits for exponent input.
- Exponent for `xⁿ` accepts integer values (positive, zero, negative).
- `xⁿ` is computed with `Enter`/`=` like other binary operators.
- Invalid cases trigger a beep and do not alter draft/tape (example: non-integer exponent, `0` raised to a negative exponent, `√` of a negative value).

Notes for `F` actions:
- User functions are configured in Settings, tab `Funzioni utente`.
- Each function has: `Nome`, `Simbolo` (max 2 characters, Unicode/emoji allowed), `Calcolo`.
- `Calcolo` can reference current operand using `x` (or `{x}`), example: `(x*1.22)+5`.
- Expressions support decimal numbers, `x`, `{x}`, parentheses, unary signs, `+`, `-`,
  `*`, `/`, integer powers with `^`, and postfix `%`.
- Expressions are limited to 256 characters, powers to a magnitude of 1,000, and nesting
  to a bounded depth. Executable code, selectors, key paths, and function calls are not accepted.

Text rows (`#`) and label (`N`) accepted characters:
- letters and numbers
- spaces and common punctuation
- tabs/newlines/control characters are sanitized (removed or normalized)

All row with input operand are editable, recalculation is performed only for the relevant portion; also percent operation can be edited in the result row, for exampe:
73 + 10% = 80,3
difference is 7,3 and this row can be edited and will see difference % update.


## Tests

Run the test suite with:

```bash
swift test
```

Note: the package includes `swift-testing` as an explicit dependency to support environments where `import Testing` is not available by default with Command Line Tools only.

## External State File Format (.fcalc / .fastcalc)

FastCalc supports exporting and importing full app state to external files, useful for backup and sync across installations.

- Supported extensions: `.fcalc`, `.fastcalc`
- Preferred default extension: `.fcalc`
- Default filename pattern: `YYYY-MM-DD-HH-MM-SS.fcalc`

JSON envelope format (versioned):

```json
{
   "format": "fastcalc-state",
   "version": 1,
   "exportedAt": "2026-05-07T12:34:56Z",
   "state": {
      "rollText": "...",
      "selectedLocation": 0,
      "scrollOffsetY": 0,
      "windowFrame": "{{x, y}, {w, h}}",
      "windowVisible": false,
      "totalizerFIFO": ["10.5", "-3", "42"]
   }
}
```

Security and compatibility notes:

- Format identifier and version are validated during import.
- Unsupported versions are rejected.
- Import is restricted to local files with allowed extensions.
- File size is capped at 5 MB and checked from file metadata before decoding.
- Calculation tapes are limited to 512 rows, with at most 1,000 characters per row.
- Payload validation includes FIFO decimal parsing, numeric bounds, row limits, and window-frame checks.
- Export uses an atomic write and applies restrictive POSIX permissions (`0600`).

## Resources

Place app assets (for example an `.icns` icon) in the `resources/` directory.

## Project Layout

- `Sources/FastCalcCore`: calculation logic and models
- `Sources/FastCalcUI`: app controller, window/menu bar UI, settings, formatting
- `Sources/fastcalc`: executable entry point
- `Tests/FastCalcCoreTests`: unit tests for engine and delete tracker

## Publishing a Release

Use:

```bash
./release.sh v1.2.3
```

What `release.sh` does:

1. Runs local preflight checks with `swift test`.
2. Requires a clean worktree and a valid `vX.Y.Z` tag.
3. Builds and packages artifacts before creating the tag, so failed builds cannot leave
   a new release tag.
4. If the tag does not exist locally:
   - asks confirmation,
   - creates an annotated local tag only after packaging succeeds.
5. If the tag already exists locally:
   - informs: `Tag vX.Y.Z already exists locally.`
   - asks if you want to continue in publish-only mode,
   - verifies that the tag points to `HEAD`.
6. Produces artifacts in `dist/` (`.zip`, `.dmg`) and writes `dist/SHA256SUMS`.
7. Does not push commits or tags. The maintainer manually pushes the tag.
8. If `gh` is available and the tag is already on the remote:
   - creates or updates GitHub Release,
   - uploads/replaces assets (`--clobber`),
   - updates release notes with checksums.
9. If `gh` is not available:
   - keeps artifacts locally in `dist/`,
   - prints instructions for manual publication.

Typical workflows:

```bash
# Standard release (new tag)
./release.sh v1.2.3

# Tag already exists locally -> choose publish-only when prompted
./release.sh v1.2.3
```

Manual asset-only update (optional):

```bash
gh release upload vX.Y.Z dist/* --clobber
```

Publishing requirements: a valid release tag, a clean worktree, SwiftPM build tools, and
optionally `gh` authenticated with permissions to create/edit releases. Git remote
synchronization is an explicit manual maintainer step.

## Note per utenti che scaricano binari non notarizzati

Se scarichi un `.zip` o `.dmg` dalla sezione `dist/` (o da una release non notarizzata), macOS potrebbe bloccare l'apertura dell'app tramite Gatekeeper. Opzioni sicure e consigli pratici:

- **Verifica il checksum**: confronta l'hash SHA‑256 dell'artefatto scaricato con quello pubblicato dal maintainer prima di aprirlo.

```bash
# Esempio: calcola SHA-256 del DMG o ZIP scaricato
shasum -a 256 FastCalc-macOS-universal.zip
shasum -a 256 FastCalc-1.2.3-macOS-universal.dmg
```

- **Apri usando il Finder (consigliato per utenti non esperti)**:
   - Ctrl‑clic (o clic destro) sull'app e scegli "Apri"; nella finestra di dialogo che appare conferma l'apertura.
   - Se il pulsante "Apri comunque" è richiesto, vai in `Impostazioni di Sistema > Privacy e Sicurezza` e autorizza l'app temporaneamente.

- **Metodi da terminale (per utenti avanzati)**:
   - Rimuovere l'attributo di quarantena (sblocca l'app):

```bash
# rimuove l'attributo di quarantena dall'app o dal bundle
xattr -rd com.apple.quarantine /percorso/alla/FastCalc.app
```

   - In alternativa aggiungere al sistema come applicazione attendibile (meno consigliato senza firma valida):

```bash
sudo spctl --add /percorso/alla/FastCalc.app
```

- **Avvertenze**:
   - Non disabilitare permanentemente Gatekeeper (`spctl --master-disable`) su macchine di produzione o personali condivise.
   - Preferisci sempre scaricare artefatti da fonti fidate e verificare checksum/firming prima di concedere permessi.

La release corrente usa firma locale/ad-hoc. La notarizzazione Apple non è inclusa e
sarà aggiunta in una fase finale del ciclo di pubblicazione.

## Privacy e dati locali

FastCalc non richiede un account, non usa telemetria e non invia calcoli o note a servizi
esterni. Lo stato dell'applicazione viene conservato localmente tramite `UserDefaults`;
un file `.fcalc` contiene la striscia esportata, le note, la selezione, la FIFO e lo stato
della finestra.

I file esportati sono in chiaro e possono contenere dati personali inseriti dall'utente.
Proteggili come qualsiasi altro documento di lavoro. L'operazione di export tenta di
impostare permessi POSIX restrittivi (`0600`), ma i permessi effettivi dipendono dal file
system. La cancellazione completa della cronologia dall'app elimina anche lo stato rapido
locale corrente; non elimina copie precedentemente esportate.


## TODO List
- ~~Add configurable global hotkey~~
- ~~Add delta % difference calculation~~
- ~~Add power and square root calculation~~
- ~~Implement macro/functions management (`F` Key ?)~~
- ~~Adjust copy as image for a entire roll~~
- ~~Adjust code for i18n and prepare for fast and easy l10n~~
- ~~Remove row numbering on separator — — — —~~
- ~~Add save/load functionality~~
- ~~Fix the bug when delta % calculation are edited~~
- Ability to put any number under selected row in the fifo memory <--- reopen to fix it!
- do it above with Option+M key...
- M key alone put in fifo memory the current value of GT
- Improve status bar behaviour and functionality

## License

MIT License (see `LICENSE`).
