# Syntax

App iPhone (SwiftUI) + serveur personnel Node.js. L'app ne parle jamais
directement à Ollama : elle passe par Syntax Server, qui tourne sur le PC,
force le modèle, applique les quotas, exécute les outils et conserve les
générations.

Chaîne : **iPhone → HTTPS (ngrok, domaine fixe) → Syntax Server → Ollama (local)**.

## Ce que fait l'app

- Réponses en streaming, mot par mot, avec bouton **Stop**.
- Rendu **Markdown** (gras, listes, titres) et blocs de code avec bouton **Copier**.
- Appui long sur un message + actions sous chaque bulle : copier, partager,
  régénérer, lire à voix haute.
- Titres de conversation générés par l'IA.
- Conversations groupées par date, épinglables, recherche dans le contenu.
- Écran vide avec suggestions de départ.
- Lignes d'activité en direct (« Connexion à Ollama », « Recherche web… »).
- Quota journalier affiché, indicateur « l'IA écrit… » animé.
- Verrouillage par **Face ID** : pour toute l'app et/ou par conversation (Réglages > Sécurité).
- Export d'une conversation en **texte** ou **PDF**.
- Instructions personnalisées (ton, prénom, préférences).
- **Dictée vocale** et lecture à voix haute.
- Photos et fichiers texte en pièce jointe.
- **File d'attente hors-ligne** : le message part automatiquement au retour du réseau ou du serveur (nouveaux essais à délai croissant, bouton « Réessayer », jamais de message perdu sur une panne passagère).
- Taille de texte réglable, compatible Dynamic Type.
- Reprise après fermeture : le serveur continue la génération, l'app récupère
  la réponse ou l'activité en cours à la réouverture.
- Raccourci **Siri / Shortcuts / bouton Action** : « Nouvelle conversation avec Syntax ».

## Ce que fait le serveur

- Générations persistantes en streaming, reprise par curseur, annulation.
- Quotas journaliers par appareil et par offre.
- Synchronisation des conversations.
- Titres automatiques (`/api/title`).
- Outils exécutés côté serveur : `calculator`, `current_time`, `get_weather`,
  `convert_units`, `web_search`.

## Configuration réseau (figée)

L'adresse et la clé sont **compilées dans l'app** (`Syntax/Config.swift`) :
il n'y a plus d'écran Serveur dans les réglages, l'utilisateur ne peut ni les
voir ni les modifier.

- Adresse : `https://slider-crazed-latch.ngrok-free.dev` (domaine ngrok réservé).
- Clé : dans `SyntaxServer/.env` **et** `Syntax/Config.swift` — les deux doivent
  rester identiques.

## Lancer

1. Ollama doit tourner avec les modèles de `SyntaxServer/.env` :
   `ollama pull qwen2.5:3b` (texte + outils) et `ollama pull gemma3:4b`
   (lecture des photos).
2. Dans `SyntaxServer/`, double-clique sur **`start-all.bat`** : il démarre le
   serveur *et* le tunnel ngrok à domaine fixe, puis affiche l'adresse.
   Relancer le script ne crée pas de doublon.
3. Pour tout arrêter : **`stop-all.bat`**.

## Compiler l'IPA

Pousser le dossier sur GitHub, lancer le workflow « Build IPA non signé »,
puis installer avec AltStore ou Sideloadly.

## Rotation de la clé

1. `stop-all.bat`.
2. Remplacer `SYNTAX_API_KEY` dans `SyntaxServer/.env` **et** `AppConfig.apiKey`
   dans `Syntax/Config.swift` par la même nouvelle valeur.
3. Relancer `start-all.bat` et reconstruire l'app.

## Structure

- `Syntax/` : application iOS (SwiftUI, projet généré avec XcodeGen).
- `SyntaxServer/` : serveur Node.js et outils. Voir `SyntaxServer/README.md`.
