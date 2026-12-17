# TFStudio : référence développeur (carte du code pour modifications fonctionnelles)

> Document rédigé à partir de la lecture du dépôt (version de travail **2.3.0**, décembre 2026).
> Chaque chemin, type, commande ou fonction cité existe dans le code au moment de la rédaction.
> Les points non vérifiés ou ambigus sont signalés par **[Incertain]**.
> Chemins relatifs à la racine du dépôt (`/home/user/TFStudio`).

---

## Sommaire

1. [Vue d'ensemble](#1-vue-densemble)
2. [Architecture](#2-architecture)
3. [Modèle de données](#3-modèle-de-données)
4. [Catalogue des commandes Tauri et événements](#4-catalogue-des-commandes-tauri-et-événements)
5. [Front : état, fenêtres, ribbon, i18n, paramètres, thèmes](#5-front--état-fenêtres-ribbon-i18n-paramètres-thèmes)
6. [Fonctionnalités métier](#6-fonctionnalités-métier)
7. [Recettes « Comment faire »](#7-recettes--comment-faire-)
8. [Tests](#8-tests)
9. [Pièges et conventions](#9-pièges-et-conventions)
10. [Glossaire couches minces ↔ code](#10-glossaire-couches-minces--code)

---

## 1. Vue d'ensemble

### 1.1 But

TFStudio est un logiciel open source (licence MIT, `LICENSE`) de **conception, d'analyse et d'optimisation de revêtements optiques en couches minces** : antireflets, miroirs, séparatrices, filtres (passe-bande, WDM, passe-haut/bas). Il modélise la pièce entière (face avant, substrat épais, face arrière), raffine ou synthétise un empilement à partir de cibles, et traite la production (monitoring de dépôt, tolérances Monte-Carlo, mesures). Voir `README.md`.

Historique important : l'application est le **portage Tauri/Rust d'une application JavaScript/Electron** antérieure. Beaucoup de commentaires citent les fichiers d'origine (`main/ipc/projects.js`, `useAnalysisEvaluation` du « JavaScript app », etc.), et le front parle encore à un objet `window.electronAPI` (voir §2.4). Les crates Rust sont tenues aux résultats numériques de l'app JS par des fixtures (`crates/*/tests/data`, `tools/reference/`).

### 1.2 Stack et versions

| Élément | Version / source |
|---|---|
| Version produit | `2.3.0` — `Cargo.toml` (`[workspace.package] version`), `app/package.json`, `app/src-tauri/tauri.conf.json`, `app/demo/package.json`, `docs-site/package.json`, `tools/locale-editor/package.json` (cohérence vérifiée par `tools/check-release-version.mjs`) |
| Rust | 1.100.0 (CONTRIBUTING.md, CI), édition **2024**, `resolver = "2"` |
| Node.js | 24.18.0 (CONTRIBUTING.md, CI) |
| Tauri | 2 (`tauri = { version = "2", features = ["devtools"] }`, `tauri-plugin-dialog = "2"`) |
| Front | React ^19.3, TypeScript ~7.0.2, Vite ^8, Vitest ^5.1, ECharts ^6.1 (+ echarts-gl), KaTeX, CodeMirror 6 (`app/package.json`) |
| Génération de types | `ts-rs = "12"` (workspace) |
| Noyau matrices de transfert | `tmmcore = "=0.1.0"` **épinglé** depuis crates.io (`Cargo.toml`) |
| Identifiant d'app | `xyz.tfstudio.TFStudio` (`tauri.conf.json`) |
| Docs utilisateur | Astro Starlight (`docs-site/`) |

Profil `dev` : `opt-level = 3` pour les crates numériques, `opt-level = 0` pour `tf-app` (compilation rapide). Profil `release` : LTO, `codegen-units = 1`, `panic = "abort"`, `strip`.

### 1.3 Commandes réelles

Scripts npm (`app/package.json`) :

| Commande | Effet |
|---|---|
| `npm --prefix app ci` | installe les dépendances front |
| `npm --prefix app run tauri dev` | lance l'app de dev (Vite sur le port 1420 + Tauri ; `beforeDevCommand` exécute `node scripts/stage-script-node.mjs && npm run dev`) |
| `npm --prefix app run build` | `tsc --noEmit && vite build` |
| `npm --prefix app run test` | `vitest run` |
| `npm --prefix app run test:coverage` | vitest + couverture v8 |
| `npm --prefix app run typecheck` | `tsc --noEmit` |
| `npm --prefix app run types` | régénère les types TS depuis Rust (ts-rs) → `app/src/backend/types/` |
| `npm --prefix app run types:check` | vérifie que les types commités sont à jour |
| `npm --prefix app run check` | typecheck + types:check + test |
| `npm --prefix app run release:build` | `node ../tools/build-release.mjs` |

Rust :

```bash
cargo test --locked --workspace
cargo test --locked --workspace --doc
cargo clippy --locked --workspace --all-targets
```

Docs : `npm --prefix docs-site ci && npm --prefix docs-site run build` (le `prebuild` exécute `api:check` = `node rust-api-status.mjs --check`) ; `npm --prefix docs-site run api:generate` après modification des routes d'automatisation.

Démo navigateur (`app/demo/README.md`) : `rustup target add wasm32-unknown-unknown`, `cargo install --locked wasm-bindgen-cli --version 0.2.130`, puis dans `app/` : `npm run --prefix demo build:wasm`, `npm test --prefix demo`, `npm exec -- vite build --config vite.demo.config.ts`.

Paquets : `build-windows.ps1`, `build-linux.sh`, `build-linux.ps1` (WSL) → `target/release-packages/…` (CONTRIBUTING.md).

### 1.4 CI (`.github/workflows/`)

- `ci.yml` :
  - job **demo** → réutilise `browser-demo.yml` (build wasm, tests démo, build Vite démo).
  - job **app** (windows-2022) : `npm --prefix app ci`, tests de `tools/locale-editor`, `node tools/check-release-version.mjs`, `npm --prefix app run build`, `npm --prefix app run test:coverage`, `npm --prefix app run types:check`, `cargo llvm-cov --locked --workspace` (avec `TS_RS_EXPORT_DIR` vers un dossier temporaire), `cargo test --workspace --doc`, upload Codecov, `cargo clippy --locked --workspace --all-targets`.
  - job **docs** (ubuntu) : build `docs-site`.
  - job **qlty** : `qlty check`/`smells` sur le code modifié.
- `macos-packages.yml`, `release-rehearsal.yml`, `windows-upgrade.yml` : paquets et tests de mise à niveau (non détaillés ici).

---

## 2. Architecture

### 2.1 Arborescence commentée

```
Cargo.toml                 workspace : members = crates/* + app/src-tauri ; exclude = crates/tmmcore
.cargo/config.toml         TS_RS_EXPORT_DIR = app/src/backend/types (sortie ts-rs)
crates/
  tmmcore/                 COPIE du noyau TMM (exclue du workspace ; le build utilise tmmcore 0.1.0 de crates.io)
  tf-materials/            constantes optiques : formules de dispersion, tables n,k, catalogues, fits
  tf-design/               le design (avant/substrat/arrière), fichier .tfs, catalogues, éditions
  tf-optics/               R/T/A, phase, GD/GDD/TOD, champ E, admittance, ellipsométrie, cône d'incidence
  tf-color/                colorimétrie CIE (XYZ, Lab, Luv, Hunter, λ dominante, CCT, ΔE)
  tf-stress/               contraintes des films, courbure (bow), énergie, fissuration/délaminage
  tf-merit/                fonction de mérite : opérandes, évaluation, jacobien, needle scan, qualificateurs
  tf-refine/               raffinement des épaisseurs (DLS, Newton, TR, Newton-CG, SQP, CG, DE, SA)
  tf-synth/                synthèse : needle, gradual evolution, structural, deep
  tf-monitor/              monitoring optique de dépôt (puce témoin, worksheet, simulation)
  tf-montecarlo/           analyse d'erreurs Monte-Carlo, rendement (yield) + intervalle de Wilson
  tf-nk/                   caractérisation n,k,épaisseur depuis R/T ou Ψ/Δ mesurés
  tf-filter/               assistant filtres passe-bande étroits / WDM
app/
  index.html, vite.config.ts, vite.demo.config.ts, tsconfig.json
  src/                     front React (TypeScript)
  src-tauri/               crate Rust « tf-app » (lib tf_app_lib) : hôte Tauri, commandes, automation, MCP
  demo/                    démo navigateur (même moteur Rust compilé en wasm)
  scripts/                 types.mjs (ts-rs), stage-script-node.mjs, vendor-script-clients.mjs, stage-appearance.mjs
docs-site/                 documentation utilisateur Astro Starlight (en + zh) ; slugs d'aide des fenêtres
docs/                      legacy-test-coverage.md (+ ce fichier)
skills/coating-design/     SKILL.md pour agents IA utilisant le serveur MCP
tools/                     reference/ (enregistrement des fixtures depuis l'app JS), locale-editor/,
                           snapshot-mcp.mjs, check-*.py/mjs (packaging, API), build-release.mjs, …
packaging/, assets/        paquets et images
```

#### `app/src` (front)

| Dossier / fichier | Rôle |
|---|---|
| `main.ts` | point d'entrée : `installElectronApi()`, puis rend `App` dans un `ErrorBoundary` |
| `globals.ts` | expose `window.React`, `window.ReactDOM`, `window.echarts`, `window.katex` (les composants copiés de l'app JS utilisent ces globales, d'où `declare const React` partout) |
| `App.ts` | coquille : `TitleBar`, `Toolbar` (ribbon), `ProjectExplorer`, `DockingLayout`, `SpectralMonitor`, `LiveBridgeHost`, `AppModals`, enveloppés dans `AnalysisSettingsProvider` → `DesignProvider` → `UpdateProvider` |
| `backend/` | **seul point de contact avec Tauri** : `index.ts` (fonctions typées `invoke`/`listen`), `electronApi.ts` (pont `window.electronAPI`), `liveLink.ts`, `scriptConsole.ts`, `types/` (générés par ts-rs, 119 fichiers) |
| `components/` | coquille, `docking/` (layout, fenêtres flottantes, `windowRegistry.ts`), `dialogs/` (Settings, Welcome, import de designs…), `windows/<onglet>/<outil>/` (fenêtres outils), `ui/` (contrôles partagés), `live/` (Interactive), `panels/` (explorateur de projets) |
| `hooks/` | état applicatif par domaine : `useDesignStore`, `useProjectTree`, `useAppSettings`, `useWorkspaceLayout`, `useAppCommands`, `useAppDialogs`, `useWelcomeAndTutorials`, … |
| `state/` | contextes React : `DesignContext.ts`, `AnalysisSettingsContext.ts`, `refreshAll.ts`, `runDesignApply.ts`, `evalParamsSession.ts`, `useLiveDesign.ts` |
| `constants/` | `locales/` (i18n), `analysisDefaults.ts` (défauts d'affichage des fenêtres d'analyse), `colorPalettes.ts` (thèmes) |
| `utils/` | logique TS : `io/` (fichiers, imports/exports, session), `materials/` (parseurs, catalogues, formules), `physics/` (modèle d'opérandes, colorimétrie, etc.), `refinement/`, `needle/`, `gradualEvolution/`, `structural/`, `synthesis/`, `monitoring/`, `report/`, `theme/`, … |
| `features/` | `coatingAppearance/` (simulateur d'aspect, chargé en lazy), `coatingChooser/` |

#### `app/src-tauri/src` (crate `tf-app`)

| Fichier / dossier | Rôle |
|---|---|
| `main.rs` → `lib.rs` → `desktop.rs::run()` | démarrage ; `desktop.rs` construit le `tauri::Builder`, gère l'instance unique, et **enregistre toutes les commandes** (`generate_handler!`) |
| `commands/` | commandes Tauri, un module par domaine (`design`, `optics`, `merit`, `refine`, `refinement`, `synthesis`, `characterization`, `benchmark`, `materials`, `host`, `presets`, `process_files`, `chart_export`, `report_export`, `app_info`) |
| `analysis.rs` + `analysis/` | **dispatcher d'analyses par nom** (`evaluate(operation, payload, catalogs)`), utilisé par la commande `host_analysis_evaluate` et par la démo wasm |
| `*_view.rs` | vues sérialisables vers le front (`spectrum_view`, `merit_view`, `color_view`, `field_view`, `admittance_view`, `delay_view`, `ellipsometry_view`, `material_view`, `refine_view`, `synthesis_view`, `gradual_view`, `view.rs`) avec `#[derive(TS)] #[ts(export)]` |
| `*_run.rs` | exécutions longues sur thread avec événements (`refinement_run`, `synthesis_run`, `gradual_run`, `structural_run`, `deep_run`, `nk_run`, `benchmark_run`) |
| `host/` | disque et OS : projets (`projects.rs`), fichier `.tfs` (`design_file.rs`), import de designs (`design_import.rs`), catalogues (`catalogs.rs`), refractiveindex.info (`rii.rs`), dossiers utilisateur (`paths.rs`, `data_folder.rs`), `settings.rs`, `presets.rs`, `updates.rs`, `instance.rs`, `portable.rs`, `seed.rs`, `manual.rs` |
| `session.rs` | design ouvert « côté Rust » (tf-design) + catalogues chargés (`AppState`) |
| `automation.rs` + `automation/` | API headless (`--api`) : routes `automation/routes.rs` (`CALLS`), serveur stdio `automation/server.rs` |
| `mcp.rs` + `mcp/` | serveur MCP stdio (`--mcp`), catalogue d'outils `mcp/schema.rs` + `legacy.json`, `standalone-optics.json`, `appearance.json` |
| `live_link.rs` + `live_link/` | lien « Interactive » entre l'app de bureau et `--api --live` / `--mcp --live` |
| `script_console.rs` + `script_console/` | Script Console (JS/Python) exécutée contre une session d'automatisation privée ; runtimes dans `app/src-tauri/script-runtime/` |
| `float_windows.rs`, `drag_ghost.rs`, `main_window.rs`, `window_shortcuts.rs` | fenêtres natives détachées, aperçu de glisser, fenêtre principale |
| `browser.rs` | exports wasm (`analyze`, `run`, `merit_values`, `read_design`, `material_yaml`, `decode_text`) pour la démo |
| `error.rs` | `AppError` (message affiché par l'UI) |

#### Crates et rôle physique

| Crate | Rôle physique | Points d'entrée publics notables |
|---|---|---|
| `tmmcore` (externe, 0.1.0) | matrices caractéristiques de couches absorbantes, r/t complexes, R/T/A, dérivées exactes en épaisseur (jacobien, hessien, needle), phase/GD/GDD/TOD, champ, admittance | `Stack`, `Layer`, `coefficients`, `spectrum`, `field_profile`, `interface_admittances`, `Jet` |
| `tf-materials` | n+ik(λ) : formules (Zemax AGF 1–13, séries 101–106, refractiveindex.info 201–209), tables interpolées, fits, mélanges, catalogues | `Formula`, `Material`, `Model`, `Catalogs`, `Library`, `MaterialRecord` |
| `tf-design` | la pièce : milieux, substrat, couches avant/arrière, `.tfs`, résolution des matériaux | `Design`, `Layer`, `Substrate`, `TFS_VERSION`, `load_catalogs`, `SurfaceMode`, `Side` |
| `tf-optics` | spectres R/T/A d'une face et de la pièce (substrat incohérent), phase, retards, champ E, admittance, ellipsométrie, cône, limite AR, admittances inclinées | `spectrum`, `PhaseEvaluator`, `delay_spectrum`, `slab_spectrum`, `EvalMode`, `resolve_eval_mode`, `thickness_jacobian_at`, `needle_scan_at`, `antireflection_limit` |
| `tf-color` | colorimétrie d'un spectre | `color_report`, `ciede2000`, `correlated_color_temperature`, `Illuminant`, `Observer` |
| `tf-stress` | contraintes (Pa, N/m), bow, énergie, fissuration/délaminage | `analyze`, `counted_sides` |
| `tf-merit` | fonction de mérite (MF/OMF), opérandes, résidus, jacobien, needle slopes, qualificateurs (spécification) | `Operand`, `Kind`, `evaluate`, `evaluate_in`, `calc_mf`, `calc_omf`, `contributions`, `Context`, `needle_slopes` |
| `tf-refine` | minimisation des épaisseurs | `refine`, `refine_in_environments`, `Engine`, `Method`, `Options` |
| `tf-synth` | synthèse de structure | `run_needle`, `run_gradual_evolution`, structural, deep, `run_bench_synthesis` |
| `tf-monitor` | signal d'une puce témoin pendant la croissance, worksheet, simulation | `build_monitor_worksheet`, `auto_chip_lambdas`, `turning_sensitivity`, `build_chip_rows` |
| `tf-montecarlo` | erreurs aléatoires épaisseur/indice, corridor, yield | `run`, `run_with_progress`, `trial_curve`, `monte_carlo_view`, `wilson_interval` |
| `tf-nk` | n,k,d d'un film depuis R/T ou Ψ/Δ (enveloppes → pointwise → fit dispersion → raffinement TMM) | `Request`, `Characterization`, `run` |
| `tf-filter` | prototype Fabry-Perot multi-cavités, recherche entière miroirs/espaceurs, adaptation au milieu incident | `global_integer_search`, `adjust_to_incident_medium`, `build_target` |

### 2.2 Graphe de dépendances entre crates

D'après les sections `[dependencies]` de chaque `crates/*/Cargo.toml` :

```
tmmcore (crates.io =0.1.0)
tf-color        : (aucune crate tf)
tf-materials    : (aucune crate tf)
tf-design       → tf-materials
tf-stress       → tf-design, tf-materials
tf-optics       → tf-design, tf-materials, tmmcore           (+ rayon)
tf-nk           → tf-materials, tf-optics, tmmcore
tf-monitor      → tf-design, tf-materials, tf-optics, tmmcore
tf-merit        → tf-color, tf-design, tf-materials, tf-optics, tf-stress, tmmcore
tf-refine       → tf-design, tf-materials, tf-merit
tf-synth        → tf-design, tf-merit, tf-refine
tf-montecarlo   → tf-design, tf-materials, tf-merit, tf-optics, tf-refine
tf-filter       → tf-design, tf-materials, tf-refine, tmmcore
tf-app (app/src-tauri) → toutes les crates tf-* + tmmcore + tauri
```

### 2.3 Flux front → IPC → Rust → crates

Il existe **trois chemins** d'appel, à connaître avant toute modification :

1. **Analyses « à la demande » (chemin principal des fenêtres d'analyse)**
   `useAnalysisEvaluation(enabled, operation, payload)` ou `evaluateOnAnalysisWorker(operation, payload)` (`app/src/components/windows/analysis/useAnalysisEvaluation.ts`)
   → `window.electronAPI.analysisEvaluate(operation, payload)` (`app/src/backend/electronApi.ts`)
   → `invoke("host_analysis_evaluate", { operation, payload })`
   → `commands::host::host_analysis_evaluate` (`app/src-tauri/src/commands/host.rs`) — certaines opérations longues passent par `spawn_blocking`
   → `crate::analysis::evaluate` (`app/src-tauri/src/analysis.rs`, gros `match operation`)
   → module `analysis/<x>.rs` → crate(s) `tf-*`.
   Le payload transporte **le design JSON complet** (le front ajoute la définition des matériaux via `embedDesignMaterials`, fonction `portable()`), désérialisé côté Rust par `tf_design::Design::from_json`.
   Les tâches longues suivent le motif `<op>Run` / `<op>Progress` / `<op>Stop` interrogé par `useAnalysisJob.ts`.

2. **Exécutions longues avec événements** (raffinement, synthèse, n,k, benchmark)
   `app/src/utils/refinement/runRefinement.ts`, `utils/needle/runNeedle.ts`, `utils/gradualEvolution/runGradualEvolution.ts`, `utils/structural/runStructural.ts`, `components/windows/optimization/deepSynthesis/runners/*`, `components/windows/dataExchange/nkCharacterization/characterizationRun.ts`, `utils/benchmark/optimizerBenchmark.ts`
   → fonctions typées de `app/src/backend/index.ts` (`startRefinement`, `startNeedle`, `startGradual`, `startStructural`, `startDeep`, `startCharacterization`, `startBenchmark`, `stop*`, `on*`)
   → commandes `start_*`/`stop_*` → `*_run.rs` → `app.emit(EVENT, …)` avec `EVENT` = `"refinement"`, `"synthesis"`, `"characterization"`, `"benchmark"`.

3. **Hôte (disque, dialogues, OS)** : `window.electronAPI.*` → commandes `host_*` (projets, catalogues, presets, settings, exports…), qui répondent des objets `{ success, … }` hérités de l'app Electron.

Le front stocke et édite le design **en TypeScript** (objets `SavedDesign`, `app/src/utils/io/newDesign.ts`) ; il n'y a pas d'état de design autoritaire côté Rust pour l'UI (les commandes `new_design`/`edit_design`/`open_design`… de `commands/design.rs` existent avec leurs wrappers dans `backend/index.ts`, mais **aucun fichier de `app/src` hors `backend/` ne les appelle** — vérifié par grep). `AppState` sert surtout à fournir les **catalogues** chargés au démarrage (`state.session().catalogs()`).

### 2.4 Le pont `window.electronAPI`

`app/src/backend/electronApi.ts` installe `window.electronAPI` (`installElectronApi()`), avec une méthode par fonction de l'ancien process principal Electron. Convention héritée : **une fonctionnalité dont la méthode est absente est masquée** (les composants testent `window.electronAPI?.x`). Exemple : `components/toolAvailability.ts` désactive un bouton ribbon si la capacité hôte manque ; `dialogs/settings/categories.ts` masque les volets `performance`/`folders`.

Dans la démo, `vite.demo.config.ts` remplace `./backend/electronApi.ts` par `app/demo/host.ts`, et `@tauri-apps/api/(core|event)` par `app/demo/nativeCommands.ts` (exécution dans un Worker wasm).

---

## 3. Modèle de données

### 3.1 Fichier design `.tfs`

- **Extension** : `.tfs` (`app/src-tauri/src/session.rs` `DESIGN_EXTENSION`, `host/projects.rs` `DESIGN_EXT`).
- **Sérialisation** : JSON indenté de 2 espaces, clé de version en premier : `"tfs_version"`.
- **Version courante** : `TFS_VERSION = "1.3"` (`crates/tf-design/src/file.rs` et `app/src-tauri/src/host/design_file.rs`). Historique documenté dans `file.rs` :
  - 1.0 : ids de matériaux seulement
  - 1.1 : bloc `materials` (matériaux non intégrés utilisés)
  - 1.2 : constantes mécaniques des matériaux, `stress`, `substrate.diameterMm`
  - 1.3 : `environments` et `env` des lignes de mérite et checks (+ `envEnabled`, `temperatureC` selon `design_file.rs`)
- **Compatibilité** : tout fichier de toute version se lit ; **tout champ non modélisé est conservé et réécrit** (`#[serde(flatten)] other: Extra` sur `Design`, `Substrate`, `Layer`). Les anciens ids de couche numériques sont réécrits en texte (`read_layer_id`).
- **« Migrations »** : pas de migration par numéro de version ; ce sont des **fixups au chargement** dans `app/src-tauri/src/host/design_file.rs` :
  - `validate_design` (champs obligatoires, environnements),
  - `apply_load_fixups` → `drop_wizard_worst_case_sampling` (lignes TMN/RMX ≤ 1.8.2), `stamp_stored_del_rows` (`deltaConvention: "reversed"`), `restore_row_switches`,
  - à l'écriture `serialize_design` → `guard_row_switches` / `guard_check_switches` (lignes d'autres environnements écrites désactivées).
- **Encodage** : `Design::from_bytes` / `parse_design_bytes` acceptent tout encodage (BOM, `encoding_rs`).

### 3.2 Types clés

**Rust — `crates/tf-design/src/design.rs`**

```rust
pub struct Design {            // serde rename_all = "camelCase"
    id, name: Option<String>,
    incident_medium: Option<String>,          // id matériau du milieu incident
    substrate: Substrate,                      // { material, thickness (mm) → thickness_mm }
    exit_medium: Option<String>,
    surface_mode: Option<String>,              // front_only | back_only | both_independent | symmetric
    mf_eval_mode: Option<String>,              // side | total
    front_layers: Vec<Layer>,                  // du milieu incident vers le substrat
    back_layers: Vec<Layer>,                   // du substrat vers le milieu de sortie
    reference_wavelength_nm (JSON "referenceWavelength"),
    notes, materials: Option<Map>,             // définitions des matériaux non intégrés
    catalogs: Option<Arc<Catalogs>>  #[serde(skip)],
    other: Extra  #[serde(flatten)],           // meritOperands, qualifiers, environments, stress, …
}
pub struct Layer { id, material: Option<String>, thickness_nm (JSON "thickness"), locked, other }
```

Unités : couches en nm, substrat en mm, longueurs d'onde en nm (`tf-design/src/lib.rs`).

**TypeScript — `app/src/utils/io/newDesign.ts`** : `SavedLayer`, `NewSavedDesign`, `SavedDesign` (= champs du fichier + `materials`, `meritOperands`, `qualifiers`, + `Record<string, unknown>`), `SavedMeritOperand`, `makeDefaultDesign()` (Air / BK7 1 mm / Air, `front_only`, `side`, λref 550 nm).

**Opérandes / cibles de mérite** : stockés dans le design sous `meritOperands` (JSON).
- Rust : `tf_merit::Operand` et `tf_merit::Kind` (`crates/tf-merit/src/operand.rs`), lus par `Operand::rows_of`. Champs : `type_code`, `lambda_start`, `lambda_end`, `aoi_deg`, `pol`, `target`, `target_end`, `weight`, `comparison` (`le`/`ge`/`eq` → `cmp`), `flag`, `band_points`, `ramp_points`, `ref_id*`, `source`/`detector` (intégrales), `color`/`illuminant`/`observer`, `measured`, `environment_id`, …
- TS : listes de types et fabriques dans `app/src/utils/physics/optimizer/operandModel.ts` (`OPERAND_TYPES`, `OPTICAL_OPERAND_TYPES`, `STRESS_OPERAND_TYPES`, `isStress`, …).

**Spécification (qualificateurs PASS/FAIL)** : sous `qualifiers` dans le design ; évaluée par l'opération `qualifierChecks` (`app/src-tauri/src/analysis/specification.rs`, `tf_merit` module `qualifier`).

**Environnements** (1.3) : liste `environments` ; lignes avec `env` ; côté Rust `automation::evaluate_groups`, `tf_refine::refine_in_environments`, `tf_refine::EnvironmentGroup` ; côté TS `app/src/utils/environments/`.

**Matériaux** : enregistrement catalogue `tf_materials::MaterialRecord` ; fichiers catalogue JSON `*.catalog.json` sous `Materials/<source>/` (`user`, `agf`, `refractiveindex`, `library`, `optilayer` — `host/catalogs.rs`).

### 3.3 Génération des types TS (ts-rs)

- Les structs Rust exposées au front portent `#[derive(TS)] #[ts(export)]` (≈100 occurrences dans `app/src-tauri/src`, plus `tf-stress/src/analysis.rs` sous la feature `ts`, et `tf-design/src/edit.rs` sous `cfg_attr(feature = "ts", …)` — `tf-app` active `tf-design/ts`).
- Sortie : `app/src/backend/types/*.ts` (variable `TS_RS_EXPORT_DIR` définie dans `.cargo/config.toml`).
- Régénération : `npm --prefix app run types` → `app/scripts/types.mjs` lance `cargo test --locked -p tf-app -p tf-stress --features tf-stress/ts --lib export_bindings`.
- Contrôle : `npm --prefix app run types:check` (génère dans `target/types-check` et compare ; échoue si différent — exécuté en CI).
- Remarque : les payloads de `host_analysis_evaluate` sont du **JSON non typé** (`serde_json::Value`) ; seuls les chemins 2 (runs) et les commandes typées ont des types générés.

### 3.4 Dossier de données utilisateur

`app/src-tauri/src/host/paths.rs` : un dossier racine (`Documents\TFStudio` par défaut, modifiable dans Settings ou via `TFSTUDIO_DATA_DIR`) avec 9 sous-dossiers `SUBFOLDERS` : `Projects`, `Materials`, `Coatings`, `MeritFunctions`, `Qualifiers`, `IntegralPresets`, `ReportPresets`, `Branding`, `Preferences`.
- Projets : dossiers de `.tfs` (`host/projects.rs`).
- Presets (`host/presets.rs`) : mérite `.tfsm`, qualificateurs `.tfsq`, revêtements `.tfsc`, intégrales `IntegralPresets/<key>.json`.
- `settings.json` (machine locale) : dossier de `host/portable.rs` (`AppData` à côté de l'exe pour une version portable Windows, sinon dossier de config utilisateur ; surcharge `TFSTUDIO_USER_DATA_DIR`).
- Préférences portables : `window-defaults.json` (`PREFERENCES_FILE`, `PREFERENCES_VERSION = 1`) avec les blocs `analysis`, `quickAccess`, `toolState` (`host/settings.rs`).
- Variables d'environnement utiles : `TFSTUDIO_DATA_DIR`, `TFSTUDIO_USER_DATA_DIR`, `TFSTUDIO_MATERIALS_DIR` (`desktop.rs`), `TFSTUDIO_SEED_DIR` (build).

---

## 4. Catalogue des commandes Tauri et événements

Toutes sont enregistrées dans `app/src-tauri/src/desktop.rs` (`tauri::generate_handler![…]`). Une commande non listée là n'est pas appelable.

### 4.1 Design / matériaux / calcul typé (`commands/design.rs`, `materials.rs`, `optics.rs`, `merit.rs`, `refine.rs`)

| Commande | Fichier | Rôle | Wrapper front |
|---|---|---|---|
| `startup_state` | `commands/design.rs` | design ouvert au démarrage ou erreur | `startupState()` |
| `new_design`, `open_design`, `open_design_dialog`, `save_design`, `save_design_as`, `edit_design` | `commands/design.rs` | design de la session Rust (tf-design) | `newDesign()`, `openDesignDialog()`, `saveDesign()`, `saveDesignAs()`, `editDesign()` — **non utilisés par l'UI actuelle** |
| `list_materials` | `commands/design.rs` | bibliothèque des sélecteurs | `listMaterials()` (non utilisé hors backend) |
| `material_curves` | `commands/materials.rs` | n,k d'un matériau | `materialCurves()` (non utilisé hors backend) |
| `optical_spectrum`, `delay_spectrum`, `electric_field`, `color_report`, `admittance_diagram`, `ellipsometry` | `commands/optics.rs` | calculs typés sur le design de session | wrappers dans `backend/index.ts` (les fenêtres utilisent plutôt `host_analysis_evaluate`) |
| `merit_values` | `commands/merit.rs` | valeurs des lignes, MF, OMF | `meritValues()` (utilisé par `utils/benchmark/optimizerBenchmark.ts`) |
| `refine_design` | `commands/refine.rs` | raffinement synchrone | — |

### 4.2 Exécutions longues (événements)

| Commande | Fichier | Événement | Wrapper |
|---|---|---|---|
| `start_refinement`, `stop_refinement` | `commands/refinement.rs` → `refinement_run.rs` | `refinement` | `startRefinement`, `stopRefinement`, `onRefinement` |
| `needle_synthesis`, `gradual_evolution` (synchrones) | `commands/synthesis.rs` | — | `needleSynthesis`, `gradualEvolution` |
| `start_needle`, `start_gradual`, `start_structural`, `start_deep`, `stop_synthesis` | `commands/synthesis.rs` → `synthesis_run.rs`, `gradual_run.rs`, `structural_run.rs`, `deep_run.rs` | `synthesis` | `startNeedle`, `startGradual`, `startStructural`, `startDeep`, `stopSynthesis`, `onSynthesis` |
| `start_characterization`, `stop_characterization` | `commands/characterization.rs` → `nk_run.rs` | `characterization` | `startCharacterization`, … |
| `start_benchmark`, `stop_benchmark` | `commands/benchmark.rs` → `benchmark_run.rs` | `benchmark` | `startBenchmark`, … |

### 4.3 Analyses par nom

| Commande | Rôle |
|---|---|
| `host_analysis_evaluate(operation, payload)` | `commands/host.rs` → `analysis::evaluate`. Opérations (cf. `analysis.rs`) : `meritDisplay`, `meritPair`, `meritTimeline`, `opticalSpectra`, `bandMeasurements`, `statusMonitors`, `admittanceLoci`, `antireflectionLimit`, `tiltedAdmittances`, `colorReports`, `designCurves`, `ellipsometrySweeps`, `fieldProfiles`, `gdGddSpectra`, `materialDispersion`, `qualifierChecks`, `entryMetrics`, `monitorWorksheet`, `turningSensitivity`, `autoChipLambdas`, `processSteps`, `processLive`, `integralValues`, `layerSensitivity`, `needleProfile`, `needleStart`, `pulseAnalysis(Run/Stop)`, `plotPoints(Run/Progress/Stop)`, `stressAnalysis`, `monteCarloRun/Progress/Stop`, `trialCurve`, `monteCarloView`, `monteCarloTrialView`, `monteCarloTrialDesign`, `filterSetup`, `filterPrototype`, `filterCurve`, `filterBuild`, `filterSearchRun/Progress/Stop`, `edgeSearchRun/Progress/Stop`, `monitoringRun/Progress/Stop`, `monitoringPlan`, `monitoringPreview`. Les opérations `specification` et `plotCurves` sont composées côté front (`useAnalysisEvaluation.ts`). |

### 4.4 Hôte : fichiers, projets, catalogues, presets (`commands/host.rs`, `presets.rs`, `process_files.rs`, `chart_export.rs`, `report_export.rs`)

- **Projets / designs** : `host_load_folders`, `host_save_design`, `host_take_pending_open_files`, `host_open_tfs_path`, `host_import_tfs`, `host_delete_item`, `host_rename_item`, `host_move_item`, `host_create_folder`, `host_rename_folder`, `host_delete_folder`, `host_show_in_folder`.
- **Import de designs tiers** : `host_import_design_files` (dialogue `.tfd/.dds/.dsg`), `host_pick_macleod_database`.
- **Matériaux / catalogues** : `host_load_catalogs`, `host_save_catalog`, `host_record_agf_source`, `host_delete_catalog`, `host_catalogs_dir`, `host_scan_agf_dir`, `host_import_catalog_agf`, `host_import_material_files`.
- **refractiveindex.info** : `host_rii_fetch_yaml`, `host_rii_read_local`, `host_rii_write_local`, `host_rii_status`, `host_rii_update` (événement `rii:update-progress`).
- **Dossiers utilisateur** : `host_list_user_paths`, `host_take_data_folder_notices`, `host_choose_user_path`, `host_set_user_path`, `host_reset_user_path`, `host_reveal_user_path`.
- **Settings / préférences** : `host_load_settings`, `host_save_settings`, `host_load_preferences`, `host_save_preferences_block`, `host_import_vscode_theme`.
- **Presets** : `host_preset_list/load/save/delete` (paramètre `storeName` : `meritFunctions`, `qualifiers`, `coatings`), `host_report_list_presets/load_preset/save_preset/delete_preset`, `host_report_load_branding/save_branding`, `host_integrals_load_all/save/delete`.
- **Échanges de fichiers** : `host_spectrum_pick_file`, `host_spectrum_save_file`, `host_zemax_pick_coating_file`, `host_zemax_save_coating_file`, `host_codev_pick_coating_file`, `host_codev_save_coating_file`, `host_coating_pack` (JSON), `host_pick_process_dir`, `host_save_process_files`, `host_save_chart_picture` (PNG), `host_save_report_html`, `host_export_report_pdf`, `host_load_report_logo`.
- **Divers** : `app_info`, `host_window_ready`, `host_set_window_background`, `host_open_external` (http/https/mailto uniquement), `host_open_help`, `host_check_for_updates`, `host_toggle_devtools`.
- **Fenêtres natives** : `host_float_claim`, `host_float_control`, `host_float_move` (`float_windows.rs`), `host_drag_ghost_show/move/hide` (`drag_ghost.rs`).
- **Live link** : `live_listen`, `live_interactive`, `live_terminate`, `live_answer`, `live_reply` (`live_link/desktop.rs`).
- **Script Console** : `script_console_run`, `script_console_stop`, `script_console_find_python`, `script_console_open`, `script_console_save`, `script_console_choose_python` (`script_console.rs`, `script_console/files.rs`).

### 4.5 Événements émis par Rust

| Événement | Émetteur | Écouteur front |
|---|---|---|
| `refinement` | `refinement_run.rs` | `onRefinement` (`backend/index.ts`) |
| `synthesis` | `synthesis_run.rs` (+ runs gradual/structural/deep) | `onSynthesis` |
| `characterization` | `nk_run.rs` | `onCharacterization` |
| `benchmark` | `benchmark_run.rs` | `onBenchmark` |
| `open-file` | `commands/host.rs` | `electronApi.onOpenFile` |
| `rii:update-progress` | `commands/host.rs` | `electronApi.onRiiUpdateProgress` |
| `float-window` (`emit_to` main) | `float_windows.rs` | `onFloatEvent` (`electronApi.ts`) |
| `live-request`, `live-state` (`emit_to`) | `live_link/desktop/peer.rs`, `live_link/desktop.rs` | `backend/liveLink.ts`, `components/live/LiveBridgeHost.ts` |
| `script-console-output` (`emit_to`) | `script_console.rs` | `backend/scriptConsole.ts` |

Permissions Tauri : `app/src-tauri/capabilities/default.json` (fenêtre `main` : `core:default`, minimiser/maximiser/fermer/drag, `dialog:default`). CSP : `null` dans `tauri.conf.json`.

---

## 5. Front : état, fenêtres, ribbon, i18n, paramètres, thèmes

### 5.1 État global

| Élément | Fichier | Contenu |
|---|---|---|
| `useDesignStore` | `app/src/hooks/useDesignStore.ts` | tous les designs ouverts, design actif, designs « sales », piles undo/redo par design ; session miroir en localStorage (`utils/io/appSession.ts`) — **n'écrit jamais de `.tfs`** |
| `DesignProvider` / `useDesign()` | `app/src/state/DesignContext.ts` | contexte lu/écrit par toutes les fenêtres (design actif, `setDesign`, checkpoints, historique) |
| `useProjectTree` | `app/src/hooks/useProjectTree.ts` (+ `useProjectPersistence`, `useFolderActions`, `useDesignActions`, `useDesignImport`) | arbre de projets, sauvegarde disque via `host_save_design` |
| `useWorkspaceLayout` | `app/src/hooks/useWorkspaceLayout.ts` | ouverture d'outils (`openTool`), presets de layout |
| `AnalysisSettingsProvider` | `app/src/state/AnalysisSettingsContext.ts` | défauts d'affichage des fenêtres d'analyse (`useAnalysisDefaults(windowId)`) |
| `refreshAll` | `app/src/state/refreshAll.ts` | relecture des projets + catalogues sans redémarrer |
| Session de fenêtre | `app/src/components/windows/windowSession.ts` (`createWindowSession`) | état de contrôles d'une fenêtre survivant aux remontages, un slot par copie ouverte |
| `toolState` | `app/src/utils/misc/toolState.ts` | état par outil persistant (bloc `toolState` des préférences) |
| `useAppSettings` | `app/src/hooks/useAppSettings.ts` | thème, langue, ribbon, update check, live bridge, python, quick access, défauts d'analyse |

### 5.2 Fenêtres et docking

- **Registre unique** : `app/src/components/docking/windowRegistry.ts` → `WINDOW_REGISTRY` (`id → { component, title, label, help, theme, dialog, createDesign, requiresDesign, requiresResolvedMaterials, background }`). Les tables `TOOL_CONFIGS`, `TOOL_LABELS`, `helpAnchorFor`, `runsInBackground`, `windowTitle` en dérivent.
- Rendu : `components/docking/DockingLayout.ts`, `ToolContent.ts`, `TabGroup.ts`, `SplitPane.ts`, `useDockTree.ts`, `treeUtils.ts`.
- Fenêtres détachées : `FloatWindows.ts`, `PopoutWindow.ts`, `useFloatWindows.ts` + Rust `float_windows.rs` (fenêtres webview natives).
- Layouts prédéfinis : `layoutPresets.ts` (`filter-design`, `full-analysis`, `synthesis`) ; sauvegarde : `layoutStorage.ts` (clé localStorage `tfstudio-saved-layout`).
- Fenêtres modales (pas dans le dock) : `filter-design`, `stack-formula`, `edge-filter`, `bbm-simulator`, `mono-simulator` → `hooks/useAppDialogs.ts` + `components/AppModals.ts`.

### 5.3 Ribbon, menus, raccourcis

- `app/src/components/Toolbar.ts` : `RIBBON_TABS = ['setup','analysis','optimization','production','help']`, `makeTabs(t, environment)` (groupes et boutons), `TOOL_GROUP` (famille/couleur), `appMenuItems` (menu logo), `RibbonBtn`.
- Icônes : `app/src/components/ribbonIcons.ts` (une entrée SVG par id, `toolIcon(id, …)`) ; test `ribbonIcons.test.ts` exige une icône pour chaque commande du ribbon.
- Disponibilité : `components/toolAvailability.ts` (`isToolAvailable`) — un bouton est désactivé si son id n'a ni `component` dans le registre, ni commande shell, ni capacité hôte.
- Routage : `app/src/hooks/useAppCommands.ts` (`handleMenuAction`, `handleToolAction` ; tout id inconnu = `workspace.openTool(id)`), raccourcis via `utils/misc/appShortcuts.ts`.
- Barre d'accès rapide : `components/QuickAccessBar.tsx`, `TitleBar.ts`. Mise en page du ribbon : `ribbonLayout.ts` (+ `utils/theme/appearance.ts`).

### 5.4 Internationalisation

- Fichiers : `app/src/constants/locales/en.ts` (référence, ~6000 lignes), `ru.ts`, `zh.ts`, `it.ts` ; registre `index.ts` (`availableLocales`, `draftLocales` = de, fr, es, pt, ja, ko non livrées, `getLocale`, `getCurrentLocale`, `setCurrentLocale`, `subscribeLocale`).
- Une clé absente d'une langue est servie en anglais (`mergeWithEnglish`) ; une branche dont la forme diffère de l'anglais est ignorée (`nodeShape`).
- Les composants reçoivent `t` (objet de chaînes) en prop ; ex. `t.toolbar.buttons[id]`, `t.toolbar.tooltips[id]`, `t.windowTitles[id]`, `t.settings…`.
- Éditeur tabulaire : `npm --prefix tools/locale-editor ci` puis `npm --prefix tools/locale-editor start` (CONTRIBUTING.md).
- **[Incertain]** Le commentaire de `index.ts` mentionne `npm run i18n:scan` et un « completeness test » : ce script n'existe pas dans `app/package.json` et aucun test de complétude n'a été trouvé dans `app/src` ; la vérification se fait via `tools/locale-editor`.
- Docs utilisateur : anglais + chinois (`docs-site/src/content/docs/` et `…/zh`) ; CONTRIBUTING demande de mettre à jour les deux.

### 5.5 Paramètres persistants

- `settings.json` : lu/écrit par `app/src/utils/io/settingsFile.ts` (`readAppSettings`, `createSettingsWriter`) via `host_load_settings`/`host_save_settings` ; côté Rust `host/settings.rs` (`save_settings` **ne remplace que les champs envoyés**, les clés inconnues sont conservées). Champs connus : `customThemes`, `theme`, `locale`, `ribbonStyle`, `ribbonLayout`, `updateCheckEnabled`, `liveBridge`, `pythonPath`, `skippedVersion`, `windowBackground`.
- Préférences (`window-defaults.json`) : blocs `analysis` (`saveAnalysisSettings`), `quickAccess`, `toolState` via `host_save_preferences_block`.
- Dialogue Préférences : `app/src/components/dialogs/settings/` (`SettingsModal.ts`, volets `AppearancePane`, `QuickAccessPane`, `LanguagePane`, `PerformancePane`, `analysis/AnalysisPane.ts`, `FoldersPane`, `AutomationPane`) ; ordre dans `categories.ts` (`CATEGORY_IDS`).
- Défauts des fenêtres d'analyse : `app/src/constants/analysisDefaults.ts` (`ANALYSIS_DEFAULTS`, `sessionDefaults`, `registryKeys`) ; résolution/sanitisation `app/src/utils/analysisSettings.ts`. **Le volet Settings > Analysis se génère depuis ce registre.**

### 5.6 Thèmes

- `app/src/constants/colorPalettes.ts` : palettes = quelques jetons « seed » (bg, panel, text, accent…) dérivés par `normalizePalette()` ; `getPalette`, `registerCustomThemes`.
- Import de thème VS Code : `utils/theme/vscodeTheme.ts` + commande `host_import_vscode_theme`.
- `utils/theme/appearance.ts` : thème initial (cache), variables CSS (`applyPaletteVariables`), styles de ribbon (`colorful`, `minimalist`, `multicolor`) et layouts de ribbon.
- Les composants reçoivent la palette `c` en prop.

---

## 6. Fonctionnalités métier

Format : **Front** / **IPC** / **Rust** / **Points d'entrée**.

### 6.1 Édition de design

- Front : `components/windows/design/designEditor/` (`DesignEditor.ts`, `LayerList.ts`, `LayerRow.ts`, `layerActions.ts`, `layerTools.ts`, `StackDiagram.ts`, `ConeAngleControl.ts`, `EnvironmentRow.ts`), opérations de couches `utils/physics/optimizer/layerOps.ts`, formule d'empilement `components/windows/design/stackFormula/` (dialogue), environnements `components/windows/design/environments/`, historique `components/windows/edit/HistoryWindow.ts` (opération `meritTimeline`).
- IPC : aucune pour l'édition (état TS) ; sauvegarde par `host_save_design`.
- Rust : `host/projects.rs`, `host/design_file.rs` ; `tf-design` (`edit.rs`, `layer_ops.rs` : `cleanup_layers`, `mirror_layers`) utilisé par l'automatisation.
- Modes de surface : `surfaceMode` = `front_only | back_only | both_independent | symmetric` ; barre `components/SurfaceModeBar.ts`.

### 6.2 Matériaux et catalogues n,k

- Front : `components/windows/design/materialEditor/` (`MaterialEditor.ts`, `RIIBrowser.ts`, `fitPanel.ts`, `nkTable.ts`, `mechanicalTab.ts`, `materialImportDialog.ts`), `utils/materials/` (`catalogManager.ts`, `catalogStartup.ts`, `dispersionFormulas.ts`, `dispersionFits.ts`, `agfParser.ts`, `tfcalcParser.ts`, `macleodParser.ts`, `optilayerParser.ts`, `riiDatabase.ts`, `designMaterials.ts`, `materialExtrapolation.ts`, `mechanical.ts`), notices `components/materials/`.
- IPC : `host_load_catalogs`, `host_save_catalog`, `host_import_catalog_agf`, `host_import_material_files`, `host_rii_*`, opération `materialDispersion`.
- Rust : `tf-materials` (`formula.rs`, `formula_series.rs`, `material.rs`, `model.rs`, `catalog.rs`, `library.rs`, `fit.rs`, `interpolation.rs`), `host/catalogs.rs`, `host/rii.rs`, `host/seed.rs` (catalogues et miroir refractiveindex.info embarqués).
- **Attention** : les formules de dispersion existent **en double** : Rust `crates/tf-materials/src/formula.rs` (+ série de Taylor `formula_series.rs`) et TS `app/src/utils/materials/dispersionFormulas.ts` (utilisé par l'éditeur de matériaux pour l'affichage/la saisie). Numérotation identique (1–13, 101–106, 201–209).
- Conventions : n+ik avec k ≥ 0, formule en µm, reste du programme en nm ; pas de valeur de repli si n n'est pas réel positif (NaN / `None`).

### 6.3 Calcul spectral (R/T/A, phase, GD/GDD, champ, admittance, ellipsométrie)

- Front : `components/windows/analysis/opticalEvaluation/` (`opticalSpectra`, `bandMeasurements`), `wavelengthAngleMap/`, `gdGddEvaluation/` (`gdGddSpectra`), `pulseAnalysis/` (`pulseAnalysis`), `eFieldEvaluation/` (`fieldProfiles`), `admittanceDiagram/` (`admittanceLoci`), `ellipsometryEvaluation/` (`ellipsometrySweeps`), `refractiveIndexProfiler/`, `layerThicknesses/`, `integralValues/` (`opticalSpectra` + `integralValues`), `antireflectionLimit/`, `tiltedAdmittances/`, `plotEngine/` (`plotCurves` → `plotPoints`), moniteur spectral `components/SpectralMonitor.ts` (`statusMonitors`).
- Rust : `app/src-tauri/src/analysis.rs` (`optical_spectra`, …) + `analysis/{gd_gdd,field,admittance,ellipsometry,pulse,integral_values,plot_points,curves,band_measurements}.rs` ; crate `tf-optics` (`spectrum`, `PhaseEvaluator`, `delay_spectrum`, `field`, `admittance`, `ellipsometry`, `cone`, `pulse`) sur `tmmcore`.
- Mode d'évaluation face/total : `tf_optics::EvalMode`, `resolve_eval_mode` ; TS `utils/physics/evalMode.ts`.

### 6.4 Couleur

- Front : `components/windows/analysis/colorEvaluation/` (opération `colorReports`), `utils/physics/colorimetry/` ; aspect visuel `features/coatingAppearance/` (lazy, opération `opticalSpectra`, route automation `renderAppearance`).
- Rust : `analysis/color.rs`, `color_view.rs`, crate `tf-color` (`color_report`, `ciede2000`, CCT/Duv, `xyz_to_srgb`). Opérandes `RCOL`/`TCOL` (`tf-merit/src/color_rows.rs`, `COLOR_QUANTITIES`).

### 6.5 Cibles et fonction de mérite

- Front : `components/windows/optimization/meritFunctionEditor/` (`MeritFunctionEditor.ts`, `mfTable/MFTable.ts`, `mfTable/OperandTypePicker.ts`, `mfTable/operandViewModel.ts`, `DMFWizard.ts`, `ColorTargetEditor.ts`, `presetOperands.ts`, `useMeritPresets.ts`), modèle `utils/physics/optimizer/operandModel.ts`, valeurs affichées `components/windows/optimization/useMeritValues.ts` (opération `meritDisplay`), spécification `components/windows/design/specification/` (opération composée `specification` → `qualifierChecks`).
- Rust : `tf-merit` (`operand.rs` = parsing des codes, `evaluate.rs`, `merit.rs` = MF/OMF, `jacobian.rs`, `residual.rs`, `qualifier.rs`, `monitor.rs`), `merit_view.rs`, `analysis.rs` (`merit_display`, `merit_pair`, `merit_timeline`), `automation/scoring/merit.rs` (défauts des lignes pour l'API).
- Codes d'opérandes (doc de `crates/tf-merit/src/lib.rs`) : `T R A` (+ anciens `TS…AP`), `TAV RAV AAV`, `TIW RIW AIW`, `TGT RGT AGT`, `MCURVE PPEF`, `TMN…AMX`, `MXWT…MNWA`, `PR PT DPR DPT`, `GD GDD TOD` (+ `T`), `GDFLAT…TODTFLAT`, `PSI DEL TANPSI COSDEL`, `RCOL TCOL`, `EFMX`, `TDB TDBMN TDBMX RDBMX ODMN`, `TT MNT MXT`, `STR`, `OPGT…PROD` (math), `CONS BLNK DMFS`.

### 6.6 Raffinement

- Front : `components/windows/optimization/refinement/`, `utils/refinement/runRefinement.ts`, `utils/optimizers/`.
- IPC : `start_refinement`/`stop_refinement`, événement `refinement` ; `refine_design` (synchrone, non utilisé par l'UI **[Incertain]**).
- Rust : `commands/refinement.rs`, `refinement_run.rs` (`RunRegistry` géré dans `desktop.rs`), `refine_view.rs` ; crate `tf-refine` (`Method` : `dls`, `newton`, `trust-region`, `newton-cg`, `sqp`, `cg`, `de`, `sa` — `method.rs`), `engine.rs`, `bounds.rs`, `stopping.rs`.
- Raccourci F5 réservé : `window_shortcuts.rs::reserve_refinement_f5`.
- Variateur (curseurs d'épaisseur en direct) : `components/windows/optimization/variator/` (opération `opticalSpectra`). Nettoyeur de design : `components/windows/optimization/designCleaner/`.

### 6.7 Synthèse (needle, gradual evolution, structural, deep)

- Front : `components/windows/optimization/needleVariation/` (needle auto), `needleManual/` (opérations `needleProfile`, `needleStart`, `meritPair`), `gradualEvolution/`, `structuralOptimizer/`, `deepSynthesis/` (expérimental, menu logo), `synthesisShared/` ; runners `utils/needle/runNeedle.ts`, `utils/gradualEvolution/runGradualEvolution.ts`, `utils/structural/runStructural.ts`, `utils/synthesis/`.
- IPC : `start_needle`, `start_gradual`, `start_structural`, `start_deep`, `stop_synthesis`, événement `synthesis`.
- Rust : `commands/synthesis.rs`, `synthesis_run.rs`, `gradual_run.rs`, `structural_run.rs`, `deep_run.rs`, `synthesis_view.rs`, `gradual_view.rs` ; crate `tf-synth` (`needle.rs`, `ge.rs`, `structural.rs`, `deep/`, `scan.rs`, `smart_seed.rs`) ; needle slopes dans `tf-merit` (`needle_scan.rs`) et `tf-optics` (`needle.rs`).
- Assistant filtres WDM : `components/windows/optimization/filterDesignWizard/` (opérations `filter*`) → `analysis/filter.rs` → `tf-filter`. Filtre passe-bord : `components/windows/design/edgeFilter/` (opérations `edgeSearch*`) → `analysis/edge.rs` → `automation/edge_filter`.
- Benchmark (dev) : `components/windows/optimization/optimizerBenchmark/` → `start_benchmark`.

### 6.8 Monte-Carlo, tolérances, sensibilités

- Front : `components/windows/analysis/errorAnalysis/` (Monte-Carlo : `monteCarloRun/Progress/Stop`, `trialCurve`, `monteCarloView`, `monteCarloTrialView`, `monteCarloTrialDesign`), `layerSensitivity/` (`layerSensitivity`), `systematicDeviations/`, `inhomogeneities/`, `roughnessScattering/` (ces trois via `opticalSpectra` sur designs dérivés), `turningSensitivity/` (`turningSensitivity`).
- Rust : `analysis/monte_carlo.rs`, `analysis/trial_design.rs`, `analysis/layer_sensitivity.rs` ; crate `tf-montecarlo` (`run`, `sampling.rs` : gaussienne, uniforme, gaussienne tronquée à 3σ ; yield + `wilson_interval`) ; `automation/tolerancing`.

### 6.9 Monitoring de dépôt

- Front : `components/windows/simulation/monitoring/MonitoringDialog.ts` (ouvert par `bbm-simulator` et `mono-simulator` via `AppModals.ts`), `components/windows/simulation/monitorWorksheet/` (`monitorWorksheet`, `autoChipLambdas`), `components/windows/dataExchange/processSimulator/` (Process Exporter : `processSteps`, `processLive`, export `.res`), `utils/monitoring/`, `utils/io/processFileExport.ts`, `utils/io/processRunSteps.ts`.
- IPC : `host_analysis_evaluate` (`monitoringRun/Plan/Preview/Progress/Stop`, `monitorWorksheet`, `turningSensitivity`, `processSteps`…), `host_pick_process_dir`, `host_save_process_files`.
- Rust : `analysis/monitor.rs`, `analysis/monitor_simulation.rs` ; crate `tf-monitor` (`chip.rs`, `signal.rs`, `worksheet.rs`, `deposition.rs`, `simulation/`, `turning_sensitivity.rs`).

### 6.10 Contraintes mécaniques

- Front : `components/windows/analysis/stressAnalysis/` (`useStressAnalysis.ts` → opération `stressAnalysis`), `utils/physics/stress/`, onglet mécanique de l'éditeur de matériaux (`mechanicalTab.ts`, `utils/materials/mechanical.ts`), opérande `STR`.
- Rust : `analysis/stress.rs` (≈20 lignes : bon exemple minimal), crate `tf-stress` (`analysis.rs`, `bending.rs`, `energy.rs`, `film.rs`), opérande `Kind::Stress` dans `tf-merit` (`stress_rows.rs`). Unités SI, tension positive.

### 6.11 Mesures et caractérisation

- Front : `components/windows/dataExchange/spectrumExchange/` (spectres mesurés), `measuredEllipsometry/`, `batchMeasurements/`, `nkCharacterization/`, `curveEditor/` (`designCurves`), `utils/io/spectrumTable/`, `utils/io/jcampDx.ts`.
- Rust : `nk_run.rs` + `tf-nk` ; `automation/measured*`, `automation/measurement_readers`, `automation/batch_measurements`.

### 6.12 Imports / exports (formats supportés)

| Domaine | Formats | Fichiers |
|---|---|---|
| Design natif | `.tfs` (JSON) | `host/design_file.rs`, `host/projects.rs`, dialogue `commands/host.rs` (filtre « TFStudio Design ») |
| Designs tiers (import) | TFCalc `.tfd`, Essential Macleod `.dds` (+ base `.tfx`), OptiLayer `.dsg` (+ `.olproj`, `.lm`, `.sub`) | `utils/io/designImport/` (`designFileImport.ts` : `DESIGN_FILE_EXTENSIONS`, `programForExtension`, `tfcalcDesign.ts`, `macleodDesign.ts`, `optilayerDesign.ts`, `buildDesign.ts`), `host/design_import.rs` (`read_design_files`), dialogue `components/dialogs/designImport/DesignImportDialog.ts` |
| Matériaux | Zemax `.agf`, TFCalc `.mat`, Macleod `.tfx/.mtx`, OptiLayer `.lm/.sub`, refractiveindex.info YAML | `utils/materials/*Parser.ts`, `riiDatabase.ts`, `materialFileImport.ts`, `commands/host.rs` (`host_import_catalog_agf`, `host_import_material_files`) |
| Revêtements pour logiciels optiques | Zemax `COATING.DAT` (`.dat`), CODE V `.seq`/`.mul` | `utils/io/zemaxCoating/`, `utils/io/codevCoating/`, fenêtres `dataExchange/zemaxCoatings`, `codevCoatings` |
| Spectres mesurés | lecture csv, txt, asc, prn, dx/jdx (JCAMP-DX), dat, tsv ; écriture CSV, JCAMP-DX, txt | `utils/io/spectrumTable/`, `utils/io/jcampDx.ts`, `commands/presets.rs` |
| Process (monitoring) | fichiers `.res` ASCII CRLF (un par étape) | `utils/io/processFileExport.ts` |
| Rapports | HTML, PDF, images PNG des graphiques | `components/windows/information/report/`, `utils/report/`, `commands/report_export.rs`, `commands/chart_export.rs` |
| Bibliothèque de revêtements | JSON (`host_coating_pack`), presets `.tfsc` | `components/windows/design/coatingLibrary/`, `utils/coatingLibrary/` |

### 6.13 Automatisation : API, MCP, Script Console, Interactive

- **API headless** : exécutable lancé avec `--api [--data <dossier>] [--live]` → `automation/server.rs::start_if_requested` ; protocole JSON lignes sur stdio, message `hello` (`protocol: 1`, liste `calls`). Routes : `automation/routes.rs` `CALLS` (≈83 appels : `openDesign`, `saveDesign`, `newDesign`, `insertLayer`, `stackFromFormula`, `spectrum`, `color`, `setMerit`, `merit`, `refine`, `synthesize`, `monteCarlo`, `estimateYield`, `monitorWorksheet`, `edgeFilter`, `readZemaxCoating`, `characterizeFilm`, …). Client Python exemple : `tools/api_stdio.py`. Doc : `docs-site/src/content/docs/automation/api-reference.md`, `python.md`.
- **MCP** : `--mcp` → `mcp.rs::start_if_requested` (JSON-RPC stdio) ; catalogue d'outils `mcp/schema.rs` chargeant `mcp/legacy.json` (instantané régénéré par `node tools/snapshot-mcp.mjs <checkout-js>` à partir d'un commit épinglé de l'app JS), `mcp/standalone-optics.json`, `mcp/appearance.json` ; tâches `mcp/jobs.rs`. Skill pour agents : `skills/coating-design/SKILL.md`. Doc : `docs-site/src/content/docs/automation/ai-agents.md`.
- **Script Console** : fenêtre `components/windows/optimization/scriptConsole/`, Rust `script_console.rs` (session d'automatisation privée), runtimes `app/src-tauri/script-runtime/source/{javascript,python}`.
- **Interactive (live link)** : `components/live/LiveBridgeHost.ts`, `backend/liveLink.ts`, Rust `live_link/` ; permet à `--api --live`/`--mcp --live` d'agir sur l'app ouverte.

### 6.14 Mise à jour

- `host_check_for_updates` → `host/updates.rs::check` : interroge `https://api.github.com/repos/aai2k/TFStudio/releases/latest` et compare à la version courante.
- Front : `components/ui/UpdateContext.ts`, `useUpdateCheck.ts`, `UpdateNotification.ts`, `UpdateBadge.ts`, `utils/updateCheck.ts` ; désactivable (`updateCheckEnabled`), version ignorée (`skippedVersion`).
- Pas de plugin `tauri-plugin-updater` dans `app/src-tauri/Cargo.toml` : la mise à jour est une **notification** (pas d'installation automatique) **[Incertain sur le détail UI : ouverture de la page de release]**.

### 6.15 Autres

Rapport (`report-gen`), bibliothèque de revêtements (`coating-library`, opération `entryMetrics`), aide (`host_open_help`, manuel hors ligne `host/manual.rs`, slugs = `help` du registre → pages `docs-site/src/content/docs/<slug>.md`), visite guidée/tutoriels (`components/GuidedTour.ts`, `TutorialPlayer.ts`, `hooks/useWelcomeAndTutorials.ts`), jeux cachés (`games`).

---

## 7. Recettes « Comment faire »

### 7.1 Ajouter un nouvel opérande / type de cible de mérite

Exemple de référence : l'opérande **`STR`** (force de contrainte des films, N/m), ajouté récemment et présent dans toutes les couches.

1. **Rust – parsing** : `crates/tf-merit/src/operand.rs`, `impl Kind { pub fn of(type_code) }` → ajouter `"MONCODE" => Kind::…` (ajouter une variante à `enum Kind` si nécessaire). Voir `"STR" => Kind::Stress` (l. ~288) et la règle des lignes « non optiques » (l. ~297).
2. **Rust – valeur** : `crates/tf-merit/src/evaluate.rs` (match sur `Kind`, cf. `Kind::TotalThickness`/`Kind::Stress` l. ~143).
3. **Rust – résidu / comparaison** : `crates/tf-merit/src/merit.rs` (cf. `Kind::TotalThickness | Kind::Stress => match op.comparison`).
4. **Rust – dérivées** : `crates/tf-merit/src/jacobian.rs` (cf. l. ~223, ~291, ~306) — sinon le raffinement par gradient sera faux. Vérifier aussi `needle_scan.rs` (exclusions) et `monitor.rs` (`Reads::Fact` pour le moniteur spectral).
5. **Rust – API** : `app/src-tauri/src/automation/scoring/merit.rs` (valeurs par défaut de la ligne, cf. `"STR"` l. ~151, ~183, ~263).
6. **Doc crate** : tableau des lignes dans `crates/tf-merit/src/lib.rs`.
7. **TS – modèle** : `app/src/utils/physics/optimizer/operandModel.ts` : liste de types (cf. `STRESS_OPERAND_TYPES`), inclusion dans `OPERAND_TYPES`, prédicat (cf. `isStress`), cible par défaut si besoin.
8. **TS – vue** : couleur de ligne `components/windows/optimization/meritFunctionEditor/mfTable/operandViewModel.ts` ; moniteur `utils/physics/statusMonitorEvaluation.ts` et `components/SpectralMonitor.ts` si pertinent ; scope éventuel (cf. `components/windows/optimization/stressOperandScope.ts`).
9. **i18n** : dans `en.ts` (et `ru`, `zh`, `it`) : libellé du sélecteur (cf. `STR: { label: 'STR: Film stress force Σσd (N/m)', group: 'thick' }` l. ~2727), libellé court (l. ~1914), comparaisons (l. ~2781).
10. **Tests** : test unitaire dans `crates/tf-merit/src/evaluate.rs` (cf. `"type": "STR"` l. ~553) et/ou `crates/tf-merit/tests/` ; citer la source de la formule (CONTRIBUTING).
11. **MCP** : si l'outil `setMerit` doit documenter le code, le schéma vient de `mcp/legacy.json` **[Incertain : procédure de mise à jour hors snapshot non documentée]**.

### 7.2 Ajouter un modèle (formule) de dispersion matériau

1. `crates/tf-materials/src/formula.rs` : variante dans `enum Formula` (avec commentaire de la formule), numéro dans `Formula::from_number` (respecter les plages : 1–13 AGF, 101+ séries/OptiLayer, 200+N refractiveindex.info), calcul dans `Formula::index` (λ en µm, renvoyer `None` si n non réel positif ; utiliser `at`, `pole_term`, `resonance_term`).
2. `crates/tf-materials/src/formula_series.rs` : version en série de Taylor (dérivées exactes utilisées par GD/GDD/TOD — cf. `Conrady =>` l. ~146).
3. TS : `app/src/utils/materials/dispersionFormulas.ts` (fonction + table de dispatch par numéro, cf. `104: olHartmann` l. ~369, et métadonnées d'affichage l. ~559).
4. Parseur concerné si la formule vient d'un format tiers (`agfParser.ts`, `optilayerParser.ts`, `riiDatabase/formulas.ts`…).
5. Tests : `crates/tf-materials/tests/` (fixtures dans `tests/data`).

Un modèle « composite » (mélange, scatter, fit) passe plutôt par `crates/tf-materials/src/model.rs` (`ModelPart`).

### 7.3 Ajouter un calcul côté Rust et son appel front

**Voie recommandée (analyse par nom, fonctionne aussi dans la démo wasm)** — modèle : `stressAnalysis`.

1. Créer `app/src-tauri/src/analysis/mon_calcul.rs` :
   ```rust
   pub(super) fn run(payload: Value, catalogs: Option<Arc<Catalogs>>) -> Result<Value, String> {
       let raw = payload.get("design").ok_or("The payload has no design.")?;
       let mut design = Design::from_json(&raw.to_string()).map_err(|e| e.to_string())?;
       design.catalogs = catalogs;
       /* appel crate tf-* */  
   }
   ```
   (copie de `analysis/stress.rs`).
2. Déclarer `mod mon_calcul;` et ajouter `"monCalcul" => mon_calcul::run(payload, catalogs),` dans le `match` de `analysis::evaluate` (`app/src-tauri/src/analysis.rs`).
3. Si le calcul est long : l'ajouter à la liste `spawn_blocking` de `host_analysis_evaluate` (`commands/host.rs`) et suivre le motif `monCalculRun` / `monCalculProgress` / `monCalculStop` (cf. `analysis/progress.rs`, `useAnalysisJob.ts`).
4. Front : `const r = useAnalysisEvaluation<MonType>(enabled, 'monCalcul', payload)` (cf. `components/windows/analysis/stressAnalysis/useStressAnalysis.ts`). Le design est automatiquement rendu « portable » (matériaux embarqués).
5. Dans la démo, `browser.rs::analyze` appelle le même `evaluate` avec `catalogs = None` : rien à ajouter, à condition que le design embarque ses matériaux.

**Voie « commande Tauri dédiée »** — modèle : `merit_values` (`commands/merit.rs`).

1. Écrire la fonction dans `app/src-tauri/src/commands/<domaine>.rs` avec `#[tauri::command]` (async si coûteuse ; erreurs `Result<_, AppError>` ou `Result<_, String>`). Accès à l'état : `state: State<'_, AppState>`.
2. Types d'entrée/sortie : `#[derive(Serialize/Deserialize, TS)] #[ts(export)]` (cf. `merit_view.rs`) puis `npm --prefix app run types`.
3. Enregistrer dans `generate_handler!` de `app/src-tauri/src/desktop.rs` (et `pub mod` dans `commands/mod.rs` si nouveau module).
4. Ajouter le wrapper typé dans `app/src/backend/index.ts` (règle : rien d'autre dans `src/` n'importe `@tauri-apps`) — ou une méthode dans `app/src/backend/electronApi.ts` si c'est un service hôte au format `{ success, … }`.
5. Démo navigateur : prévoir un équivalent dans `app/demo/host.ts` / `app/demo/nativeCommands.ts` (sinon la fonctionnalité doit se masquer via la détection de méthode).
6. Permissions : une commande applicative n'exige pas de modification de `capabilities/default.json` (seuls les plugins/APIs core y figurent) **[Incertain : vérifié uniquement par lecture du fichier]**.
7. Pour une tâche longue avec progression : copier `refinement_run.rs` (registre de runs, `const EVENT`, `emit`) et ajouter `on<X>` via `listen` dans `backend/index.ts`.

### 7.4 Ajouter une fenêtre dockable et son bouton ribbon

Modèle : l'outil **`stress`**.

1. Composant : `app/src/components/windows/<onglet>/<monOutil>/MonOutil.ts` (props reçues : `{ c, t }` + `theme` / `setInputDialog` / `onCreateDesign` selon le registre). Lire le design avec `useDesign()` (`state/DesignContext.ts`), état de contrôles avec `createWindowSession` (cf. `stressAnalysis/sessionState.ts`).
2. Registre : entrée dans `WINDOW_REGISTRY` (`components/docking/windowRegistry.ts`) : `'mon-outil': { component: MonOutil, title: 'Mon outil', label: '…', help: 'analysis/mon-outil', theme: true, requiresDesign: true, requiresResolvedMaterials: true, background: true }`.
3. Ribbon : ajouter l'id dans un `grp(...)` de `makeTabs` et dans `TOOL_GROUP` (`components/Toolbar.ts`).
4. Icône : entrée `'mon-outil': [...]` dans `components/ribbonIcons.ts` (obligatoire : `ribbonIcons.test.ts` vérifie chaque commande).
5. i18n : `toolbar.buttons['mon-outil']`, `toolbar.tooltips['mon-outil']`, `windowTitles['mon-outil']` dans `en.ts` (cf. `'stress'` l. ~276, ~348, ~1229) + autres langues.
6. Aide : page `docs-site/src/content/docs/<help>.md` (+ `zh/`).
7. Optionnel : défauts d'affichage dans `constants/analysisDefaults.ts` (apparaissent dans Settings > Analysis), ajout à un layout de `layoutPresets.ts`, entrée de menu (`appMenuItems` avec `action: 'tool:mon-outil'`).
8. Une action non-fenêtre (modale) : ajouter l'id à `SHELL_COMMANDS` (`toolAvailability.ts`) et au tableau `actions` de `handleToolAction` (`hooks/useAppCommands.ts`), état dans `useAppDialogs.ts`, rendu dans `AppModals.ts` (cf. `stack-formula`).

### 7.5 Ajouter une option de paramètres

- **Défaut d'affichage d'une fenêtre d'analyse** : ajouter la clé dans l'entrée de la fenêtre de `ANALYSIS_DEFAULTS` (`constants/analysisDefaults.ts`, sections `colors`, `numbers`, `enums`, `booleans`, `lists` ; cf. `stressAnalysis: { colors: { fallback }, booleans: { showWhole, showTable } }`). Le volet Settings se génère et `utils/analysisSettings.ts` filtre/valide. La fenêtre la lit via `sessionDefaults`/`registryKeys` ou `useAnalysisDefaults`. Ajouter les libellés dans les locales **[Incertain : emplacement exact des libellés des clés, sous `t.settings`/analysis]**.
- **Réglage applicatif (settings.json)** :
  1. Type et normalisation dans `app/src/utils/io/settingsFile.ts` (`Settings`, `readAppSettings`, writer).
  2. `app/src/hooks/useAppSettings.ts` : `Loaded`, `Setters`, `applyLoadedSettings`, état React et écriture.
  3. UI : volet dans `app/src/components/dialogs/settings/` (nouveau volet → `CATEGORY_IDS` de `categories.ts` + `t.settings.categories`).
  4. Rust : rien à faire en général (`host/settings.rs::save_settings` fusionne les champs).
- **État par outil persistant** : `utils/misc/toolState.ts` (`patchToolState`), bloc `toolState` des préférences.

### 7.6 Ajouter un format d'import/export

- **Design tiers** : écrire `app/src/utils/io/designImport/monFormatDesign.ts` qui renvoie la description commune documentée en tête de `designFileImport.ts` ; ajouter l'extension à `DESIGN_FILE_EXTENSIONS` et à `programForExtension` ; ajouter le filtre au dialogue dans `commands/host.rs` (`host_import_design_files`, l. ~177) ; si des fichiers voisins sont nécessaires, les joindre dans `host/design_import.rs::read_design_files` (cf. `dsg` / `dds`).
- **Fichier de spectre** : parseur dans `utils/io/spectrumTable/` (`tableParser.ts`, `layoutSniff.ts`) ou un module dédié comme `utils/io/jcampDx.ts` ; filtres de dialogue dans `commands/presets.rs` (l. ~124 lecture, ~266 écriture).
- **Revêtement pour logiciel optique** : suivre `utils/io/zemaxCoating/` (`parse.ts`, `serialize.ts`) + fenêtre `dataExchange/zemaxCoatings` + commandes `host_zemax_*` dans `commands/presets.rs` ; côté API, routes `readZemaxCoating`/`saveZemaxCoating` (`automation/coating_files`).
- **Matériau** : parseur dans `utils/materials/` + filtre dans `commands/host.rs` (`host_import_material_files`, l. ~589).

### 7.7 Ajouter une langue ou une chaîne traduite

- **Chaîne** : l'ajouter dans `app/src/constants/locales/en.ts` (référence, impose la forme), puis dans `ru.ts`, `zh.ts`, `it.ts` (sinon repli anglais). Garder les mêmes paramètres pour les fonctions d'interpolation. Utilisation : `t.section.cle`. Outil : `tools/locale-editor`.
- **Langue** : créer `app/src/constants/locales/<code>.ts` (export default de l'arbre), l'importer dans `index.ts`, l'ajouter à `locales` et `availableLocales` (la retirer de `draftLocales`). Le menu de langue, la liste des langues de rapport et l'éditeur lisent `availableLocales`.

---

## 8. Tests

| Niveau | Emplacement | Lancer |
|---|---|---|
| Front unitaire/composants | `app/src/**/*.test.{ts,tsx}` (117 fichiers), environnement jsdom, setup `app/src/test-setup.ts`, Testing Library | `npm --prefix app run test` (ou `test:coverage`) |
| Crates Rust | tests unitaires `#[cfg(test)]` dans les sources + tests d'intégration `crates/*/tests/*.rs` avec fixtures `crates/*/tests/data/` | `cargo test --locked --workspace` ; une crate : `cargo test -p tf-merit` |
| App Rust | `app/src-tauri/tests/mcp.rs`, `packaging.rs`, `data/` + tests unitaires des modules | `cargo test -p tf-app` |
| Doc-tests | — | `cargo test --locked --workspace --doc` |
| Types générés | `app/scripts/types.mjs --check` | `npm --prefix app run types:check` |
| Démo | `app/demo/test/*.test.mjs` (node:test), `app/demo/host.test.ts`, `appearanceOptics.test.ts` (vitest) | `npm test --prefix app/demo` (après `build:wasm`) |
| Fixtures de référence | `tools/reference/*.mjs` (un script par domaine : `merit.mjs`, `refine.mjs`, `spectra.mjs`, `monte_carlo.mjs`, …) : exécutent l'**application JavaScript d'origine** et écrivent `crates/*/tests/data/*.json` | `node tools/reference/<x>.mjs` ; checkout JS via `TFSTUDIO_JS_DIR` (défaut : dossier voisin), `RII_DB_DIR` pour la base refractiveindex.info |
| Outils | `tools/locale-editor` (`node --test`), `tools/test_*.py` | `npm --prefix tools/locale-editor test` |
| Vérifs de packaging / API | `tools/check-*.py`, `tools/check-release-version.mjs` | — |

- **Playwright / e2e** : aucun test Playwright dans le dépôt (seule une dépendance optionnelle `@vitest/browser-playwright` apparaît dans `app/package-lock.json`). `tools/drive-app/cdp.mjs` pilote l'app via CDP **[Incertain : usage exact]**.
- Conventions : un correctif de bug arrive avec un test qui l'aurait détecté ; tout changement de résultat calculé doit indiquer la référence de comparaison (autre logiciel, publication, cas analytique) et citer livre/article/équation (CONTRIBUTING.md). Lors d'une modification de fixture, consigner révision source, entrées et tolérance.
- Couverture front exclut `src/backend/types/**` et `builtinRiiData.ts` (`vite.config.ts`).

---

## 9. Pièges et conventions

1. **tmmcore est épinglé** (`tmmcore = "=0.1.0"`, crates.io, checksum dans `Cargo.lock`). `crates/tmmcore/` est une **copie exclue du workspace** : la modifier n'a aucun effet sur le build. Les changements du noyau se font dans le dépôt `aai2k/tmmcore` (CONTRIBUTING.md).
2. **Conventions physiques** : indice `n + ik` avec k ≥ 0, facteur temporel `exp(-iωt)` ; la matrice caractéristique est la conjuguée de celle de Macleod, donc **la phase de r/t est l'opposée de celle de Macleod** (doc de `crates/tmmcore/src/lib.rs`). Admittance inclinée `n cosθ` (s) et `n / cosθ` (p). Delta ellipsométrique : convention `reversed` par défaut (`deltaConvention`).
3. **Unités explicites** dans les noms (`wavelength_nm`, `thickness_nm`, `angle_deg`), double précision partout (CONTRIBUTING). Formules de dispersion en µm, reste en nm ; substrat en mm ; contraintes en SI.
4. **Ordre des couches** : avant = du milieu incident vers le substrat ; arrière = du substrat vers la sortie. Les opérandes `MNT`/`MXT` numérotent les couches **depuis le substrat** (`operand.rs`).
5. **Pas de valeurs de repli** silencieuses : un indice non défini donne NaN/`None`, une constante mécanique absente rend la quantité absente.
6. **Préservation des champs inconnus** des `.tfs` et de `settings.json` : ne jamais reconstruire ces objets à partir d'un sous-ensemble de champs.
7. **Double implémentation TS/Rust** de certaines logiques (formules de dispersion, modèle d'opérandes, parties de colorimétrie/évaluations) : toute évolution doit être répercutée des deux côtés.
8. **Le front tient le design** : les calculs reçoivent le design JSON complet à chaque appel ; les matériaux non sauvegardés y sont embarqués (`portable()` dans `useAnalysisEvaluation.ts`). Dans la démo wasm, il n'y a pas de catalogues (`catalogs = None`).
9. **Règle d'architecture** : « Keep desktop calculations in the Rust crates and invoke the host through `app/src/backend/` » ; rien d'autre que `backend/` n'importe `@tauri-apps` (commentaire de `backend/index.ts`).
10. **Types générés** : modifier une struct `#[ts(export)]` impose `npm --prefix app run types` (sinon la CI échoue sur `types:check`). Modifier les routes d'automatisation impose `npm --prefix docs-site run api:generate`.
11. **Lints** : `[workspace.lints.clippy] all = warn` ; la CI exécute `cargo clippy --locked --workspace --all-targets` ; qlty sur le code modifié (`qlty check --upstream BASE_SHA`, `qlty smells`).
12. **Version** : toute montée de version doit toucher `Cargo.toml`, les `package.json`/`package-lock.json` (app, app/demo, docs-site, tools/locale-editor) et `tauri.conf.json` (`tools/check-release-version.mjs`).
13. **`--locked`** partout en CI : mettre à jour `Cargo.lock` volontairement.
14. **Globals React** : les composants copiés utilisent `declare const React` et `h = React.createElement` (pas de JSX dans la plupart des `.ts`) ; quelques `.tsx` existent.
15. **Fichiers .js dans les imports** : les imports TS utilisent souvent l'extension `.js` (résolue vers `.ts`).
16. **Démarrage headless** : `desktop.rs::run` sort tôt si `--mcp` ou `--api` est présent ; ne pas ajouter d'initialisation Tauri avant ce test.
17. **Instance unique** : un second lancement transmet le fichier à ouvrir à la première instance (`host/instance.rs`).
18. PR : une modification par PR, docs anglais + chinois mises à jour si le comportement change (CONTRIBUTING).

---

## 10. Glossaire couches minces ↔ code

| Notion | Identifiants dans le code |
|---|---|
| Design / empilement | `Design` (`tf-design/src/design.rs`), `SavedDesign` (`utils/io/newDesign.ts`), fichier `.tfs` |
| Couche, épaisseur physique (nm) | `Layer`, `thickness_nm` / JSON `thickness`, `locked` |
| Face avant / arrière | `front_layers` / `frontLayers`, `back_layers` / `backLayers`, `Side` |
| Milieu incident / de sortie | `incident_medium` / `incidentMedium`, `exit_medium` / `exitMedium` |
| Substrat (épais, incohérent) | `Substrate` (`material`, `thickness_mm`) ; traitement incohérent dans `tf-optics` (`PlatePathSpectrum`, `first_plate_paths`) |
| Mode de surface | `surface_mode` (`front_only`, `back_only`, `both_independent`, `symmetric`), `SurfaceModeBar.ts` |
| Évaluation face / pièce entière | `mf_eval_mode` (`side`, `total`), `EvalMode`, `resolve_eval_mode`, `evalMode` (`front`/`back`/`total`) |
| Longueur d'onde de référence | `reference_wavelength_nm` / `referenceWavelength` |
| Indice complexe n + ik | `Nk`, `Material::nk`, `Material::index_at`, `Dispersion` (`tf-materials`) |
| Formule de dispersion (Sellmeier, Cauchy…) | `Formula` (`formula.rs`), `dispersionFormulas.ts` |
| Catalogue de matériaux | `Catalogs`, `Catalog`, `MaterialRecord`, `*.catalog.json`, `catalogManager.ts` |
| Matrice de transfert / caractéristique | `tmmcore::Stack`, `coefficients`, `Rta` |
| R, T, A (s, p, moyenne) | `Spectrum`, `PolarizedSpectrum`, `Polarization`, `Pol` (`avg/s/p`), opération `opticalSpectra` |
| Phase, retard de groupe, GDD, TOD | `PhaseEvaluator`, `delay_spectrum`, `IndexJet`, opération `gdGddSpectra`, opérandes `PR PT GD GDD TOD` |
| Champ électrique \|E\|² | `field_profile`, `FieldProfile`, opération `fieldProfiles`, opérande `EFMX` |
| Admittance / diagramme d'admittance | `interface_admittances`, opération `admittanceLoci`, `tilted_admittances` |
| Ellipsométrie Ψ/Δ | `tf_optics::ellipsometry`, opération `ellipsometrySweeps`, opérandes `PSI DEL TANPSI COSDEL`, `deltaConvention` |
| Cône d'incidence | `tf_optics::cone` (`ConeSpec`, `spectrum_in_cone`), `ConeAngleControl.ts` |
| Fonction de mérite (MF, OMF) | `tf_merit::calc_mf`, `calc_omf`, `contributions`, `MeritView`, `meritOperands` |
| Opérande / cible | `Operand`, `Kind`, `type_code`, `target`, `target_end`, `weight`, `cmp` (`le/ge/eq`), `flag` (pas d'échantillonnage) |
| Spécification PASS/FAIL | `qualifiers`, `qualifierChecks`, `tf_merit` `qualifier.rs`, fenêtre `specification` |
| Environnements (conditions multiples) | `environments`, `env`, `envEnabled`, `EnvironmentGroup`, `refine_in_environments` |
| Raffinement (DLS/Levenberg-Marquardt…) | `tf_refine::Method` (`dls`, `newton`, `trust-region`, `newton-cg`, `sqp`, `cg`, `de`, `sa`), `refine`, `Engine` |
| Synthèse needle | `tf_synth::run_needle`, `needle_slopes`, `needle_scan_at`, fenêtres `needle`, `needle-manual` |
| Gradual evolution | `run_gradual_evolution` (`ge.rs`), fenêtre `gradual` |
| Optimisation structurelle / deep | `tf_synth` `structural.rs`, `deep/`, fenêtres `structural`, `deep-synthesis` |
| Quart d'onde (QWOT) / formule d'empilement | `stackFromFormula` (API), `components/windows/design/stackFormula/`, `optical: { kind: 'qwot'|'fwot' }` (import) |
| Monte-Carlo, rendement (yield) | `tf_montecarlo::run`, `Distribution`, `wilson_interval`, opérations `monteCarlo*`, fenêtre `error-analysis` |
| Sensibilité ∂MF/∂dᵢ | opération `layerSensitivity`, fenêtre `sensitivity` |
| Écarts systématiques / inhomogénéités / rugosité (TIS) | fenêtres `systematic-dev`, `inhomogeneities`, `roughness` ; `utils/physics/systematicDeviations.ts`, `inhomogeneity.ts`, `scattering.ts` |
| Monitoring optique, puce témoin, points tournants | `tf_monitor` (`build_monitor_worksheet`, `auto_chip_lambdas`, `turning_sensitivity`), fenêtres `monitor-worksheet`, `turning-point-monitoring-sensitivity`, dialogues `bbm-simulator` (large bande) / `mono-simulator` (monochromatique) |
| Fichiers process (spectrophotomètre in situ) | `.res`, `processFileExport.ts`, fenêtre `process-sim` |
| Contraintes, bow, force Σσd | `tf_stress::analyze`, opération `stressAnalysis`, opérande `STR` |
| Colorimétrie (XYZ, L*a*b*, λ dominante, CCT) | `tf_color::color_report`, opérandes `RCOL TCOL`, `Illuminant` (D65, D50, A, E), `Observer` (2°, 10°) |
| Valeurs intégrales (Tvis, Tsol…) | opération `integralValues`, opérandes `TIW RIW AIW`, `source` / `detector` |
| Densité optique / dB | opérandes `TDB TDBMN TDBMX RDBMX ODMN`, `logReadings.ts` |
| Caractérisation n,k,d | `tf_nk` (`envelope`, `pointwise`, `fits`, `refine`), fenêtre `nk-characterization` |
| Filtre passe-bande / WDM | `tf_filter` (`global_integer_search`, `adjust_to_incident_medium`), `filterDesignWizard/` |
| Limite AR empirique | `antireflection_limit`, fenêtre `antireflection-limit` |

---

### Points incertains récapitulés

- Script `npm run i18n:scan` et test de complétude des locales cités dans `app/src/constants/locales/index.ts` : introuvables dans `app/package.json` / `app/src`.
- Commandes `new_design`, `edit_design`, `open_design*`, `save_design*`, `list_materials`, `material_curves`, `optical_spectrum`… et `refine_design`, `needle_synthesis`, `gradual_evolution` : enregistrées et typées, mais non appelées par l'UI actuelle (grep) ; leur usage restant (tests, compatibilité) n'a pas été analysé en détail.
- Procédure de mise à jour du catalogue MCP en dehors de `tools/snapshot-mcp.mjs` (ajout manuel dans `standalone-optics.json` / `appearance.json` probable mais non confirmé).
- Comportement UI exact de la notification de mise à jour.
- Emplacement précis des libellés traduits des clés de `ANALYSIS_DEFAULTS` dans le volet Settings.
- Usage de `tools/drive-app/cdp.mjs`.
