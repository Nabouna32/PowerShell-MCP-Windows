# Journal des modifications

Version : 1.0.7  
Dernière mise à jour : 2026-12-05 15:26:49 (Europe/Paris)

Ce journal recense les changements notables. Il ne remplace pas l'historique Git.

## [0.1.8] - 2026-12-05

### Corrigé
- Remplacement de l'écriture directe via `Console.Write` dans la saisie masquée par l'interface de l'hôte PowerShell, tout en conservant l'affichage inline des astérisques et du retour arrière.

### Corrigé
- Propagation du code de sortie des commandes natives PowerShell vers la réponse MCP.
- Attente de la fin de la demande d'arrêt de l'arbre de processus après timeout ou dépassement de sortie.
- Décodage UTF-8 continu pour préserver les caractères coupés entre plusieurs blocs de sortie.
- Attente du processus élevé et retransmission de son code de sortie dans les lanceurs d'installation et de démarrage.

### Renforcé
- Écriture atomique du secret DPAPI et de la configuration locale.
- Nettoyage garanti des fichiers temporaires d'installation.
- Tests de non-régression pour les codes de sortie natifs, l'Unicode et les processus enfants.

### Sécurité et maintenance
- Suppression de toutes les utilisations de `Write-Host` dans les lanceurs ; les messages interactifs passent par le flux Information PowerShell.
- PSScriptAnalyzer 1.25.0 (version épinglée) bloque désormais tous les diagnostics Error et Warning sans exception. Les fichiers PowerShell sont vérifiés en UTF-8 avec BOM.
- Ajout de CodeQL pour l'analyse JavaScript/TypeScript.
- Ajout de Dependency Review sur les demandes de fusion.
- Passage de Dependabot à une vérification quotidienne à 03:00 (Europe/Paris) pour npm et GitHub Actions, incluant les mises à jour majeures.
- Limitation à une PR ouverte par écosystème ; aucune fusion automatique.
- Documentation de la limite de deux PR Dependabot simultanées au maximum.
- Conservation de l'audit npm dans la CI.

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
