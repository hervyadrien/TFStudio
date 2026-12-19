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

## Fin de session : commande de mise à jour et compilation locale
À la fin de chaque session où des commits ont été poussés, le dernier message doit contenir, dans un bloc de code, la commande que l'utilisateur lance depuis PowerShell ouvert dans son dossier local du dépôt, pour passer sur la branche de la session et compiler l'exécutable :

```
scripts\windows\maj-build.bat <BRANCHE>
```

- Remplacer `<BRANCHE>` par le nom réel de la branche de la session (`git branch --show-current`), jamais par une branche d'une autre session.
- Ne donner la commande qu'après avoir poussé la branche : le script fait `git fetch` puis `git checkout` de cette branche depuis GitHub.
- Le `.bat` appelle `scripts/windows/maj-build.ps1` (vérification des outils, `npm ci`, `tauri build --no-bundle`) sur la racine du dépôt. Il refuse de continuer si des fichiers suivis ont des modifications locales non commitées.
- `maj-build.bat` doit rester d'un seul bloc entre parenthèses (CRLF) : `cmd` relit un `.bat` au fil de l'exécution et `git checkout` peut le réécrire en cours de route.
