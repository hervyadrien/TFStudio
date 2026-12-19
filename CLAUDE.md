# Consignes pour Claude – TFStudio (fork hervyadrien/TFStudio)

## Langue et posture
- Répondre exclusivement en français, sauf demande de traduction.
- Ne rien inventer ; signaler les incertitudes et challenger les affirmations.
- En cas d'erreur bloquante (crédits épuisés…), attendre l'intervention de l'utilisateur.

## Repères dans le code
- Carte du code et guide des évolutions : `docs/REFERENCE_DEVELOPPEUR.md`.
- Application : Tauri 2 (Rust, `app/src-tauri`, `crates/tf-*`) + interface TypeScript/React (`app/src`).
- Langues : `app/src/constants/locales/`. `en.ts` est la référence ; `fr.ts` doit garder exactement les mêmes clés (contrôlé par `tsc` via `LocaleShape`). Toute nouvelle clé ajoutée dans `en.ts` doit aussi être traduite dans `fr.ts`.

## Vérifications avant commit
- `npm --prefix app run check` (ou `cd app && npx tsc --noEmit -p .`)
- `cd app && npx vitest run`
- `cargo test --locked --workspace` (4 échecs préexistants connus sous Linux : `host::presets`, `tf-merit`, 2 tests needle de `tf-synth`)

## Fin de session : ligne de compilation locale
À la fin de chaque session où des commits ont été poussés, le dernier message doit contenir, dans un bloc de code, la ligne PowerShell que l'utilisateur copie-colle sur son PC Windows pour récupérer le dépôt et compiler l'exécutable avec `build-local-windows.ps1`.

- Remplacer les deux `<BRANCHE>` par le nom réel de la branche de la session (`git branch --show-current`), jamais par une branche d'une autre session.
- Ne donner la ligne qu'après avoir poussé la branche (le script est téléchargé depuis cette branche sur GitHub).

```
powershell -NoProfile -ExecutionPolicy Bypass -Command "& ([scriptblock]::Create((irm 'https://raw.githubusercontent.com/hervyadrien/TFStudio/<BRANCHE>/build-local-windows.ps1'))) -Branch '<BRANCHE>'"
```

Options du script : `-Destination <dossier>` (défaut `%USERPROFILE%\TFStudio`), `-NonInteractive`.
