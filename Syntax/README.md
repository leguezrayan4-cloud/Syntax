# Syntax

App iPhone (SwiftUI) qui parle à Ollama tournant sur ton PC.

## Mise en route
1. Sur le PC, lance Ollama avec accès réseau :
   `OLLAMA_HOST=0.0.0.0 ollama serve`
2. Télécharge un modèle qui gère les outils : `ollama pull llama3.1`
3. Expose le port 11434 (ngrok ou Tailscale) et renseigne l'adresse dans Réglages de l'app.
4. Pousse le dossier sur GitHub, lance le workflow, installe l'IPA avec AltStore.

## Outils disponibles
- `calculator` : calcul exact (+ - * / et parenthèses), sans évaluation de code.
- `current_time` : date et heure de l'iPhone.

## Pour étendre
Ajoute un cas dans `ToolBox.run` et une entrée dans `ToolBox.specs`.
