# Journal des modifications

Version : 1.0.0  
Dernière mise à jour : 2026-12-05 14:20:19 (Europe/Paris)

Ce journal recense les changements notables. Il ne remplace pas l'historique Git.

## [0.1.7] - 2026-12-05

### Ajouté
- Simulations Windows de saisie masquée, DPAPI, configuration, intégrité SHA-256, extraction ZIP et arguments du client de tunnel.
- Tests du protocole MCP stdio avec découverte et appel de l'outil PowerShell.
- Vérification que la clé runtime n'est pas héritée par les processus PowerShell exécutant les scripts.

### Modifié
- Centralisation des opérations Windows dans un module PowerShell.
- Installation des dépendances avec `npm ci`.
- Fiabilisation de la construction des arguments Windows transmis au client de tunnel.

### À vérifier sur une installation réelle
- Autorisation de la clé runtime auprès d'OpenAI.
- Association du tunnel à l'espace de travail ChatGPT attendu.
- Démarrage réel du tunnel depuis le PC cible et disponibilité du serveur dans ChatGPT.

Les versions antérieures ne sont pas détaillées ici afin de ne pas reconstruire des notes de version non vérifiées.
