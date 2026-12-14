# Audit Syntax (app + serveur) — 13 décembre 2026

Périmètre revu : app iOS (Syntax/) et serveur Node (SyntaxServer/) en entier
(sécurité, robustesse, logique métier, UX des erreurs).

## Verdict général

Le code est déjà de bonne qualité : pas de `try!`/`as!`/force-unwrap risqué
côté Swift, authentification par comparaison à temps constant côté serveur,
mots de passe en scrypt + sel, rate-limiting sur le login, validation stricte
des IDs de projet avant utilisation dans des chemins de fichiers (anti path
traversal), gestion correcte de la reprise de génération si le serveur
redémarre. Je n'ai pas trouvé de faille de sécurité exploitable à distance.

## Corrections appliquées

### 1. Qualité des réponses du modèle (ton point principal)
- **Cause identifiée** : `qwen2.5:3b` tournait avec la température par défaut
  d'Ollama (~0.8), trop haute pour un modèle aussi petit → réponses parfois
  incohérentes ou qui partent dans tous les sens.
- **Fix** : température abaissée à 0.35, `top_p` à 0.9, pénalité de
  répétition à 1.15, réglables via `.env` (`OLLAMA_TEMPERATURE`,
  `OLLAMA_TOP_P`, `OLLAMA_REPEAT_PENALTY`).
  Fichiers : `SyntaxServer/server.js`, `SyntaxServer/generations.js`.
- **Fix** : prompt système réécrit (`Syntax/Models.swift`) : priorité stricte
  aux outils (y compris pour les calculs "simples"), interdiction explicite
  de deviner un fait incertain, suppression du blabla d'intro/conclusion.
- **Ajout** : `SyntaxServer/GUIDE-MODELE.md` — comment créer un modèle Ollama
  "maison" (Modelfile) avec ces réglages figés, et comment passer à un modèle
  plus gros (`qwen2.5:7b-instruct`) si le PC le permet. Un vrai fine-tuning
  (LoRA) est documenté comme possible mais volontairement non fait : demande
  un GPU et le gain serait faible pour un assistant généraliste.

### 2. Écran d'accueil / tutoriel
- Nouveau fichier `Syntax/WelcomeView.swift` : 5 écrans expliquant l'app
  (fonctionnement local via Ollama, outils, mode hors ligne, projets),
  affichés une seule fois au tout premier lancement, avant même l'écran de
  chargement. Disponible en français et anglais (suit `L.current`).
- `Syntax/SyntaxApp.swift` : affichage conditionné à
  `WelcomeStorage.hasSeen` (stocké dans `UserDefaults`).

## Points notés, non corrigés (choix déjà assumés par le projet)

- **Clé API et URL ngrok compilées en dur** dans `Config.swift` : déjà
  documenté comme compromis acceptable dans `GUIDE-CLE-API.md` pour une app
  personnelle. Recommandation : la faire tourner de temps en temps (procédure
  déjà écrite dans ce même guide).
- **Free / Trust / Pro utilisent le même modèle** (`AIModel.ollamaName`
  renvoie toujours `qwen2.5:3b`) : déjà indiqué dans les réglages de l'app
  ("Syntax Free, Trust et Pro utilisent le même modèle pour le moment.").
  Cohérent, pas un bug.

## Pour aller plus loin (non fait, hors du périmètre "corriger ce qui est
cassé")

- Tests automatisés : `SyntaxServer/tests/` et `e2e-manual.js` existent déjà
  côté serveur ; rien d'équivalent côté app iOS (XCTest). À envisager si le
  projet grossit.
- Pas de CI visible dans les fichiers fournis (le `project.yml` suggère
  XcodeGen) : un pipeline de build/test automatique sécuriserait les futures
  modifications.
