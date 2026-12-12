# Syntax

Application iOS SwiftUI (iOS 16+) et serveur personnel Node.js pour relayer les requêtes vers Ollama.

## Serveur Windows
Le dossier `SyntaxServer/` contient le serveur à copier dans `C:\SyntaxServer`. Suis `Syntax/README_SERVER_SETUP.txt` ou `SyntaxServer/README.md` pour l'installation.

Le serveur propose :
- `POST /api/chat` : relais sécurisé vers Ollama (modèle `llama3.1` pour le moment).
- `GET /api/quota` : compteur journalier par appareil et offre.
- `GET/PUT /api/conversations` : stockage JSON isolé par appareil.
- `GET /api/events` : événements temps réel SSE.
- `GET /health` : vérification de disponibilité.

## Important
Le client iOS utilise le relais `/api/chat`. Les routes de quota, conversations et événements existent côté serveur, mais leur raccordement complet aux vues iOS (affichage du quota et synchronisation multi-appareils) reste à réaliser. Les quotas sont provisoires et par appareil, pas par compte.

Ne publie jamais `.env` ni les données privées du dossier `SyntaxServer/data/`. Pour un accès hors du réseau local, utilise un VPN privé ou un tunnel HTTPS correctement protégé. Ne redirige pas directement le port du serveur sur Internet.
